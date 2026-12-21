#!/bin/bash
# Output the lowest unblocked ready-for-agent ticket written by the owner, or nothing.
# After an acceptance test, output the reviewed pull request and its ticket instead.
# Env: GH_TOKEN, GH_REPO, OWNER, FEEDBACK_PR, FEEDBACK_BRANCH (the last two may be empty)
set -euo pipefail
out=${GITHUB_OUTPUT:-/dev/stdout}

if [ -n "${FEEDBACK_PR:-}" ]; then
  issue=${FEEDBACK_BRANCH#factory/issue-}
  if ! [[ $issue =~ ^[0-9]+$ ]]; then
    echo "::error::Not a factory branch."
    exit 1
  fi
  { echo "issue=$issue"; echo "branch=factory/issue-$issue"; echo "pr=$FEEDBACK_PR"; } >> "$out"
  exit 0
fi

open_pr=$(gh pr list --state open --limit 100 --json number,headRefName \
  --jq '[.[] | select(.headRefName | startswith("factory/")) | .number][0] // empty')
if [ -n "$open_pr" ]; then
  echo "Queue paused: factory pull request #$open_pr is still open." >&2
  exit 0
fi

# Specs (issues with sub-issues) are not tickets. An issue's author can edit it after it was
# labelled, so tickets written by anyone else are never picked.
issue=$(gh api --paginate "repos/$GH_REPO/issues?state=open&labels=ready-for-agent&per_page=100" --jq ".[]
  | select(.pull_request == null and .user.login == \"$OWNER\")
  | select((.sub_issues_summary.total // 0) == 0 and (.issue_dependencies_summary.blocked_by // 0) == 0)
  | .number" | sort -n | head -1)
if [ -z "$issue" ]; then
  echo "No unblocked ready-for-agent ticket." >&2
  exit 0
fi
{ echo "issue=$issue"; echo "branch=factory/issue-$issue"; } >> "$out"
