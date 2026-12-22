#!/bin/bash
# Wait for the CI check of HEAD. Writes .factory/ci.txt (first line: success or failure).
# A cancelled check is no result: the job got no runner and restart.yml starts it again. The default
# timeout covers three restarts after 15 minutes each.
# Env: GH_TOKEN, GH_REPO
set -euo pipefail
sha=$(git rev-parse HEAD)
deadline=$(($(date +%s) + ${CI_TIMEOUT_SECONDS:-4200}))
while :; do
  checks=$(gh api "repos/$GH_REPO/commits/$sha/check-runs?per_page=100&filter=latest" --jq \
    '[.check_runs[] | select(.name == "Tests and build") | {name, status, conclusion, job: .id}]')
  if [ "$(jq '[.[] | select(.status == "completed" and .conclusion != "cancelled")] | length' <<<"$checks")" -eq 1 ]; then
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
  log=$(gh api "repos/$GH_REPO/actions/jobs/$job/logs" | cut -c1-400)
  # Failed tests are followed by the app build, so the end of the log alone could miss them.
  {
    printf '\nErrors:\n'
    grep -E 'error:|✘|##\[error\]' <<<"$log" | tail -60 || true
    printf '\nEnd of the log:\n'
    tail -80 <<<"$log"
  } >> .factory/ci.txt
done
cat .factory/ci.txt
