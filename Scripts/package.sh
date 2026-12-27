#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
project_root="$PWD"
app="$project_root/dist/Looppix Meter.app"
[[ -f "$app/Contents/MacOS/LooppixMeter" ]] || { echo 'Run Scripts/build.sh first.' >&2; exit 1; }
# Temporary staging is created by this script and contains no user source files.
meter_stage="$(mktemp -d -t looppix-meter-package)"
trap 'rm -rf "$meter_stage"' EXIT
ditto "$app" "$meter_stage/Looppix Meter.app"
"$meter_stage/Looppix Meter.app/Contents/MacOS/LooppixMeter" --check-resources
ln -s /Applications "$meter_stage/Applications"
cp README.md "$meter_stage/使用说明.md"
cp Docs/隐私说明.md "$meter_stage/隐私说明.md"
ditto -c -k --sequesterRsrc --keepParent "$app" "$project_root/dist/Looppix-Meter-0.9.9-beta-arm64.zip"
hdiutil create -volname 'Looppix Meter Test' -srcfolder "$meter_stage" -ov -format UDZO "$project_root/dist/Looppix-Meter-0.9.9-beta-arm64.dmg"
python3 - <<'PY'
from pathlib import Path
import zipfile,hashlib
root=Path.cwd()
with zipfile.ZipFile(root/'dist/Looppix-Meter-0.9.9-source.zip','w',zipfile.ZIP_DEFLATED) as archive:
 for p in sorted(root.rglob('*')):
  rel=p.relative_to(root)
  if any(part in ['.build','dist','.git','.DS_Store','__pycache__','bin','obj'] for part in rel.parts) or not p.is_file():continue
  archive.write(p,'looppix-meter/'+str(rel))
with zipfile.ZipFile(root/'dist/Looppix-Meter-0.9.9-beta-arm64.zip') as archive:
 for name,source in [('place-names.json','Assets/place-names.json'),('hosting-asns.bin','Windows/Assets/hosting-asns.bin'),
                     ('ipverse-as-metadata.txt','Windows/Assets/Notices/ipverse-as-metadata.txt')]:
  packed=[n for n in archive.namelist() if n.endswith('/Contents/Resources/'+name)]
  assert len(packed)==1 and archive.read(packed[0])==(root/source).read_bytes(),name+' missing from the app zip'
files=sorted((root/'dist').glob('*.zip'))+sorted((root/'dist').glob('*.dmg'))
(root/'dist/SHA256SUMS.txt').write_text('\n'.join(hashlib.sha256(p.read_bytes()).hexdigest()+'  '+p.name for p in files)+'\n')
print('Packaged',len(files),'artifacts')
PY
