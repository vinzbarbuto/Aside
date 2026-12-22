#!/bin/bash
# Builds and assembles dist/Foglio.app, widget included. Usage: scripts/build.sh [debug|release]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
config=${1:-release}
sign=${SIGN_IDENTITY:--}   # "-" = local signature; otherwise the certificate name

processor=$(xcrun --find appintentsmetadataprocessor 2>/dev/null) || { echo "The widget needs Xcode (select it with xcode-select)." >&2; exit 1; }

swift build -c "$config" --product Foglio
swift build -c "$config" --product FoglioWidget
bin=$(swift build -c "$config" --show-bin-path)

app=dist/Foglio.app
appex=$app/Contents/PlugIns/FoglioWidget.appex
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$appex/Contents/MacOS" "$appex/Contents/Resources"
cp "$bin/Foglio" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp "$bin/FoglioWidget" "$appex/Contents/MacOS/"
cp Resources/Widget-Info.plist "$appex/Contents/Info.plist"
# A new number for every build: with the same one macOS may keep using the widget it already knows.
build=$(date +%Y%m%d.%H%M%S)
for plist in "$app/Contents/Info.plist" "$appex/Contents/Info.plist"; do plutil -replace CFBundleVersion -string "$build" "$plist"; done
cp -R Resources/App/*.lproj "$app/Contents/Resources/"
cp -R Resources/Widget/*.lproj "$appex/Contents/Resources/"

# Metadata for the widget's buttons: Xcode generates it by itself, SwiftPM does not.
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
objects=$(dirname "$bin")/../Intermediates.noindex/Foglio.build/$(basename "$bin")/FoglioWidget-p.build
find "$objects" -name '*.swiftconstvalues' > "$work/values"
find "$PWD/Sources/FoglioWidget" -name '*.swift' > "$work/sources"
"$processor" --output "$appex/Contents/Resources" --module-name FoglioWidget --sdk-root "$(xcrun --show-sdk-path)" \
    --toolchain-dir "$(dirname "$(dirname "$(dirname "$processor")")")" --xcode-version "$(xcodebuild -version | awk 'END{print $NF}')" \
    --platform-family macOS --deployment-target 15.0 --target-triple arm64-apple-macos15.0 \
    --source-file-list "$work/sources" --swift-const-vals-list "$work/values" --force --quiet-warnings
grep -q SetTaskIntent "$appex/Contents/Resources/Metadata.appintents/extract.actionsdata"

# SwiftPM declares the minimum version as the SDK: without this fix macOS would use the macOS 15 look.
sdk=$(xcrun --sdk "${SDKROOT:-macosx}" --show-sdk-version)
for binary in "$app/Contents/MacOS/Foglio" "$appex/Contents/MacOS/FoglioWidget"; do
    xcrun vtool -set-build-version macos 15.0 "$sdk" -replace -output "$binary" "$binary" 2>/dev/null
done

codesign --force --options runtime --entitlements Resources/Widget.entitlements --sign "$sign" "$appex"
codesign --force --options runtime --sign "$sign" "$app"
codesign --verify --deep --strict "$app"
echo "Ready: $app"
