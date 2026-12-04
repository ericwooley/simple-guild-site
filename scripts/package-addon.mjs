#!/usr/bin/env node
/** Package only the installable addon source files into standard ZIP archives (zero dependencies). */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { deflateRawSync } from 'node:zlib';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, '..');
const downloads = path.join(root, 'public', 'downloads');
const desktopBundled = path.join(root, 'desktop', 'bundled_addons');

fs.mkdirSync(downloads, { recursive: true });
fs.mkdirSync(desktopBundled, { recursive: true });

// Standard IEEE 802.3 CRC-32 table
const crcTable = new Uint32Array(256);
for (let i = 0; i < 256; i++) {
  let c = i;
  for (let k = 0; k < 8; k++) {
    c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
  }
  crcTable[i] = c >>> 0;
}

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    c = crcTable[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  }
  return (c ^ 0xffffffff) >>> 0;
}

function buildZip(entries) {
  const localParts = [];
  const centralParts = [];
  let offset = 0;

  for (const { name, data } of entries) {
    const nameBuf = Buffer.from(name, 'utf8');
    const crc = crc32(data);
    const compressed = deflateRawSync(data);

    const local = Buffer.alloc(30 + nameBuf.length);
    local.writeUInt32LE(0x04034b50, 0); // local file header signature
    local.writeUInt16LE(20, 4);         // version needed to extract (2.0)
    local.writeUInt16LE(0x0800, 6);     // UTF-8 filename flag
    local.writeUInt16LE(8, 8);          // deflate compression
    local.writeUInt16LE(0, 10);         // mod time
    local.writeUInt16LE(0x5421, 12);    // mod date (2022-01-01)
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(compressed.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(nameBuf.length, 26);
    local.writeUInt16LE(0, 28);
    nameBuf.copy(local, 30);

    const central = Buffer.alloc(46 + nameBuf.length);
    central.writeUInt32LE(0x02014b50, 0); // central directory header signature
    central.writeUInt16LE(20, 4);         // version made by
    central.writeUInt16LE(20, 6);         // version needed
    central.writeUInt16LE(0x0800, 8);     // UTF-8 filename flag
    central.writeUInt16LE(8, 10);         // deflate
    central.writeUInt16LE(0, 12);         // mod time
    central.writeUInt16LE(0x5421, 14);    // mod date
    central.writeUInt32LE(crc, 16);
    central.writeUInt32LE(compressed.length, 20);
    central.writeUInt32LE(data.length, 24);
    central.writeUInt16LE(nameBuf.length, 28);
    central.writeUInt16LE(0, 30);
    central.writeUInt16LE(0, 32);
    central.writeUInt16LE(0, 34);
    central.writeUInt16LE(0, 36);
    central.writeUInt32LE(0, 38);
    central.writeUInt32LE(offset, 42);
    nameBuf.copy(central, 46);

    localParts.push(local, compressed);
    centralParts.push(central);
    offset += local.length + compressed.length;
  }

  const centralBuf = Buffer.concat(centralParts);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0); // end of central directory signature
  eocd.writeUInt16LE(0, 4);
  eocd.writeUInt16LE(0, 6);
  eocd.writeUInt16LE(entries.length, 8);
  eocd.writeUInt16LE(entries.length, 10);
  eocd.writeUInt32LE(centralBuf.length, 12);
  eocd.writeUInt32LE(offset, 16);
  eocd.writeUInt16LE(0, 20);

  return Buffer.concat([...localParts, centralBuf, eocd]);
}

const packages = [
  {
    source: path.join(root, 'addon', 'HelpingHand'),
    zipName: 'HelpingHand.zip',
    folder: 'HelpingHand',
    files: ['HelpingHand.toc', 'Core.lua', 'SyncData.lua', 'Collect.lua', 'GuildBank.lua', 'UI.lua', 'LICENSE', 'THIRD_PARTY.md'],
  },
  {
    source: path.join(root, 'addon', 'HelpingHandGuild'),
    zipName: 'HelpingHandGuild.zip',
    folder: 'HelpingHandGuild',
    files: ['HelpingHandGuild.toc', 'GuildData.lua', 'Core.lua', 'Tooltips.lua', 'Chat.lua', 'UI.lua'],
  },
];

for (const pkg of packages) {
  const entries = pkg.files.map(name => ({
    name: `${pkg.folder}/${name}`,
    data: fs.readFileSync(path.join(pkg.source, name)),
  }));
  const zipBuf = buildZip(entries);
  for (const outDir of [downloads, desktopBundled]) {
    const target = path.join(outDir, pkg.zipName);
    fs.writeFileSync(target, zipBuf);
    console.log(`Created ${path.relative(root, target)}`);
  }
}
