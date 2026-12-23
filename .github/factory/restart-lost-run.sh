#!/bin/bash
# Restart a finished run in which a job never got a runner. Other failures are left alone.
# Env: GH_TOKEN (actions: write, checks: read), GH_REPO, RUN_ID, RUN_ATTEMPT, WORKFLOW, BRANCH, EVENT
set -euo pipefail
if ! job=$("$(dirname "$0")/lost-runner.sh" "$RUN_ID" "$RUN_ATTEMPT"); then
  exit 0
fi
if [ "$WORKFLOW" = Release ]; then
  # All jobs, so that the runner is chosen again.
  gh run rerun "$RUN_ID"
  exit 0
fi
if [ "$WORKFLOW" != CI ]; then
  case $job in
    # Nothing is finished yet: pick the ticket and the runner again.
    Implement | "Rework after acceptance test") gh run rerun "$RUN_ID" ;;
    # Keep the finished stages. The runner label was chosen by one of them and stays the same.
    *) gh run rerun "$RUN_ID" --failed ;;
  esac
  exit 0
fi
# Restarting an outdated run would cancel the newer one (concurrency group in ci.yml).
newest=$(gh run list --workflow ci.yml --branch "$BRANCH" --event "$EVENT" --limit 1 --json databaseId --jq '.[0].databaseId')
if [ "$newest" != "$RUN_ID" ]; then
  echo "Run $newest is newer."
  exit 0
fi
# All jobs, so that the runner is chosen again.
gh run rerun "$RUN_ID"
