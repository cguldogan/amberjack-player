#!/bin/sh
# Builds a Release app and packs it into dist/Amberjack-<version>.dmg, with
# its checksum in dist/Amberjack-<version>.dmg.sha256.
# Usage: Scripts/make-dmg.sh   (run from the repository root)
set -eu

stage=$(mktemp -d)
log=$(mktemp)
trap 'rm -rf "$stage" "$log"' EXIT

xcodegen generate

# The app is not code signed; see project.yml.
if ! xcodebuild -project Amberjack.xcodeproj -scheme Amberjack -configuration Release \
    -derivedDataPath build ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO build >"$log" 2>&1
then
    grep -E "error|warning: unable|BUILD" "$log" >&2 || tail -n 40 "$log" >&2
    echo "make-dmg: xcodebuild failed" >&2
    exit 1
fi
grep -E "error|warning: unable|BUILD" "$log" || true

app="build/Build/Products/Release/Amberjack.app"
version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")

ditto "$app" "$stage/Amberjack.app"
ln -s /Applications "$stage/Applications"

mkdir -p dist
name="Amberjack-$version.dmg"
dmg="dist/$name"
rm -f "$dmg" "$dmg.sha256"
hdiutil create -volname "Amberjack" -srcfolder "$stage" -fs HFS+ -format UDZO -quiet "$dmg"
echo "Wrote $dmg"
# Run from dist/ so the file names the image without a directory, and
# "shasum -a 256 -c" works wherever both files are downloaded to.
(cd dist && shasum -a 256 "$name" | tee "$name.sha256")
