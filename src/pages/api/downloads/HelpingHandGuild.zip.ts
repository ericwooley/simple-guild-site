import type { APIRoute } from 'astro';
import fs from 'node:fs/promises';
import path from 'node:path';
import { formatPublicKeyLua } from '../../../server/addonP2p.mjs';
import { getAddonSigningPublicKey } from '../../../server/service.mjs';
import { buildZip } from '../../../server/zip.mjs';

export const prerender = false;

const KIT_FILES = [
  'HelpingHandGuild.toc',
  'PublicKey.lua',
  'GuildData.lua',
  'Core.lua',
  'Crypto.lua',
  'Sync.lua',
  'Tooltips.lua',
  'Chat.lua',
  'UI.lua',
];

export const GET: APIRoute = async () => {
  try {
    const keyInfo = await getAddonSigningPublicKey();
    const addonDir = path.resolve(process.cwd(), 'addon', 'HelpingHandGuild');
    const entries = await Promise.all(
      KIT_FILES.map(async (name) => {
        if (name === 'PublicKey.lua') {
          return { name: `HelpingHandGuild/${name}`, data: Buffer.from(formatPublicKeyLua(keyInfo), 'utf8') };
        }
        return {
          name: `HelpingHandGuild/${name}`,
          data: await fs.readFile(path.join(addonDir, name)),
        };
      })
    );
    const zipBuf = buildZip(entries);
    return new Response(zipBuf, {
      status: 200,
      headers: {
        'content-type': 'application/zip',
        'content-disposition': 'attachment; filename="HelpingHandGuild.zip"',
        'cache-control': 'private, no-store',
      },
    });
  } catch (err) {
    console.error('Failed to build signed HelpingHandGuild.zip:', err instanceof Error ? err.message : err);
    return new Response('Unable to package guild addon right now.', { status: 500 });
  }
};
