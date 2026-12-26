#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${METER_SIGN_IDENTITY:?Set Developer ID Application identity}"
: "${METER_NOTARY_PROFILE:?Set an existing notarytool Keychain profile}"
app="$PWD/dist/Looppix Meter.app"
if [[ "$METER_SIGN_IDENTITY" != 'Developer ID Application:'* ]]; then
  echo 'A Developer ID Application signing identity is required.' >&2; exit 1
fi
codesign --force --options runtime --timestamp --sign "$METER_SIGN_IDENTITY" "$app"
codesign --verify --strict "$app"
ditto -c -k --sequesterRsrc --keepParent "$app" dist/Looppix-Meter-notarization.zip
xcrun notarytool submit dist/Looppix-Meter-notarization.zip --keychain-profile "$METER_NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose "$app"
echo 'App notarized. Recreate the distribution package and verify it on a clean Mac.'
