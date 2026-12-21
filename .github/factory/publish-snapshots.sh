#!/bin/bash
# Commit .factory/snapshots/*.png to the factory-snapshots branch and show them in a PR comment.
# Uses the API, not git push: git on the runner can pick up other, stale credentials.
# Env: GH_TOKEN, GH_REPO, PR
set -euo pipefail
shopt -s nullglob
files=(.factory/snapshots/*.png)
if [ ${#files[@]} -eq 0 ]; then
  echo "No snapshots."
  exit 0
fi

branch=${SNAPSHOT_BRANCH:-factory-snapshots}
dir="pr-$PR/${GITHUB_RUN_ID:-local}-${GITHUB_JOB:-job}"
parent=$(gh api "repos/$GH_REPO/git/matching-refs/heads/$branch" \
  --jq ".[] | select(.ref == \"refs/heads/$branch\") | .object.sha")

entries='[]'
for file in "${files[@]}"; do
  blob=$(base64 < "$file" | tr -d '\n' | jq -Rs '{content: ., encoding: "base64"}' |
    gh api "repos/$GH_REPO/git/blobs" --input - --jq .sha)
  entries=$(jq --arg path "$dir/$(basename "$file")" --arg sha "$blob" \
    '. + [{path: $path, mode: "100644", type: "blob", sha: $sha}]' <<<"$entries")
done
tree=$(jq --arg base "$parent" '{tree: .} + (if $base == "" then {} else {base_tree: $base} end)' <<<"$entries" |
  gh api "repos/$GH_REPO/git/trees" --input - --jq .sha)
sha=$(jq -n --arg message "chore: add snapshots for #$PR" --arg tree "$tree" --arg parent "$parent" \
  '{message: $message, tree: $tree, parents: (if $parent == "" then [] else [$parent] end)}' |
  gh api "repos/$GH_REPO/git/commits" --input - --jq .sha)
if [ -n "$parent" ]; then
  gh api -X PATCH "repos/$GH_REPO/git/refs/heads/$branch" -f sha="$sha" --silent
else
  gh api "repos/$GH_REPO/git/refs" -f ref="refs/heads/$branch" -f sha="$sha" --silent
fi

{
  echo "## Snapshots"
  for file in "${files[@]}"; do
    name=$(basename "$file" .png)
    printf '\n**%s**\n\n![%s](https://github.com/%s/blob/%s/%s/%s.png?raw=true)\n' \
      "$name" "$name" "$GH_REPO" "$sha" "$dir" "$name"
  done
} > .factory/comment.md
gh pr comment "$PR" --body-file .factory/comment.md
