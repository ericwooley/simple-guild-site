import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {
  buildCanonicalManifest,
  decodeSectionWire,
  encodeGuildSections,
  encodeSectionWire,
  formatPublicKeyLua,
  generateAddonSigningKeypair,
  lzssCompress,
  lzssDecompress,
  signManifest,
  verifyManifestSignature,
} from '../src/server/addonP2p.mjs';

const ROOT = path.resolve(path.dirname(new URL(import.meta.url).pathname), '..');

function sampleGuildPayload(overrides = {}) {
  const recipes = [];
  for (let i = 1; i <= 60; i++) {
    recipes.push({
      id: 1000 + i,
      itemId: 5000 + i,
      name: `Greater Potion of Testing #${i}`,
      prof: i % 2 === 0 ? 'Alchemy' : 'Enchanting',
      crafters: [
        { name: 'Aldric', rank: 225 },
        { name: 'Super Inge', rank: 200 },
      ],
    });
  }
  return {
    guildName: 'Band of the Helping Hand',
    summary: {
      bankGold: '42g 15s 8c',
      bankValue: '19g 50s',
      uniqueItems: 2,
      liquidationDays: 7,
      liquidationCount: 1,
      memberCount: 2,
    },
    bank: [
      { itemId: 13446, suffixId: -12, enchantId: 0, name: 'Major Healing Potion', count: 20, q: 1, cls: 'Consumable', loc: 'Guild bank · Tab 1', donor: 'Aldric', ageDays: 2, liq: false },
      { itemId: 7488, suffixId: 0, enchantId: 15, name: 'Captain\'s Circlet\tSpecial', count: 1, q: 3, cls: 'Armor', loc: 'Bank character · Linda', donor: 'Super Inge', ageDays: 11, liq: true },
    ],
    members: [
      { name: 'Aldric', rank: 'Guild Master', level: 40, standing: 'Exalted', rep: 320, repQ: 5, donated: '25g', donatedQ: 4, net: '+25g', netNeg: false, main: 'Aldric', titles: ['Guild Alchemist', 'Master Crafter'], plug: 'Happy to craft pots\\flasks\nWhisper anytime!' },
      { name: 'Altboy', rank: 'Member', level: 18, standing: 'Neutral', rep: 0, repQ: 0, donated: '', donatedQ: 0, net: '-2g', netNeg: true, main: 'Aldric', titles: [], plug: '' },
    ],
    activity: [
      { kind: 'thanks', actor: 'Super Inge', target: 'Aldric', summary: 'Saved our dungeon run!', ageDays: 0 },
      { kind: 'donation', actor: 'Aldric', target: '', summary: 'Major Healing Potion x20 (4g)', ageDays: 1 },
    ],
    frontMessage: { title: 'Guild Notice', text: 'Raid night is Friday!\nBring flasks & potions.' },
    news: [{ title: 'Welcome', author: 'Aldric', text: 'Line 1\nLine 2\tTabbed' }],
    macros: [{ title: 'Thank Macro', body: '/g Thanks for helping!\n/wave' }],
    recipes,
    ...overrides,
  };
}

test('lzssCompress and lzssDecompress round-trip small, large, and UTF-8 payloads with compression', () => {
  for (const input of ['', 'hi', 'abcdefghijklmno', 'AAAA'.repeat(200), 'Band of the Helping Hand · Potions & Elixirs\n'.repeat(80)]) {
    const src = Buffer.from(input, 'utf8');
    const comp = lzssCompress(src);
    const out = lzssDecompress(comp);
    assert.deepEqual(out, src);
  }
  const repeated = Buffer.from('Greater Healing Potion\tAlchemy\t1:225,2:200\n'.repeat(120), 'utf8');
  const comp = lzssCompress(repeated);
  assert.ok(comp.length < repeated.length * 0.25, `expected strong compression, got ${comp.length} vs ${repeated.length}`);
});

test('RSA-2048 manifest signing verifies cleanly and rejects tampering', () => {
  const kp = generateAddonSigningKeypair();
  const kp2 = generateAddonSigningKeypair();
  const encoded = encodeGuildSections(sampleGuildPayload());
  const manifest = buildCanonicalManifest(1796700000, kp.keyId, encoded.hashes);
  const sig = signManifest(manifest, kp.privateKey);

  assert.equal(verifyManifestSignature(manifest, sig, kp.publicKey), true);
  assert.equal(verifyManifestSignature(manifest + 'x', sig, kp.publicKey), false);
  assert.equal(verifyManifestSignature(manifest, sig, kp2.publicKey), false);

  const pubLua = formatPublicKeyLua(kp);
  assert.match(pubLua, new RegExp(`keyId = "${kp.keyId}"`));
  assert.match(pubLua, new RegExp(`pubMod = "${kp.pubMod}"`));
});

test('cross-language Lua 5.1 (LuaJIT) and Lua 5.5 verify Node RSA-2048 signatures, decode LZSS sections, and run lowest-ID P2P election', () => {
  const kp = generateAddonSigningKeypair();
  const wrongKp = generateAddonSigningKeypair();

  const oldPayload = sampleGuildPayload({
    summary: { bankGold: '10g', bankValue: '5g', uniqueItems: 1, liquidationDays: 7, liquidationCount: 0, memberCount: 2 },
    bank: [{ itemId: 118, suffixId: 0, enchantId: 0, name: 'Old Potion', count: 5, q: 1, cls: 'Consumable', loc: 'Tab 1', donor: '', ageDays: 1, liq: false }],
  });
  const newPayload = sampleGuildPayload();

  const oldEnc = encodeGuildSections(oldPayload);
  const oldMan = buildCanonicalManifest(1796700100, kp.keyId, oldEnc.hashes);
  const oldSig = signManifest(oldMan, kp.privateKey);

  const newEnc = encodeGuildSections(newPayload);
  const newMan = buildCanonicalManifest(1796700200, kp.keyId, newEnc.hashes);
  const newSig = signManifest(newMan, kp.privateKey);
  const forgedSig = signManifest(newMan, wrongKp.privateKey);

  // Sanity check that recipes hash is identical between old and new so differential sync skips recipes!
  assert.equal(oldEnc.hashes.recipes, newEnc.hashes.recipes);
  assert.notEqual(oldEnc.hashes.bank, newEnc.hashes.bank);

  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'hhg-p2p-test-'));
  try {
    const fixtureLua = [
      'return {',
      `  keyId = ${JSON.stringify(kp.keyId)},`,
      `  pubMod = ${JSON.stringify(kp.pubMod)},`,
      `  wrongPubMod = ${JSON.stringify(wrongKp.pubMod)},`,
      `  forgedSig = ${JSON.stringify(forgedSig)},`,
      '  oldBundle = {',
      `    ver = 1, ts = 1796700100, keyId = ${JSON.stringify(kp.keyId)}, pubMod = ${JSON.stringify(kp.pubMod)}, pubExp = 65537,`,
      `    contentHash = ${JSON.stringify(oldEnc.contentHash)}, manifest = ${JSON.stringify(oldMan)}, sig = ${JSON.stringify(oldSig)},`,
      `    hashes = { ${Object.entries(oldEnc.hashes).map(([k, v]) => `${k}=${JSON.stringify(v)}`).join(', ')} },`,
      `    sections = { ${Object.entries(oldEnc.sections).map(([k, v]) => `${k}=${JSON.stringify(v)}`).join(', ')} },`,
      '  },',
      '  newBundle = {',
      `    ver = 1, ts = 1796700200, keyId = ${JSON.stringify(kp.keyId)}, pubMod = ${JSON.stringify(kp.pubMod)}, pubExp = 65537,`,
      `    contentHash = ${JSON.stringify(newEnc.contentHash)}, manifest = ${JSON.stringify(newMan)}, sig = ${JSON.stringify(newSig)},`,
      `    hashes = { ${Object.entries(newEnc.hashes).map(([k, v]) => `${k}=${JSON.stringify(v)}`).join(', ')} },`,
      `    sections = { ${Object.entries(newEnc.sections).map(([k, v]) => `${k}=${JSON.stringify(v)}`).join(', ')} },`,
      '  },',
      '}',
    ].join('\n');
    const fixturePath = path.join(tmpDir, 'fixture.lua');
    fs.writeFileSync(fixturePath, fixtureLua, 'utf8');

    const harnessLua = `
local root = arg[1]
local fix = dofile(arg[2])

local function loadInEnv(file, env)
  local chunk, err = loadfile(file)
  assert(chunk, err)
  if setfenv then
    setfenv(chunk, env)
    return chunk()
  else
    local c2, e2 = loadfile(file, "t", env)
    assert(c2, e2)
    return c2()
  end
end

-- Shared virtual clock & GUILD bus for 3-peer simulation
local now = 0
local timers = {}
local busLog = {}
local peers = {}

local function scheduleAt(delay, fn)
  timers[#timers + 1] = { at = now + delay, fn = fn, ran = false }
end

local function stepTimers(maxTime)
  while true do
    local nextIdx, nextAt = nil, nil
    for i, t in ipairs(timers) do
      if not t.ran and t.at <= maxTime and (not nextAt or t.at < nextAt) then
        nextAt = t.at
        nextIdx = i
      end
    end
    if not nextIdx then break end
    local t = timers[nextIdx]
    t.ran = true
    now = t.at
    t.fn()
  end
  now = maxTime
end

local function makePeer(name, peerId, bridgeBundle)
  local env = setmetatable({}, { __index = _G })
  env.GetTime = function() return now end
  env.HelpingHandGuildDB = {}
  env.HelpingHandGuild_ServerPublicKey = { keyId = fix.keyId, pubMod = fix.pubMod, pubExp = 65537 }
  env.HelpingHandGuild_Data = bridgeBundle and { updatedAt = bridgeBundle.ts, p2p = bridgeBundle, bank = {}, recipes = {}, members = {} } or {}
  loadInEnv(root .. "/addon/HelpingHandGuild/Core.lua", env)
  loadInEnv(root .. "/addon/HelpingHandGuild/Crypto.lua", env)
  loadInEnv(root .. "/addon/HelpingHandGuild/Sync.lua", env)
  local G = env.HelpingHandGuild
  local S = G.Sync
  G.Init()
  S.peerIdOverride = peerId
  S.Schedule = function(delay, fn) scheduleAt(delay, fn) end
  local peer = { name = name, peerId = peerId, G = G, S = S, env = env, sent = {} }
  S.SendRaw = function(msg)
    assert(#msg <= 255, "Outbound P2P message exceeded 255 bytes: " .. tostring(#msg))
    assert(not msg:find("|", 1, true), "Outbound P2P message must never contain pipe escape char: " .. msg)
    assert(not msg:find("\\r", 1, true) and not msg:find("\\n", 1, true) and not msg:find("\\0", 1, true), "Outbound P2P message must never contain control chars")
    peer.sent[#peer.sent + 1] = msg
    busLog[#busLog + 1] = { from = name, msg = msg }
    for _, other in ipairs(peers) do
      if other ~= peer then
        other.S.OnAddonMessage(S.PREFIX, msg, "GUILD", name)
      end
    end
    return true
  end
  peers[#peers + 1] = peer
  return peer
end

-- 1. Direct crypto & tamper tests
local peerA = makePeer("OfficerLow", "Player-100-00000001", fix.newBundle)
local C = peerA.G.Crypto
assert(C.VerifyRSASHA256(fix.newBundle.manifest, fix.newBundle.sig, fix.pubMod, 65537) == true, "Valid RSA-2048 signature must verify")
assert(C.VerifyRSASHA256(fix.newBundle.manifest .. "!", fix.newBundle.sig, fix.pubMod, 65537) == false, "Tampered manifest must fail")
assert(C.VerifyRSASHA256(fix.newBundle.manifest, fix.forgedSig, fix.pubMod, 65537) == false, "Wrong-key signature must fail")
assert(C.VerifyRSASHA256(fix.newBundle.manifest, fix.newBundle.sig, fix.wrongPubMod, 65537) == false, "Mismatched public key must fail")
assert(C.VerifyRSASHA256(fix.newBundle.manifest, fix.newBundle.sig, fix.pubMod, 3) == false, "Unsupported exponent must fail")
assert(C.KeyIdFromModulus(fix.pubMod) == fix.keyId, "KeyId must match server SHA-256 fingerprint")

-- 2. Direct decode check of all 6 compressed sections
local decBank = peerA.S.DecodeSectionWire("bank", fix.newBundle.sections.bank)
assert(#decBank == 2 and decBank[1].itemId == 13446 and decBank[1].suffixId == -12)
assert(decBank[2].name == "Captain's Circlet\\tSpecial" and decBank[2].liq == true)
local decMembers = peerA.S.DecodeSectionWire("members", fix.newBundle.sections.members)
assert(#decMembers == 2 and decMembers[1].plug == "Happy to craft pots\\\\flasks\\nWhisper anytime!")
assert(#decMembers[1].titles == 2 and decMembers[1].titles[2] == "Master Crafter")
assert(decMembers[2].netNeg == true and decMembers[2].net == "-2g")
local decRecipes = peerA.S.DecodeSectionWire("recipes", fix.newBundle.sections.recipes)
assert(#decRecipes == 60 and decRecipes[1].prof == "Enchanting" and decRecipes[1].crafters[1].name == "Aldric" and decRecipes[1].crafters[1].rank == 225)

-- 3. 3-peer P2P election & differential sync simulation
local peerB = makePeer("OfficerHigh", "Player-100-00000099", fix.newBundle)
local peerC = makePeer("MemberOld", "Player-100-00000050", fix.oldBundle)

-- OfficerHigh advertises new data first; OfficerLow also has same new data (lower peerId -> must win!)
peerB.S.JoinElection(false, true)
stepTimers(30)

local aSentMan, bSentMan, anyRecipeSec = false, false, false
for _, m in ipairs(peerA.sent) do
  if m:sub(1, 4) == "MAN;" then aSentMan = true end
  if m:sub(1, 17) == "SEC;1796700200;6;" then anyRecipeSec = true end
end
for _, m in ipairs(peerB.sent) do
  if m:sub(1, 4) == "MAN;" or m:sub(1, 4) == "SEC;" then bSentMan = true end
end
assert(aSentMan == true, "Lowest-ID peer (OfficerLow) must win election and broadcast MAN")
assert(bSentMan == false, "Higher-ID peer (OfficerHigh) must stand down and send no MAN/SEC")
assert(anyRecipeSec == false, "Unchanged recipes section (secIdx 6) must be skipped by differential sync")

-- Verify MemberOld now has the full updated data live in G.Data() without /reload!
local cData = peerC.G.Data()
assert(cData.updatedAt == 1796700200, "MemberOld should advance to ts 1796700200")
assert(cData.summary and cData.summary.bankGold == "42g 15s 8c")
assert(#cData.bank == 2 and cData.bank[2].liq == true)
assert(#cData.members == 2 and cData.members[1].rep == 320)
assert(#cData.recipes == 60, "MemberOld should retain/decode unchanged 60 recipes")
assert(cData.frontMessage and cData.frontMessage.title == "Guild Notice")

-- 4. Verify forged manifest is rejected on receiver
local forgedMan = fix.newBundle.manifest:gsub("1796700200", "1796700999")
local forgedPayload = forgedMan .. "\\t" .. fix.forgedSig
local total = math.ceil(#forgedPayload / 205)
for i = 1, total do
  local chunk = forgedPayload:sub((i - 1) * 205 + 1, i * 205)
  peerC.S.OnAddonMessage(peerC.S.PREFIX, "MAN;1796700999;" .. i .. ";" .. total .. ";" .. chunk, "GUILD", "EvilPeer")
end
assert(peerC.G.Data().updatedAt == 1796700200, "Forged manifest must be rejected and not advance updatedAt")
assert(peerC.S.statusText == "Rejected invalid P2P signature")
print("CROSS_LANG_OK")
`;
    const harnessPath = path.join(tmpDir, 'harness.lua');
    fs.writeFileSync(harnessPath, harnessLua, 'utf8');

    for (const bin of ['lua', 'luajit']) {
      let resolved;
      try {
        resolved = execFileSync('which', [bin], { encoding: 'utf8' }).trim();
      } catch {
        continue;
      }
      const out = execFileSync(resolved, [harnessPath, ROOT, fixturePath], { encoding: 'utf8', timeout: 15000 });
      assert.match(out, /CROSS_LANG_OK/, `${bin} cross-language P2P verification failed: ${out}`);
    }
  } finally {
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
});
