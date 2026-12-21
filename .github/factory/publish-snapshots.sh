#!/bin/bash
# Push .factory/snapshots/*.png to the factory-snapshots branch and show them in a PR comment.
# Env: GH_TOKEN, GH_REPO, PR
set -euo pipefail
shopt -s nullglob
files=(.factory/snapshots/*.png)
if [ ${#files[@]} -eq 0 ]; then
  echo "No snapshots."
  exit 0
fi

repo=.factory/snapshot-repo
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=credential.helper
# shellcheck disable=SC2016 # expanded by git's shell, so the token never reaches a file
export GIT_CONFIG_VALUE_0='!f() { echo username=x-access-token; echo "password=$GH_TOKEN"; }; f'
git init -q "$repo"
git -C "$repo" remote add origin "https://github.com/$GH_REPO"
if git -C "$repo" fetch -q --depth 1 origin factory-snapshots; then
  git -C "$repo" switch -q -c factory-snapshots FETCH_HEAD
else
  git -C "$repo" switch -q --orphan factory-snapshots
fi
dir="pr-$PR/${GITHUB_RUN_ID:-local}-${GITHUB_JOB:-job}"
mkdir -p "$repo/$dir"
cp "${files[@]}" "$repo/$dir/"
git -C "$repo" add .
git -C "$repo" -c user.name='github-actions[bot]' -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
  commit -q -m "chore: add snapshots for #$PR"
git -C "$repo" push -q origin factory-snapshots
sha=$(git -C "$repo" rev-parse HEAD)

{
  echo "## Snapshots"
  for file in "${files[@]}"; do
    name=$(basename "$file" .png)
    printf '\n**%s**\n\n![%s](https://github.com/%s/blob/%s/%s/%s.png?raw=true)\n' \
      "$name" "$name" "$GH_REPO" "$sha" "$dir" "$name"
  done
} > .factory/comment.md
gh pr comment "$PR" --body-file .factory/comment.md
