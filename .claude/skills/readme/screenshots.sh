#!/bin/bash
# Build the app and render the README's screenshots into docs/images/, always in English and light appearance.
# Demo data only: --snapshot uses an isolated store, never the user's.
set -euo pipefail
cd "$(dirname "$0")/../../.."
export PATH="$PATH:/opt/homebrew/bin"
out=$PWD/docs/images
app=build/Build/Products/Debug/Timetrack.app/Contents/MacOS/Timetrack
tmp=$(mktemp -d)
log=$tmp/build.log

echo "Building (log: $log)"
xcodegen generate > "$log"
xcodebuild -project Timetrack.xcodeproj -scheme Timetrack -configuration Debug -derivedDataPath build build >> "$log" 2>&1 \
  || { tail -30 "$log"; exit 1; }

mkdir -p "$out"
# Friday noon: the Timeline scrolls to two hours before the clock, so the week's blocks fill it.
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
