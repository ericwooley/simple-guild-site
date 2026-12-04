#!/usr/bin/env python3
"""Package only the installable addon source files."""
from pathlib import Path
import zipfile

root = Path(__file__).resolve().parents[1]
downloads = root / 'public' / 'downloads'
downloads.mkdir(parents=True, exist_ok=True)
desktop_bundled = root / 'desktop' / 'bundled_addons'
desktop_bundled.mkdir(parents=True, exist_ok=True)

packages = [
    (
        root / 'addon' / 'HelpingHand',
        'HelpingHand.zip',
        'HelpingHand',
        ['HelpingHand.toc', 'Core.lua', 'SyncData.lua', 'Collect.lua', 'GuildBank.lua', 'UI.lua', 'LICENSE', 'THIRD_PARTY.md'],
    ),
    (
        root / 'addon' / 'HelpingHandGuild',
        'HelpingHandGuild.zip',
        'HelpingHandGuild',
        ['HelpingHandGuild.toc', 'GuildData.lua', 'Core.lua', 'Tooltips.lua', 'Chat.lua', 'UI.lua'],
    ),
]

for source, zip_name, folder, files in packages:
    for out_dir in (downloads, desktop_bundled):
        target = out_dir / zip_name
        with zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED) as archive:
            for name in files:
                archive.write(source / name, f'{folder}/{name}')
        print(f'Created {target.relative_to(root)}')
