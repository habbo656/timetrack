#!/bin/bash
# Print one review as Markdown: its text and its inline comments.
# Usage: print-feedback.sh <pr> <review-id>   Env: GH_TOKEN, GH_REPO
set -euo pipefail
gh api "repos/$GH_REPO/pulls/$1/reviews/$2" \
  --jq '"# Acceptance test by \(.user.login), \(.submitted_at)\n\n\(.body // "")\n"'
gh api --paginate "repos/$GH_REPO/pulls/$1/reviews/$2/comments" --jq '.[] | "- \(.path): \(.body)"'
