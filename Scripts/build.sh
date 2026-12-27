#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
project_root="$PWD"
swift build -c release
binary_dir="$(swift build -c release --show-bin-path)"
app="$project_root/dist/Looppix Meter.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary_dir/LooppixMeter" "$app/Contents/MacOS/LooppixMeter"
cp Assets/place-names.json "$app/Contents/Resources/place-names.json"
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
<key>CFBundleShortVersionString</key><string>0.9.8</string>
<key>CFBundleVersion</key><string>19</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>© 2026 LOOPPIX STUDIO. 测试版，非 OpenAI 官方产品。</string>
</dict></plist>
PLIST
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
# Ask the finished app itself whether it can read the bundled place names.
"$app/Contents/MacOS/LooppixMeter" --check-resources
printf 'Built: %s\n' "$app"
