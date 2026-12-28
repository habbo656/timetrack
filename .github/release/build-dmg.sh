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
  -derivedDataPath "$out/DerivedData" MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO build # without the entitlement that lets debuggers attach

codesign --verify --deep --strict "$app"
for signed in "$app" "$app/Contents/PlugIns/TimetrackWidgets.appex"; do
  entitlements=$(codesign -d --entitlements - --xml "$signed" 2> /dev/null)
  if [[ $entitlements != *com.apple.security.app-sandbox* || $entitlements == *get-task-allow* ]]; then
    echo "::error::$signed is not sandboxed or can be debugged."
    exit 1
  fi
done
built=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
built+=" ($(plutil -extract CFBundleVersion raw "$app/Contents/Info.plist"))"
if [ "$built" != "$version ($build)" ]; then
  echo "::error::The app says $built instead of $version ($build)."
  exit 1
fi

ditto "$app" "$out/dmg/Timetrack.app"
ln -s /Applications "$out/dmg/Applications"

# The licenses of the Swift packages built into the app require their text to accompany every copy.
notices="$out/dmg/Third-Party Licenses.txt"
echo "Timetrack contains the following third-party software." > "$notices"
for package in "$out"/DerivedData/SourcePackages/checkouts/*/; do
  name=$(basename "$package")
  license=$(find "$package" -maxdepth 1 -type f \( -iname 'license*' -o -iname 'licence*' -o -iname 'copying*' \) | head -1)
  if [ -z "$license" ]; then
    echo "::error::No license file found in the package $name."
    exit 1
  fi
  printf '\n--- %s ---\n\n' "$name" >> "$notices"
  cat "$license" >> "$notices"
done

hdiutil create -volname Timetrack -srcfolder "$out/dmg" -format UDZO -ov "$dmg"
hdiutil verify "$dmg"
echo "Built $dmg: Timetrack $built"
