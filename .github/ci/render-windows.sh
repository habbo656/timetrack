#!/bin/bash
# Render the main windows in English and German into PNGs and fail if one is missing or blank. Build the app first.
# Demo data only: --snapshot uses an isolated store, never the user's.
# Usage: render-windows.sh [<output folder>, default: build/windows]
set -euo pipefail
cd "$(dirname "$0")/../.."
app=$PWD/build/Build/Products/Debug/Timetrack.app
[ -d "$app" ] || { echo "::error::$app is missing. Build the app (Debug) first."; exit 1; }
out=${1:-build/windows}
mkdir -p "$out"
out=$(cd "$out" && pwd)
rm -f "$out"/*.png
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT
launch=directly
parallel=4
names=()

render() { # <name> <language> <snapshot target> [options…]
  local name=$1-$2 language=$2 target=$3
  local png=$out/$name.png log=$logs/$name.log
  shift 3
  [ ! -s "$png" ] || return 0
  # The sandboxed app cannot write the PNG itself. It ignores `--render`, which names this one instance.
  set -- --now 2026-12-17T15:20:00 --snapshot "$target" - --render "$name" "$@" -AppleLanguages "($language)" \
    -AppleLocale "$([ "$language" = de ] && echo de_DE || echo en_US)"
  if [ "$launch" = directly ]; then
    timeout -k 5 20 "$app/Contents/MacOS/Timetrack" "$@" > "$png" 2>> "$log" || echo "Exit code $?" >> "$log"
  else
    timeout -k 5 40 open -n -W --stdout "$png" --stderr "$log" "$app" --args "$@" || echo "Exit code $?" >> "$log"
    # The timeout ends only `open`.
    pkill -f -- "--render $name " || true
  fi
}

window() { # <name> <snapshot target> [options…]
  local name=$1 language
  shift
  for language in en de; do
    names+=("$name-$language")
    render "$name" "$language" "$@" &
    if [ $((${#names[@]} % parallel)) = 0 ]; then wait; fi
  done
}

all_windows() {
  names=()
  window report-day report --report-period day
  window report-week report --report-period week
  window report-calendar report --report-period day --calendar update
  window report-month report --report-period month
  window report-editor report-editor --report-editor edit
  window take-over report-editor --report-editor take-over
  window settings-calendar settings --settings-tab calendar --calendar connected
  window projects projects
  local tab
  for tab in general tracking report export hours; do
    window "settings-$tab" settings --settings-tab "$tab"
  done
  window settings-ollama settings --settings-tab report --ollama reachable
  window settings-ollama-cloud settings --settings-tab report --ollama cloud
  window settings-ollama-unreachable settings --settings-tab report --ollama unreachable
  window introduction introduction --introduction welcome
  window introduction-meetings introduction --introduction meetings
  window away-time away-time
  window menu-header menu-header
  window widgets widgets
  wait
  # Alone: it closes when another window takes the keyboard focus.
  local parallel=1
  window input-line input-line --input-text "Fix @ac"
  window meeting meeting
}

is_blank() { # <name>
  sips -s format bmp "$out/$1.png" --out "$logs/$1.bmp" > /dev/null || return 0
  ! python3 - "$logs/$1.bmp" <<'PYTHON'
# Succeeds if the picture's middle, without title bar and window corners, has more than a few colours.
import struct, sys
data = open(sys.argv[1], "rb").read()
offset, = struct.unpack_from("<I", data, 10)
width, height, _, bits = struct.unpack_from("<iiHH", data, 18)
size, stride, rows = bits // 8, (width * bits + 31) // 32 * 4, abs(height)
colours = set()
for row in range(rows // 4, rows * 3 // 4):
    start = offset + row * stride
    colours.update(data[start + x * size:start + (x + 1) * size] for x in range(width // 10, width * 9 // 10, 2))
    if len(colours) >= 16:
        sys.exit(0)
sys.exit(1)
PYTHON
}

find_failed() { # sets missing and blank
  missing=() blank=()
  local name
  for name in "${names[@]}"; do
    if [ ! -s "$out/$name.png" ]; then missing+=("$name"); elif is_blank "$name"; then blank+=("$name"); fi
  done
}

# Started directly, the app hangs when its user does not own the screen; LaunchServices may still start it.
render report-day en report --report-period day
if [ ! -s "$out/report-day-en.png" ]; then
  echo "The app rendered nothing when started directly; starting it through LaunchServices."
  cat "$logs/report-day-en.log"
  launch=through-launch-services
fi

all_windows
find_failed
# Once more, one at a time, since windows can disturb each other; not if nothing works at all.
if [ $((${#missing[@]} + ${#blank[@]})) -gt 0 ] && [ "${#missing[@]}" -lt "${#names[@]}" ]; then
  echo "Rendering again:" ${missing[@]+"${missing[@]}"} ${blank[@]+"${blank[@]}"}
  for name in ${blank[@]+"${blank[@]}"}; do rm "$out/$name.png"; done
  parallel=1
  all_windows
  find_failed
fi

for name in ${missing[@]+"${missing[@]}"}; do
  echo "::error::$name did not render."
  cat "$logs/$name.log"
done
for name in ${blank[@]+"${blank[@]}"}; do echo "::error::$name is blank."; done
[ $((${#missing[@]} + ${#blank[@]})) = 0 ] || exit 1
echo "Rendered ${#names[@]} pictures into $out."
