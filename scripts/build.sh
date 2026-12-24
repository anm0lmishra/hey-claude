#!/bin/bash
# Builds "Hey Claude.app" into build/
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f Vendor/lib/libonnxruntime.dylib ] && [ -f Resources/models/speaker.onnx ] || { echo "Run scripts/setup.sh first"; exit 1; }
[ "$(ls Resources/voice/*.m4a 2>/dev/null | wc -l)" -eq 8 ] || { echo "Spoken lines are missing from Resources/voice"; exit 1; }
swift build -c release --product HeyClaude
APP="build/Hey Claude.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/"{MacOS,Frameworks,Resources}
cp .build/release/HeyClaude "$APP/Contents/MacOS/HeyClaude"
cp Vendor/lib/*.dylib "$APP/Contents/Frameworks/"
cp -R Resources/models Resources/voice "$APP/Contents/Resources/"
cp Info.plist "$APP/Contents/Info.plist"
if [ ! -f build/AppIcon.icns ]; then
  swift scripts/icon.swift build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/"
# With your own Apple Development certificate, macOS remembers the app's permissions across updates.
# Without one it still runs, but asks again after every rebuild. SIGN_ID picks a certificate; SIGN_ID=- uses none.
ID="${SIGN_ID:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
[ "${ID:--}" = - ] && echo "Signing without a certificate" || echo "Signing with your certificate"
codesign --force --timestamp=none --sign "${ID:--}" "$APP/Contents/Frameworks/"*.dylib
codesign --force --timestamp=none --sign "${ID:--}" --identifier local.hey-claude "$APP"
echo "Built $APP"
