#!/bin/bash
# Cancel this run when the maintainer's Mac does not start the job in time, because another job took it or
# it went offline. restart.yml recognizes the message below and starts the run again.
# Env: GH_TOKEN (actions: write), GH_REPO, RUN_ID, RUN_ATTEMPT, JOB_NAME
set -euo pipefail
deadline=$(($(date +%s) + ${START_TIMEOUT_SECONDS:-300}))
while [ "$(date +%s)" -lt "$deadline" ]; do
  status=$(gh api "repos/$GH_REPO/actions/runs/$RUN_ID/attempts/$RUN_ATTEMPT/jobs?per_page=100" --jq \
    ".jobs[] | select(.name == \"$JOB_NAME\") | .status" || true)
  if [ "$status" = in_progress ] || [ "$status" = completed ]; then
    echo "$JOB_NAME: $status"
    exit 0
  fi
  sleep "${START_POLL_SECONDS:-15}"
done
echo "::error::The local runner did not start the job in time."
gh run cancel "$RUN_ID"
exit 1
