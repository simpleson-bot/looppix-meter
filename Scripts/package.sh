#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
project_root="$PWD"
source Scripts/release-guards.sh
version='0.10.0'
build='24'
app="$project_root/dist/Looppix Meter.app"
[[ -f "$app/Contents/MacOS/LooppixMeter" ]] || { echo 'Run Scripts/build.sh first.' >&2; exit 1; }
require_clean_tree
commit="$(git rev-parse HEAD)"
require_built_from "$project_root/dist/build-commit.txt" "$commit"
# Temporary staging is created by this script and contains no user source files.
meter_stage="$(mktemp -d -t looppix-meter-package)"
trap 'rm -rf "$meter_stage"' EXIT
ditto "$app" "$meter_stage/Looppix Meter.app"
require_app "$meter_stage/Looppix Meter.app" "$version" "$build"
"$meter_stage/Looppix Meter.app/Contents/MacOS/LooppixMeter" --check-resources
app_zip="$project_root/dist/Looppix-Meter-$version-beta-arm64.zip"
app_dmg="$project_root/dist/Looppix-Meter-$version-beta-arm64.dmg"
source_zip="$project_root/dist/Looppix-Meter-$version-source.zip"
rm -f "$app_zip" "$app_dmg" "$source_zip" "$project_root/dist/SHA256SUMS.txt"
ditto -c -k --sequesterRsrc --keepParent "$meter_stage/Looppix Meter.app" "$app_zip"
ln -s /Applications "$meter_stage/Applications"
for notice in LICENSE TRADEMARKS.md; do
  if [[ -f "$notice" ]]; then
    cmp "$notice" "$meter_stage/Looppix Meter.app/Contents/Resources/$notice"
    cp "$notice" "$meter_stage/"
  fi
done
cp README.md "$meter_stage/使用说明.md"
cp Docs/隐私说明.md "$meter_stage/隐私说明.md"
hdiutil create -volname 'Looppix Meter Test' -srcfolder "$meter_stage" -ov -format UDZO "$app_dmg"
# Exactly the files of the commit. Private and ignored files in the folder never get in.
git archive --format=zip --prefix=looppix-meter/ -o "$source_zip" "$commit"
python3 Scripts/finish-package.py "$commit" "$app_zip" "$source_zip" "$app_dmg"
