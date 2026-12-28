#!/bin/bash
# Build the app and render the README's screenshots into docs/images/, always in English and light appearance.
# Demo data only: --snapshot uses an isolated store, never the user's.
set -euo pipefail
cd "$(dirname "$0")/../../.."
export PATH="$PATH:/opt/homebrew/bin"
out=$PWD/docs/images
tmp=$(mktemp -d)
app=$tmp/Timetrack.app/Contents/MacOS/Timetrack
log=$tmp/build.log

echo "Building (log: $log)"
xcodegen generate > "$log"
xcodebuild -project Timetrack.xcodeproj -scheme Timetrack -configuration Debug -derivedDataPath build build >> "$log" 2>&1 \
  || { tail -30 "$log"; exit 1; }

# A copy with an id of its own: windows open in their default size, not the size the user last gave them, and the user's
# preferences stay as they are. Without the widgets, which macOS would register. Signing it again without entitlements takes
# it out of the sandbox, so it can write the pictures itself.
id=de.habbo656.timetrack.screenshots
ditto build/Build/Products/Debug/Timetrack.app "$tmp/Timetrack.app"
rm -rf "$tmp/Timetrack.app/Contents/PlugIns"
plutil -replace CFBundleIdentifier -string "$id" "$tmp/Timetrack.app/Contents/Info.plist"
codesign --force --sign - "$tmp/Timetrack.app" 2>> "$log"
forget() { defaults delete "$id" 2> /dev/null || true; rm -f ~/Library/Preferences/"$id".plist; }
forget
unregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
trap 'forget; "$unregister" -u "$tmp/Timetrack.app" || true; rm -rf "$tmp/Timetrack.app"' EXIT

mkdir -p "$out"
# Friday noon: the week has blocks on every working day, and the Timeline centres on the regular working hours, the Time
# Entries and the current time, so they fill it.
render() { # <window> <file> [options…]
  local window=$1 file=$2
  shift 2
  rm -f "$file"
  "$app" --now 2026-12-18T12:40:00 --snapshot "$window" "$file" "$@" \
    -NSRequiresAquaSystemAppearance YES -AppleLanguages "(en)" -AppleLocale en_US 2>> "$log" &
  local pid=$!
  for _ in {1..30}; do
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
  done
  kill "$pid" 2>/dev/null || true
  wait "$pid" || true
  [ -s "$file" ] || { echo "No screenshot of $window, see $log"; exit 1; }
}

# The Input Line takes the keyboard focus while it renders, so a key the user presses ends up in the picture.
# Only two identical renders in a row count.
snapshot() { # <window> <file> [options…]
  local window=$1 file=$2
  shift 2
  render "$window" "$tmp/previous.png" "$@"
  for _ in {1..5}; do
    render "$window" "$tmp/current.png" "$@"
    if cmp -s "$tmp/previous.png" "$tmp/current.png"; then
      mv "$tmp/current.png" "$out/$file"
      echo "$out/$file"
      return
    fi
    mv "$tmp/current.png" "$tmp/previous.png"
  done
  echo "$window looks different on every render; keep your hands off the keyboard and try again."
  exit 1
}

snapshot report report-week.png --report-period week
snapshot input-line input-line.png --input-text "Prepare sprint review @"
