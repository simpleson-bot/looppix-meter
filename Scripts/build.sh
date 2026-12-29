#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
project_root="$PWD"
source Scripts/release-guards.sh
commit="$(git rev-parse HEAD)"
changes="$(uncommitted_files)"
if [[ -n "$changes" ]]; then commit='uncommitted files'; fi
swift build -c release
binary_dir="$(swift build -c release --show-bin-path)"
# Put together in a new folder, so that nothing of an older app gets signed along.
stage="$(mktemp -d "$project_root/.build/app-stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Looppix Meter.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary_dir/LooppixMeter" "$app/Contents/MacOS/LooppixMeter"
cp Assets/place-names.json Assets/place-names-zh-Hant.json "$app/Contents/Resources/"
mkdir -p "$app/Contents/Resources/i18n"
cp Assets/i18n/{zh-Hans,zh-Hant,en}.json "$app/Contents/Resources/i18n/"
for notice in LICENSE TRADEMARKS.md; do
  if [[ -f "$notice" ]]; then cp "$notice" "$app/Contents/Resources/"; fi
done
# The list of hosting networks is shared with Windows; its CC0 notice goes along.
cp Windows/Assets/hosting-asns.bin "$app/Contents/Resources/hosting-asns.bin"
cp Windows/Assets/Notices/ipverse-as-metadata.txt "$app/Contents/Resources/ipverse-as-metadata.txt"
swift Scripts/GenerateIcon.swift "$project_root" "$project_root/.build/AppIcon.iconset"
iconutil -c icns "$project_root/.build/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>studio.looppix.meter</string>
<key>CFBundleName</key><string>Looppix Meter</string>
<key>CFBundleDisplayName</key><string>Looppix Meter</string>
<key>CFBundleExecutable</key><string>LooppixMeter</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.10.0</string>
<key>CFBundleVersion</key><string>24</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key>
<array><string>zh-Hans</string><string>zh-Hant</string><string>en</string></array>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>Copyright © 2026 Looppix Studio</string>
</dict></plist>
PLIST
# Debug entries name the folders of whoever built this. They have to go before signing.
binary="$app/Contents/MacOS/LooppixMeter"
strip -S "$binary"
for private_path in "$HOME/" "$project_root/"; do
  refuse_text "$private_path" "$binary"
done
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
# Ask the finished app itself whether it can read the bundled tables.
"$binary" --check-resources
# Only a finished app takes the place of the one before.
finished="$project_root/dist/Looppix Meter.app"
mkdir -p "$project_root/dist"
rm -rf "$finished" "$project_root/dist/build-commit.txt"
mv "$app" "$finished"
printf '%s\n' "$commit" > "$project_root/dist/build-commit.txt"
printf 'Built: %s\n' "$finished"
