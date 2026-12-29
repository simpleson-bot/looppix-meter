#!/usr/bin/env python3
"""Render fresh synthetic scenes on macOS and apply all the existing layout checks."""
import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
languages = ['zh-Hans', 'zh-Hant', 'en']
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--lang', choices=languages, action='append', help='repeat to select languages, default all')
args = parser.parse_args()
app = root / 'dist/Looppix Meter.app/Contents/MacOS/LooppixMeter'
if not app.is_file():
    parser.error('Run Scripts/build.sh on macOS first.')
output = Path(tempfile.mkdtemp(prefix='language-previews-', dir=root / '.build'))
print('Previews in', output, flush=True)
failed = []
scenes = {}
for lang in args.lang or languages:
    folder = output / lang
    try:
        subprocess.run([str(app), '--render-previews', str(folder), '--lang', lang], cwd=root, check=True)
        subprocess.run([sys.executable, str(root / 'Scripts/check-preview-layout.py'), str(folder)], check=True)
        metrics = json.loads((folder / 'render-metrics.json').read_text(encoding='utf-8'))
        scenes[lang] = set(metrics)
        for name in metrics:
            if not (folder / (name + '.png')).stat().st_size:
                raise ValueError('empty preview: ' + name)
        print(lang, len(metrics), 'previews checked')
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(lang, error, file=sys.stderr)
        failed.append(lang)
if failed:
    raise SystemExit('Failed: ' + ', '.join(failed))
if any(names != next(iter(scenes.values())) for names in scenes.values()):
    raise SystemExit('Languages rendered different sets of scenes.')
if len(scenes) > 1:
    for name in ['light-font-extraLarge', 'dark-tool-settings-extraLarge']:
        if len({(output / lang / (name + '.png')).read_bytes() for lang in scenes}) != len(scenes):
            raise SystemExit('Identical localized previews for ' + name)
