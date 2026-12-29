#!/usr/bin/env python3
"""Check the finished packages and write the checksums of exactly these three files."""
import hashlib, subprocess, sys, zipfile
from pathlib import Path

RESOURCES = [('place-names.json', 'Assets/place-names.json'), ('hosting-asns.bin', 'Windows/Assets/hosting-asns.bin'),
             ('ipverse-as-metadata.txt', 'Windows/Assets/Notices/ipverse-as-metadata.txt')]
RESOURCES.append(('place-names-zh-Hant.json', 'Assets/place-names-zh-Hant.json'))
RESOURCES.extend((f'i18n/{lang}.json', f'Assets/i18n/{lang}.json') for lang in ('zh-Hans', 'zh-Hant', 'en'))
PREFIX = 'looppix-meter/'


def check_app(package, root):
    with zipfile.ZipFile(package) as archive:
        for name, source in RESOURCES:
            packed = [n for n in archive.namelist() if n.endswith('/Contents/Resources/' + name)]
            if len(packed) != 1:
                raise SystemExit(f'{name} is in the app package {len(packed)} times instead of once.')
            if archive.read(packed[0]) != (root / source).read_bytes():
                raise SystemExit(f'{name} in the app package differs from {source}.')


def check_source(package, root, commit):
    listed = subprocess.run(['git', 'ls-tree', '-r', '-z', '--name-only', commit], cwd=root, check=True, capture_output=True)
    expected = {PREFIX + name for name in listed.stdout.decode('utf-8').split('\0') if name}
    with zipfile.ZipFile(package) as archive:
        packed = {name for name in archive.namelist() if not name.endswith('/')}
    if packed != expected:
        raise SystemExit(f'The source package differs from the commit: {len(packed - expected)} extra, {len(expected - packed)} missing.')


def write_sums(files):
    lines = [hashlib.sha256(file.read_bytes()).hexdigest() + '  ' + file.name for file in files]
    (files[0].parent / 'SHA256SUMS.txt').write_bytes(('\n'.join(lines) + '\n').encode('utf-8'))


def main():
    commit, *names = sys.argv[1:]
    if len(names) != 3:
        raise SystemExit('Usage: finish-package.py <commit> <app zip> <source zip> <dmg>')
    app, source, image = (Path(name) for name in names)
    root = Path(__file__).resolve().parents[1]
    check_app(app, root)
    check_source(source, root, commit)
    write_sums([app, source, image])
    print('Packaged', app.name, source.name, image.name)


if __name__ == '__main__':
    main()
