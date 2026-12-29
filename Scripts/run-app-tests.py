#!/usr/bin/env python3
"""Compile real app components into an isolated, non-UI regression harness."""
from pathlib import Path
import platform, shutil, subprocess, tempfile
root = Path(__file__).resolve().parents[1]
sources = sorted((root/'Sources/MeterCore').glob('*.swift'))
sources += [p for p in sorted((root/'Sources/LooppixMeter').glob('*.swift')) if p.name != 'main.swift']
sources += [root/'Tests/PanelChecks.swift', root/'Tests/AppChecks.swift']
with tempfile.TemporaryDirectory(prefix='looppix-app-check-') as directory:
    merged = Path(directory)/'AppChecks.swift'
    merged.write_text('\n'.join(p.read_text(encoding='utf-8').replace('import MeterCore\n', '') for p in sources), encoding='utf-8')
    binary = Path(directory)/'checks'
    # A plain program finds its resources in its own folder.
    shutil.copy(root/'Assets/place-names.json', directory)
    shutil.copy(root/'Assets/place-names-zh-Hant.json', directory)
    shutil.copytree(root/'Assets/i18n', Path(directory)/'i18n')
    shutil.copy(root/'Windows/Assets/hosting-asns.bin', directory)
    # The same minimum system as in Package.swift, which a plain swiftc does not read.
    subprocess.run(['swiftc', '-target', f'{platform.machine()}-apple-macosx14.0', '-parse-as-library', str(merged), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
