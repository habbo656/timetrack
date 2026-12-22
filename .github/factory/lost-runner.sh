#!/bin/bash
# Succeeds when a job of this run attempt never got a runner and restart-lost-run.sh will restart the run.
# Prints the name of that job.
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
  '.jobs[] | select(.conclusion == "cancelled" or .conclusion == "failure") | "\(.id) \(.name)"')
while read -r job name; do
  [ -n "$job" ] || continue
  # The first message is GitHub's, the second one is from watch-local-runner.sh.
  if gh api "repos/$GH_REPO/check-runs/$job/annotations" --jq '.[].message' |
    grep -E 'was not acquired by Runner|^The local runner did not start the job' >&2; then
    echo "$name"
    exit 0
  fi
done <<<"$jobs"
echo "Every job of run $run got a runner." >&2
exit 1
