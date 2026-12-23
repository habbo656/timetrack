#!/bin/bash
# Build the Release app, sign it ad hoc and pack it into build/release/Timetrack-<version>.dmg.
# The build number is the number of commits, so it needs the full Git history.
# Usage: build-dmg.sh <X.Y.Z>
set -euo pipefail
cd "$(dirname "$0")/../.."
version=${1:?usage: build-dmg.sh <X.Y.Z>}
if [ "$(git rev-parse --is-shallow-repository)" = true ]; then
  echo "::error::The build number needs the full Git history (fetch-depth: 0)."
  exit 1
fi
build=$(git rev-list --count HEAD)
out=build/release
app=$out/DerivedData/Build/Products/Release/Timetrack.app
dmg=$out/Timetrack-$version.dmg

rm -rf "$out"
mkdir -p "$out/dmg"
xcodegen generate
xcodebuild -project Timetrack.xcodeproj -scheme Timetrack -configuration Release \
  -derivedDataPath "$out/DerivedData" MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" build

codesign --verify --deep --strict "$app"
built=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
built+=" ($(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist"))"
if [ "$built" != "$version ($build)" ]; then
  echo "::error::The app says $built instead of $version ($build)."
  exit 1
fi

ditto "$app" "$out/dmg/Timetrack.app"
ln -s /Applications "$out/dmg/Applications"
hdiutil create -volname Timetrack -srcfolder "$out/dmg" -format UDZO -ov "$dmg"
hdiutil verify "$dmg"
echo "Built $dmg: Timetrack $built"
