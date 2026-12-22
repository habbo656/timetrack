#!/bin/bash
# Succeeds when a job of this run attempt never got a runner and restart-lost-run.sh will restart the run.
# Usage: lost-runner.sh <run id> <attempt>   Env: GH_TOKEN (actions and checks: read), GH_REPO
set -euo pipefail
run=$1
attempt=$2
max_attempts=4 # the first one and three restarts
if [ "$attempt" -ge "$max_attempts" ]; then
  echo "Attempt $attempt of $max_attempts: no more restarts." >&2
  exit 1
fi
jobs=$(gh api --paginate "repos/$GH_REPO/actions/runs/$run/attempts/$attempt/jobs?per_page=100" --jq \
  '.jobs[] | select(.conclusion == "cancelled" or .conclusion == "failure") | .id')
for job in $jobs; do
  # The first message is GitHub's, the second one is from watch-local-runner.sh.
  if gh api "repos/$GH_REPO/check-runs/$job/annotations" --jq '.[].message' |
    grep -E 'was not acquired by Runner|^The local runner did not start the job' >&2; then
    exit 0
  fi
done
echo "Every job of run $run got a runner." >&2
exit 1
