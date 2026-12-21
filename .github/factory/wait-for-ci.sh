#!/bin/bash
# Wait for the CI checks of HEAD. Writes .factory/ci.txt (first line: success or failure).
# Env: GH_TOKEN, GH_REPO
set -euo pipefail
sha=$(git rev-parse HEAD)
deadline=$(($(date +%s) + ${CI_TIMEOUT_SECONDS:-2700}))
while :; do
  checks=$(gh api "repos/$GH_REPO/commits/$sha/check-runs?per_page=100&filter=latest" --jq \
    '[.check_runs[] | select(.name == "Core tests" or .name == "App build") | {name, status, conclusion, job: .id}]')
  if [ "$(jq '[.[] | select(.status == "completed")] | length' <<<"$checks")" -eq 2 ]; then
    break
  fi
  if [ "$(date +%s)" -ge "$deadline" ]; then
    echo "::error::CI did not finish for $sha."
    exit 1
  fi
  sleep "${CI_POLL_SECONDS:-20}"
done

if jq -e 'all(.[]; .conclusion == "success")' <<<"$checks" >/dev/null; then
  echo success > .factory/ci.txt
else
  echo failure > .factory/ci.txt
fi
jq -r '.[] | "\(.name): \(.conclusion)"' <<<"$checks" >> .factory/ci.txt
jq -r '.[] | select(.conclusion != "success") | .job' <<<"$checks" | while read -r job; do
  { echo; gh api "repos/$GH_REPO/actions/jobs/$job/logs" | cut -c1-400 | tail -80; } >> .factory/ci.txt
done
cat .factory/ci.txt
