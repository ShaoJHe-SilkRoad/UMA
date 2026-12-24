#!/usr/bin/env python3
"""Puts AUV's Chrome extension together: its own files, and the page readers it
shares with the Safari extension.

    python3 script/chrome_extension.py <repository> <new folder>
    python3 script/chrome_extension.py --store <repository> <new file.zip>

The folder is what AUV carries and the person loads by hand. The ZIP is what is
uploaded to the Chrome Web Store: the same files without the manifest's key,
because the store gives its copy an ID of its own.
"""
import json
import re
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

FOLDER_NAME = 'AUV Browser Companion'
OWN_FILES = ('manifest.json', 'background-loader.js', 'background-chrome.js', 'appearance.html', 'appearance.js',
             'popup.html', 'popup.css', 'popup.js', '_locales/en/messages.json', '_locales/zh_CN/messages.json')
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
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(origin, target)
        target.chmod(0o644)
        for folder in target.relative_to(destination).parents:
            (destination / folder).chmod(0o755)
    return [name for _, name in files]


def store_package(source_root, archive):
    """The ZIP for the Chrome Web Store; the same source gives the same bytes."""
    archive = Path(archive)
    if archive.exists():
        raise ValueError(f'CHROME_STORE_PACKAGE_EXISTS {archive}')
    with tempfile.TemporaryDirectory() as folder:
        made = Path(folder) / 'extension'
        names = assemble(source_root, made)
        manifest = json.loads((made / 'manifest.json').read_text(encoding='utf-8'))
        del manifest['key']
        (made / 'manifest.json').write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
        with zipfile.ZipFile(archive, 'x', zipfile.ZIP_DEFLATED) as out:
            for name in sorted(names):
                entry = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
                entry.compress_type = zipfile.ZIP_DEFLATED
                entry.external_attr = 0o644 << 16
                out.writestr(entry, (made / name).read_bytes())
    return sorted(names)


if __name__ == '__main__':
    arguments = sys.argv[1:]
    if len(arguments) == 3 and arguments[0] == '--store':
        print('\n'.join(store_package(*arguments[1:])))
    elif len(arguments) == 2:
        print('\n'.join(assemble(*arguments)))
    else:
        sys.exit(__doc__)
