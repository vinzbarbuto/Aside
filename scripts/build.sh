#!/bin/bash
# Compila e assembla dist/Foglio.app, widget compreso. Uso: scripts/build.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
config=${1:-release}
sign=${SIGN_IDENTITY:--}   # "-" = firma locale; altrimenti il nome del certificato

swift build -c "$config" --product Foglio
swift build -c "$config" --product FoglioWidget
bin=$(swift build -c "$config" --show-bin-path)

app=dist/Foglio.app
appex=$app/Contents/PlugIns/FoglioWidget.appex
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$appex/Contents/MacOS"
cp "$bin/Foglio" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp "$bin/FoglioWidget" "$appex/Contents/MacOS/"
cp Resources/Widget-Info.plist "$appex/Contents/Info.plist"

# SwiftPM dichiara come SDK la versione minima: senza questa correzione macOS usa lo stile grafico di macOS 15.
sdk=$(xcrun --sdk "${SDKROOT:-macosx}" --show-sdk-version)
for binary in "$app/Contents/MacOS/Foglio" "$appex/Contents/MacOS/FoglioWidget"; do
    xcrun vtool -set-build-version macos 15.0 "$sdk" -replace -output "$binary" "$binary" 2>/dev/null
done

codesign --force --options runtime --entitlements Resources/Widget.entitlements --sign "$sign" "$appex"
codesign --force --options runtime --sign "$sign" "$app"
codesign --verify --deep --strict "$app"
echo "Pronto: $app"
