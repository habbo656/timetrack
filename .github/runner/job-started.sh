#!/bin/bash
# Runs on the maintainer's Mac before every job (ACTIONS_RUNNER_HOOK_JOB_STARTED); a failure stops the job.
# install.sh copies it to a root-owned place, so jobs cannot change it. Re-run install.sh after editing.
set -euo pipefail
if [ "$GITHUB_REPOSITORY" != habbo656/timetrack ]; then
  echo "::error::This runner only serves habbo656/timetrack."
  exit 1
fi
# A deleted fork has a null repo and is rejected too.
if ! /usr/bin/jq -e --arg repo "$GITHUB_REPOSITORY" \
  '.pull_request == null or .pull_request.head.repo.full_name == $repo' "$GITHUB_EVENT_PATH" >/dev/null; then
  echo "::error::Pull requests from forks do not run on this Mac."
  exit 1
fi
# Keep the Mac awake until the job's Runner.Worker process ends. The runner does not stop this process itself.
pid=$PPID
while [ "$pid" -gt 1 ]; do
  if [[ $(/bin/ps -o comm= -p "$pid") == *Runner.Worker ]]; then
    /usr/bin/caffeinate -i -w "$pid" </dev/null >/dev/null 2>&1 &
    break
  fi
  pid=$(/bin/ps -o ppid= -p "$pid" | tr -d ' ')
done
