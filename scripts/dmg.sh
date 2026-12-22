#!/bin/bash
# Builds the app and packs it into dist/Foglio-<version>.dmg, ready to share.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/build.sh release

app=dist/Foglio.app
# Debug information holds the paths of the Mac that built it: leave it out, then sign again.
appex=$app/Contents/PlugIns/FoglioWidget.appex
strip -S -x "$app/Contents/MacOS/Foglio" "$appex/Contents/MacOS/FoglioWidget" 2>/dev/null
codesign --force --options runtime --entitlements Resources/Widget.entitlements --sign "${SIGN_IDENTITY:--}" "$appex"
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --deep --strict "$app"
if grep -rqF "$HOME" "$app"; then echo "The app contains paths of this Mac:" >&2; grep -rlF "$HOME" "$app" >&2; exit 1; fi

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
dmg=dist/Foglio-$version.dmg
stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Foglio.app"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -volname Foglio -srcfolder "$stage" -format UDZO "$dmg"
hdiutil verify -quiet "$dmg"
echo "Ready: $dmg"
