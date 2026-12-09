import { createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign as cryptoSign, verify as cryptoVerify } from 'node:crypto';

export const P2P_SECTION_ORDER = ['meta', 'bank', 'members', 'activity', 'guild', 'recipes'];
const MAX_LZSS_DECOMPRESSED_BYTES = 512 * 1024;
const LZSS_WINDOW = 4096;
const LZSS_MIN_MATCH = 3;
const LZSS_MAX_MATCH = 18;
const RSA_PUBLIC_EXPONENT = 65537;

function sha256Hex(input) {
  return createHash('sha256').update(input).digest('hex');
}

function escapeField(value) {
  return String(value ?? '')
    .replace(/\\/g, '\\\\')
    .replace(/\t/g, '\\t')
    .replace(/\n/g, '\\n')
    .replace(/\r/g, '');
}

function escapeListItem(value) {
  return escapeField(value).replace(/\x1f/g, ' ');
}

function unescapeField(raw) {
  let out = '';
  for (let i = 0; i < raw.length; i++) {
    const ch = raw[i];
    if (ch === '\\' && i + 1 < raw.length) {
      const next = raw[i + 1];
      if (next === 'n') { out += '\n'; i++; continue; }
      if (next === 't') { out += '\t'; i++; continue; }
      if (next === '\\') { out += '\\'; i++; continue; }
    }
    out += ch;
  }
  return out;
}

/**
 * Pure LZSS compressor compatible with Kit's pure-Lua 5.1 decompressor.
 * Format:
 *   byte 0: 0x52 ('R') raw uncompressed payload follows, OR
 *           0x4C ('L') followed by uint32LE origLen + LZSS stream (1 flag byte + 8 tokens, LSB first:
 *           bit 0 = literal byte, bit 1 = 2-byte match (loDist, (hiDist<<4)|(len-3)) where dist=1..4096, len=3..18).
 */
export function lzssCompress(input) {
  const src = Buffer.isBuffer(input) ? input : Buffer.from(String(input ?? ''), 'utf8');
  const n = src.length;
  if (n < 16) {
    return Buffer.concat([Buffer.from([0x52]), src]);
  }

  const out = [];
  // Header: 'L' + uint32LE(n)
  out.push(0x4c, n & 0xff, (n >>> 8) & 0xff, (n >>> 16) & 0xff, (n >>> 24) & 0xff);

  // Hash chains indexed by 3-byte trigram for fast O(N) compression
  const head = new Int32Array(32768).fill(-1);
  const prev = new Int32Array(n).fill(-1);
  const hash3 = (i) => (((src[i] << 10) ^ (src[i + 1] << 5) ^ src[i + 2]) & 0x7fff);

  let pos = 0;
  while (pos < n) {
    const flagIdx = out.length;
    out.push(0);
    let flags = 0;

    for (let bit = 0; bit < 8 && pos < n; bit++) {
      let bestLen = 0;
      let bestDist = 0;

      if (pos + LZSS_MIN_MATCH <= n) {
        const h = hash3(pos);
        const minPos = Math.max(0, pos - LZSS_WINDOW);
        let cand = head[h];
        let steps = 0;
        const maxLen = Math.min(LZSS_MAX_MATCH, n - pos);

        while (cand >= minPos && steps < 64) {
          if (src[cand] === src[pos] && src[cand + 1] === src[pos + 1] && src[cand + 2] === src[pos + 2]) {
            let len = 3;
            while (len < maxLen && src[cand + len] === src[pos + len]) {
              len++;
            }
            if (len > bestLen) {
              bestLen = len;
              bestDist = pos - cand;
              if (bestLen === maxLen) break;
            }
          }
          cand = prev[cand];
          steps++;
        }
      }

      if (bestLen >= LZSS_MIN_MATCH) {
        flags |= (1 << bit);
        const d = bestDist - 1;
        out.push(d & 0xff);
        out.push((((d >>> 8) & 0x0f) << 4) | ((bestLen - LZSS_MIN_MATCH) & 0x0f));
        const end = Math.min(pos + bestLen, n - 2);
        for (let k = pos; k < end; k++) {
          const hk = hash3(k);
          prev[k] = head[hk];
          head[hk] = k;
        }
        pos += bestLen;
      } else {
        out.push(src[pos]);
        if (pos + 2 < n) {
          const hk = hash3(pos);
          prev[pos] = head[hk];
          head[hk] = pos;
        }
        pos += 1;
      }
    }
    out[flagIdx] = flags;
  }

  if (out.length >= n + 1) {
    return Buffer.concat([Buffer.from([0x52]), src]);
  }
  return Buffer.from(out);
}

export function lzssDecompress(buf) {
  const data = Buffer.isBuffer(buf) ? buf : Buffer.from(buf);
  if (data.length < 1) throw new Error('Empty compressed payload');
  const mode = data[0];
  if (mode === 0x52) {
    return data.subarray(1);
  }
  if (mode !== 0x4c || data.length < 5) {
    throw new Error('Invalid LZSS header');
  }
  const origLen = data.readUInt32LE(1);
  if (origLen > MAX_LZSS_DECOMPRESSED_BYTES) {
    throw new Error('LZSS payload exceeds maximum allowed size');
  }
  const out = Buffer.allocUnsafe(origLen);
  let outPos = 0;
  let inPos = 5;

  while (outPos < origLen && inPos < data.length) {
    const flags = data[inPos++];
    for (let bit = 0; bit < 8 && outPos < origLen && inPos < data.length; bit++) {
      if ((flags & (1 << bit)) === 0) {
        out[outPos++] = data[inPos++];
      } else {
        if (inPos + 1 >= data.length) throw new Error('Truncated LZSS match token');
        const b1 = data[inPos++];
        const b2 = data[inPos++];
        const dist = b1 + ((b2 >>> 4) << 8) + 1;
        const len = (b2 & 0x0f) + LZSS_MIN_MATCH;
        if (dist > outPos) throw new Error('Invalid LZSS back-reference distance');
        for (let k = 0; k < len && outPos < origLen; k++) {
          out[outPos] = out[outPos - dist];
          outPos++;
        }
      }
    }
  }
  if (outPos !== origLen) {
    throw new Error(`LZSS length mismatch: expected ${origLen}, got ${outPos}`);
  }
  return out;
}

export function encodeSectionWire(plainText) {
  return lzssCompress(Buffer.from(plainText, 'utf8')).toString('base64url');
}

export function decodeSectionWire(b64url) {
  const raw = Buffer.from(String(b64url || ''), 'base64url');
  return lzssDecompress(raw).toString('utf8');
}

export function encodeGuildSections(payload) {
  const s = payload.summary || {};
  const metaText = [
    escapeField(payload.guildName || ''),
    escapeField(s.bankGold || ''),
    escapeField(s.bankValue || ''),
    Number(s.uniqueItems) || 0,
    Number(s.liquidationDays) || 7,
    Number(s.liquidationCount) || 0,
    Number(s.memberCount) || 0,
  ].join('\t');

  const bankLines = (payload.bank || []).map((it) => [
    Number(it.itemId) || 0,
    Number(it.suffixId) || 0,
    Number(it.enchantId) || 0,
    escapeField(it.name || ''),
    Number(it.count) || 1,
    Number(it.q) ?? 1,
    escapeField(it.cls || ''),
    escapeField(it.loc || ''),
    escapeField(it.donor || ''),
    typeof it.ageDays === 'number' ? Math.trunc(it.ageDays) : '',
    it.liq ? '1' : '0',
  ].join('\t'));

  const memberLines = (payload.members || []).map((m) => [
    escapeField(m.name || ''),
    escapeField(m.rank || ''),
    Number(m.level) || 0,
    escapeField(m.standing || 'Neutral'),
    Number(m.rep) || 0,
    Number(m.repQ) || 0,
    escapeField(m.donated || ''),
    Number(m.donatedQ) || 0,
    escapeField(m.net || ''),
    m.netNeg ? '1' : '0',
    escapeField(m.main || ''),
    escapeField(m.plug || ''),
    (Array.isArray(m.titles) ? m.titles : []).map(escapeListItem).join('\x1f'),
  ].join('\t'));

  const activityLines = (payload.activity || []).map((ev) => [
    escapeField(ev.kind || ''),
    escapeField(ev.actor || ''),
    escapeField(ev.target || ''),
    escapeField(ev.summary || ''),
    Number(ev.ageDays) || 0,
  ].join('\t'));

  const guildLines = [];
  if (payload.frontMessage && (payload.frontMessage.title || payload.frontMessage.text)) {
    guildLines.push(['F', escapeField(payload.frontMessage.title || ''), escapeField(payload.frontMessage.text || '')].join('\t'));
  }
  for (const n of payload.news || []) {
    guildLines.push(['N', escapeField(n.title || ''), escapeField(n.author || ''), escapeField(n.text || '')].join('\t'));
  }
  for (const m of payload.macros || []) {
    guildLines.push(['M', escapeField(m.title || ''), escapeField(m.body || '')].join('\t'));
  }

  // Recipes section uses 1-indexed string tables for professions and crafter names
  const profIdx = new Map();
  const profs = [];
  const crafterIdx = new Map();
  const crafters = [];
  const recipeRows = [];
  for (const r of payload.recipes || []) {
    const pName = String(r.prof || '');
    let pId = profIdx.get(pName);
    if (!pId) {
      profs.push(escapeField(pName));
      pId = profs.length;
      profIdx.set(pName, pId);
    }
    const cRefs = [];
    for (const c of r.crafters || []) {
      const cName = String(c.name || '');
      if (!cName) continue;
      let cId = crafterIdx.get(cName);
      if (!cId) {
        crafters.push(escapeField(cName));
        cId = crafters.length;
        crafterIdx.set(cName, cId);
      }
      cRefs.push(`${cId}:${Number(c.rank) || 0}`);
    }
    recipeRows.push([
      Number(r.id) || 0,
      Number(r.itemId) || 0,
      escapeField(r.name || ''),
      pId,
      cRefs.join(','),
    ].join('\t'));
  }
  const recipeLines = [
    ['P', ...profs].join('\t'),
    ['C', ...crafters].join('\t'),
    ...recipeRows,
  ];

  const plainBySection = {
    meta: metaText,
    bank: bankLines.join('\n'),
    members: memberLines.join('\n'),
    activity: activityLines.join('\n'),
    guild: guildLines.join('\n'),
    recipes: recipeLines.join('\n'),
  };

  const sections = {};
  const hashes = {};
  for (const sec of P2P_SECTION_ORDER) {
    const wire = encodeSectionWire(plainBySection[sec]);
    sections[sec] = wire;
    hashes[sec] = sha256Hex(wire);
  }
  const contentHash = sha256Hex(P2P_SECTION_ORDER.map((sName) => `${sName}=${hashes[sName]}`).join('|'));
  return { sections, hashes, contentHash };
}

export function buildCanonicalManifest(updatedAt, keyId, hashes) {
  const parts = ['HHG1', String(Math.trunc(Number(updatedAt) || 0)), String(keyId || '')];
  for (const sec of P2P_SECTION_ORDER) {
    parts.push(`${sec}=${hashes[sec] || ''}`);
  }
  return parts.join(';');
}

export function extractRsaPublicKeyInfo(privateKeyPem) {
  const privKey = createPrivateKey(privateKeyPem);
  const pubKey = createPublicKey(privKey);
  const jwk = pubKey.export({ format: 'jwk' });
  if (jwk.kty !== 'RSA' || !jwk.n || !jwk.e) {
    throw new Error('Addon signing key must be an RSA keypair.');
  }
  const modBuf = Buffer.from(jwk.n, 'base64url');
  const expBuf = Buffer.from(jwk.e, 'base64url');
  let exp = 0;
  for (const b of expBuf) exp = exp * 256 + b;
  if (modBuf.length !== 256 || exp !== RSA_PUBLIC_EXPONENT) {
    throw new Error(`Addon signing key must be RSA-2048 with exponent ${RSA_PUBLIC_EXPONENT}.`);
  }
  const keyId = sha256Hex(modBuf).slice(0, 8);
  return {
    keyId,
    pubMod: modBuf.toString('base64url'),
    pubExp: exp,
    privateKey: privKey,
    publicKey: pubKey,
  };
}

export function generateAddonSigningKeypair() {
  const { privateKey } = generateKeyPairSync('rsa', {
    modulusLength: 2048,
    publicExponent: RSA_PUBLIC_EXPONENT,
    privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
    publicKeyEncoding: { type: 'spki', format: 'pem' },
  });
  return { privateKeyPem: privateKey, ...extractRsaPublicKeyInfo(privateKey) };
}

export function signManifest(manifest, privateKey) {
  return cryptoSign('sha256', Buffer.from(manifest, 'utf8'), privateKey).toString('base64url');
}

export function verifyManifestSignature(manifest, sigB64url, publicKey) {
  try {
    return cryptoVerify('sha256', Buffer.from(manifest, 'utf8'), publicKey, Buffer.from(sigB64url, 'base64url'));
  } catch {
    return false;
  }
}

export function formatPublicKeyLua(keyInfo) {
  if (!keyInfo || !keyInfo.pubMod || !keyInfo.keyId) {
    return '-- Server public key for Kit P2P verification (populated by Hub download or Bridge sync).\nHelpingHandGuild_ServerPublicKey = nil\n';
  }
  return [
    '-- Auto-generated server RSA-2048 public key for HelpingHandGuild P2P verification.',
    'HelpingHandGuild_ServerPublicKey = {',
    `  keyId = "${String(keyInfo.keyId).replace(/[^0-9a-f]/gi, '')}",`,
    `  pubMod = "${String(keyInfo.pubMod).replace(/[^A-Za-z0-9_-]/g, '')}",`,
    `  pubExp = ${Number(keyInfo.pubExp) || RSA_PUBLIC_EXPONENT},`,
    '}',
    '',
  ].join('\n');
}

let cachedKey = null;

function readEnvPrivateKeyPem() {
  const raw = process.env.ADDON_SIGNING_PRIVATE_KEY;
  if (!raw || !raw.trim()) return null;
  const trimmed = raw.trim();
  if (trimmed.includes('BEGIN')) {
    return trimmed.replace(/\\n/g, '\n');
  }
  return Buffer.from(trimmed, 'base64').toString('utf8');
}

export async function getOrCreateAddonSigningKey(db) {
  const envPem = readEnvPrivateKeyPem();
  if (envPem) {
    if (cachedKey && cachedKey.source === 'env') return cachedKey;
    cachedKey = { source: 'env', ...extractRsaPublicKeyInfo(envPem) };
    return cachedKey;
  }
  if (cachedKey && cachedKey.source === 'db') return cachedKey;
  if (!db) {
    throw new Error('Database connection required to load addon signing key.');
  }

  const existing = await db.query(
    `SELECT id, public_modulus_b64url, public_exponent, private_key_pem
     FROM addon_signing_keys WHERE active = true ORDER BY created_at ASC LIMIT 1`
  );
  if (existing.rowCount > 0) {
    cachedKey = { source: 'db', ...extractRsaPublicKeyInfo(existing.rows[0].private_key_pem) };
    return cachedKey;
  }

  // Generate once with a PostgreSQL advisory lock so concurrent requests never create duplicate keys.
  const client = await db.connect();
  try {
    await client.query('BEGIN');
    await client.query('SELECT pg_advisory_xact_lock(716249)');
    const again = await client.query(
      `SELECT id, private_key_pem FROM addon_signing_keys WHERE active = true ORDER BY created_at ASC LIMIT 1`
    );
    let pem;
    if (again.rowCount > 0) {
      pem = again.rows[0].private_key_pem;
    } else {
      const generated = generateAddonSigningKeypair();
      pem = generated.privateKeyPem;
      await client.query(
        `INSERT INTO addon_signing_keys (id, public_modulus_b64url, public_exponent, private_key_pem, active)
         VALUES ($1, $2, $3, $4, true)
         ON CONFLICT (id) DO NOTHING`,
        [generated.keyId, generated.pubMod, generated.pubExp, pem]
      );
    }
    await client.query('COMMIT');
    cachedKey = { source: 'db', ...extractRsaPublicKeyInfo(pem) };
    return cachedKey;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
}

export function clearCachedAddonSigningKey() {
  cachedKey = null;
}

export async function buildSignedGuildP2pBundle(db, guildId, sharedGuildPayload, nowSec = Math.floor(Date.now() / 1000)) {
  const key = await getOrCreateAddonSigningKey(db);
  const { sections, hashes, contentHash } = encodeGuildSections(sharedGuildPayload);

  let updatedAt = nowSec;
  let manifest;
  let signature;

  if (db && guildId) {
    const prev = await db.query(
      `SELECT content_hash, updated_at, key_id, manifest, signature
       FROM guild_addon_snapshots WHERE guild_id = $1`,
      [guildId]
    );
    if (prev.rowCount > 0) {
      const row = prev.rows[0];
      const prevTs = Number(row.updated_at) || 0;
      if (row.content_hash === contentHash && row.key_id === key.keyId && row.manifest && row.signature) {
        updatedAt = prevTs;
        manifest = row.manifest;
        signature = row.signature;
      } else {
        updatedAt = Math.max(nowSec, prevTs + 1);
      }
    }
  }

  if (!manifest || !signature) {
    manifest = buildCanonicalManifest(updatedAt, key.keyId, hashes);
    signature = signManifest(manifest, key.privateKey);
    if (db && guildId) {
      await db.query(
        `INSERT INTO guild_addon_snapshots (guild_id, content_hash, updated_at, key_id, manifest, signature, created_at)
         VALUES ($1, $2, $3, $4, $5, $6, now())
         ON CONFLICT (guild_id) DO UPDATE SET
           content_hash = EXCLUDED.content_hash,
           updated_at = EXCLUDED.updated_at,
           key_id = EXCLUDED.key_id,
           manifest = EXCLUDED.manifest,
           signature = EXCLUDED.signature,
           created_at = now()`,
        [guildId, contentHash, updatedAt, key.keyId, manifest, signature]
      );
    }
  }

  return {
    ver: 1,
    ts: updatedAt,
    keyId: key.keyId,
    pubMod: key.pubMod,
    pubExp: key.pubExp,
    contentHash,
    manifest,
    sig: signature,
    hashes,
    sections,
  };
}

export { unescapeField };
