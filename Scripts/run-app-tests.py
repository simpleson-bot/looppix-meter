#!/usr/bin/env python3
"""Compile real app components into an isolated, non-UI regression harness."""
from pathlib import Path
import shutil, subprocess, tempfile
root = Path(__file__).resolve().parents[1]
sources = sorted((root/'Sources/MeterCore').glob('*.swift'))
sources += [p for p in sorted((root/'Sources/LooppixMeter').glob('*.swift')) if p.name != 'main.swift']
with tempfile.TemporaryDirectory(prefix='looppix-app-check-') as directory:
    merged = Path(directory)/'AppChecks.swift'
    merged.write_text('\n'.join(p.read_text().replace('import MeterCore\n', '') for p in sources) + '\n' + (root/'Tests/AppChecks.swift').read_text())
    binary = Path(directory)/'checks'
    # A plain program finds its resources in its own folder.
    shutil.copy(root/'Assets/place-names.json', directory)
    subprocess.run(['swiftc', '-parse-as-library', str(merged), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
