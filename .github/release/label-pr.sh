#!/bin/bash
# Give a pull request the `notes: …` label that decides its group in the release notes (.github/release.yml),
# derived from its Conventional Commits title. Other types (ci, chore, …) get none and end up in "Other Changes".
# Usage: label-pr.sh <PR number> <title>; label-pr.sh --print <title> only prints the label.
set -euo pipefail

label_for() { # <title>
  local pattern='^([a-z]+)(\(([^)]*)\))?(!)?: '
  [[ $1 =~ $pattern ]] || return 0
  local type=${BASH_REMATCH[1]} scope=${BASH_REMATCH[3]} breaking=${BASH_REMATCH[4]}
  if [ -n "$breaking" ]; then echo "notes: breaking"; return; fi
  if [ "$scope" = security ]; then echo "notes: security"; return; fi
  case $type in
    feat) echo "notes: features" ;;
    fix) echo "notes: fixes" ;;
    perf) echo "notes: performance" ;;
    docs) echo "notes: docs" ;;
  esac
}

if [ "${1:-}" = --print ]; then
  label_for "$2"
  exit
fi

number=${1:?usage: label-pr.sh <PR number> <title>}
wanted=$(label_for "${2:?usage: label-pr.sh <PR number> <title>}")
labels=repos/${GH_REPO:?}/issues/$number/labels
current=$(gh api "$labels" --jq '.[].name | select(startswith("notes: "))')

# A changed title may move the PR to another group.
while IFS= read -r label; do
  if [ -z "$label" ] || [ "$label" = "$wanted" ]; then continue; fi
  gh api -X DELETE "$labels/$(jq -rn --arg label "$label" '$label | @uri')" --silent
done <<< "$current"
if [ -n "$wanted" ]; then gh api "$labels" -f "labels[]=$wanted" --silent; fi
echo "#$number: ${wanted:-no label (Other Changes)}"
