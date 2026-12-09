#!/usr/bin/env node
/** Package only the installable addon source files into standard ZIP archives (zero dependencies). */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { buildZip } from '../src/server/zip.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, '..');
const downloads = path.join(root, 'public', 'downloads');
const desktopBundled = path.join(root, 'desktop', 'bundled_addons');

fs.mkdirSync(downloads, { recursive: true });
fs.mkdirSync(desktopBundled, { recursive: true });

const packages = [
  {
    source: path.join(root, 'addon', 'HelpingHand'),
    zipName: 'HelpingHand.zip',
    folder: 'HelpingHand',
    files: ['HelpingHand.toc', 'Core.lua', 'SyncData.lua', 'P2PData.lua', 'Collect.lua', 'GuildBank.lua', 'P2PSeed.lua', 'UI.lua', 'LICENSE', 'THIRD_PARTY.md'],
  },
  {
    source: path.join(root, 'addon', 'HelpingHandGuild'),
    zipName: 'HelpingHandGuild.zip',
    folder: 'HelpingHandGuild',
    files: ['HelpingHandGuild.toc', 'PublicKey.lua', 'GuildData.lua', 'Core.lua', 'Crypto.lua', 'Sync.lua', 'Tooltips.lua', 'Chat.lua', 'UI.lua'],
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
