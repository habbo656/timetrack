#!/bin/bash
# Fill .factory/ (gitignored): tools from main, pinned skills, and the ticket with trusted comments only.
# With a pull request, also the owner's acceptance test findings.
# Usage: prepare.sh <issue> [<pr>]   Env: GH_TOKEN, GH_REPO, OWNER
set -euo pipefail
issue=$1
pr=${2:-}
skills_commit=49dd158d1076134a641b33efb035946536778336 # mattpocock-skills 1.3.1

rm -rf .factory
mkdir -p .factory/snapshots
cp -R .github/factory .factory/tools

git init -q .factory/skills
git -C .factory/skills fetch -q --depth 1 https://github.com/mattpocock/skills "$skills_commit"
git -C .factory/skills checkout -q FETCH_HEAD

# Anyone can comment on a public repo: keep only the owner's and the factory's own comments.
{
  gh api "repos/$GH_REPO/issues/$issue" \
    --jq '"# #\(.number) \(.title)\n\nAuthor: \(.user.login)\nLabels: \([.labels[].name] | join(", "))\n\n\(.body // "")"'
  gh api --paginate "repos/$GH_REPO/issues/$issue/comments" --jq ".[]
    | select(.user.login == \"$OWNER\" or .user.login == \"github-actions[bot]\" or .user.login == \"claude[bot]\")
    | \"\n---\nComment by \(.user.login), \(.created_at)\n\n\(.body)\""
} > .factory/ticket.md

parent=$(gh api "repos/$GH_REPO/issues/$issue" --jq '.parent_issue_url // empty')
if [ -n "$parent" ]; then
  gh api "$parent" --jq '"# Spec #\(.number) \(.title)\n\n\(.body // "")"' > .factory/spec.md
fi

if [ -n "$pr" ]; then
  gh api --paginate "repos/$GH_REPO/pulls/$pr/reviews" \
    --jq ".[] | select(.user.login == \"$OWNER\" and .state == \"CHANGES_REQUESTED\") | .id" |
    while read -r review; do
      .factory/tools/print-feedback.sh "$pr" "$review"
    done > .factory/feedback.md
fi
