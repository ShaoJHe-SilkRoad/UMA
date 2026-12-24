#!/usr/bin/env python3
"""Puts AUV's Chrome extension together: its own files, and the page readers it
shares with the Safari extension.

    python3 script/chrome_extension.py <repository> <new folder>
"""
import re
import shutil
import sys
from pathlib import Path

FOLDER_NAME = 'AUV Browser Companion'
OWN_FILES = ('manifest.json', 'background-loader.js', 'background-chrome.js', 'appearance.html', 'appearance.js')
ICONS = ('light-16.png', 'light-32.png', 'dark-16.png', 'dark-32.png', 'off-16.png', 'off-32.png',
         'extension-48.png', 'extension-128.png')


def assemble(source_root, destination):
    """Copies exactly the files the extension names; a missing one is an error."""
    extension = Path(source_root) / 'BrowserExtension'
    destination = Path(destination)
    destination.mkdir(parents=True, exist_ok=False)
    chrome = extension / 'Chrome'
    shared = sorted({name for own in OWN_FILES
                     for name in re.findall(r'Shared/([\w.-]+\.js)', (chrome / own).read_text(encoding='utf-8'))})
    if not shared:
        raise ValueError('CHROME_EXTENSION_NAMES_NO_SHARED_SCRIPTS')
    files = [(chrome / name, name) for name in OWN_FILES]
    files += [(chrome / 'icons' / name, f'icons/{name}') for name in ICONS]
    files += [(extension / 'Shared' / name, f'Shared/{name}') for name in shared]
    for origin, name in files:
        if not origin.is_file() or origin.is_symlink():
            raise ValueError(f'CHROME_EXTENSION_FILE_MISSING {name}')
        target = destination / name
        target.parent.mkdir(exist_ok=True)
        shutil.copyfile(origin, target)
        target.chmod(0o644)
        target.parent.chmod(0o755)
    return [name for _, name in files]


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    print('\n'.join(assemble(sys.argv[1], sys.argv[2])))
