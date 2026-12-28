#!/bin/bash
# Write the cask of a published release into the Homebrew tap: .github/release/timetrack.rb with the release's version and
# the checksum of its DMG. Does nothing if the tap already has this or a newer version, e.g. when an old run is repeated.
# Usage: update-tap.sh <X.Y.Z>; update-tap.sh --print <X.Y.Z> only prints the cask.
# Env: GH_REPO, GH_TOKEN (reads the release), TAP_TOKEN (writes to the tap; not needed for --print), TAP_REPO (for tests)
set -euo pipefail
cd "$(dirname "$0")"
print=
if [ "${1:-}" = --print ]; then
  print=yes
  shift
fi
version=${1:?usage: update-tap.sh [--print] <X.Y.Z>}
tap=${TAP_REPO:-habbo656/homebrew-timetrack-tap}
file=Casks/timetrack.rb

digest=$(gh api "repos/${GH_REPO:?}/releases/tags/v$version" --jq ".assets[] | select(.name == \"Timetrack-$version.dmg\") | .digest")
if ! [[ $digest =~ ^sha256:[0-9a-f]{64}$ ]]; then
  echo "::error::The release v$version has no Timetrack-$version.dmg with a checksum."
  exit 1
fi
cask=$(sed -E -e "s/^  version \".*\"$/  version \"$version\"/" -e "s/^  sha256 \".*\"$/  sha256 \"${digest#sha256:}\"/" timetrack.rb)
if [ -n "$print" ]; then
  echo "$cask"
  exit
fi

export GH_TOKEN=${TAP_TOKEN:?}
# Lists the folder instead of asking for the file, so that a missing file differs from a refused token.
if ! files=$(gh api "repos/$tap/git/trees/HEAD?recursive=1" --jq '.tree[] | [.path, .sha] | @tsv'); then
  echo "::error::Cannot read $tap. Does it exist with a first commit, and is TAP_TOKEN valid? See docs/agents/release.md."
  exit 1
fi
sha=$(awk -F '\t' -v file="$file" '$1 == file { print $2 }' <<< "$files")
if [ -n "$sha" ]; then
  current=$(gh api "repos/$tap/git/blobs/$sha" --jq .content | base64 --decode)
  if [ "$current" = "$cask" ]; then
    echo "$tap already has this cask."
    exit
  fi
  present=$(sed -nE 's/^  version "(.*)"$/\1/p' <<< "$current")
  if [ "$present" != "$version" ] && [ "$(printf '%s\n' "$present" "$version" | sort -V | tail -1)" = "$present" ]; then
    echo "::warning::$tap has the newer version $present; left as it is."
    exit
  fi
fi
gh api -X PUT "repos/$tap/contents/$file" -f message="timetrack $version" -f content="$(base64 <<< "$cask" | tr -d '\n')" \
  ${sha:+-f sha="$sha"} --silent
echo "Updated $tap to $version."
