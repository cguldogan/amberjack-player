#!/bin/sh
# Builds a Release app and packs it into dist/Amberjack-<version>.dmg.
# Usage: Scripts/make-dmg.sh   (run from the repository root)
set -eu

xcodegen generate
xcodebuild -project Amberjack.xcodeproj -scheme Amberjack -configuration Release \
    -derivedDataPath build ONLY_ACTIVE_ARCH=NO build | grep -E "error|warning: unable|BUILD" || true

app="build/Build/Products/Release/Amberjack.app"
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Amberjack.app"
ln -s /Applications "$stage/Applications"

mkdir -p dist
dmg="dist/Amberjack-$version.dmg"
rm -f "$dmg"
hdiutil create -volname "Amberjack" -srcfolder "$stage" -fs HFS+ -format UDZO -quiet "$dmg"
echo "Wrote $dmg"
shasum -a 256 "$dmg"
