#!/bin/bash
# Output the runs-on label for macOS jobs: the maintainer's Mac when it is online and idle, else GitHub's.
# A busy Mac gets a few minutes to finish: most jobs there are short, and hosted machines are scarce.
# GitHub has no such fallback itself, and a self-hosted runner cannot share a hosted label (docs/adr/0007).
# Never fails: without a token (fork pull requests) or on an API error, the hosted runner is used.
# Env: RUNNER_STATUS_TOKEN (may be empty), GH_REPO
set -euo pipefail
runner=xcode-27
deadline=$(($(date +%s) + ${BUSY_TIMEOUT_SECONDS:-180}))
while [ -n "${RUNNER_STATUS_TOKEN:-}" ]; do
  if ! state=$(GH_TOKEN=$RUNNER_STATUS_TOKEN gh api "repos/$GH_REPO/actions/runners?per_page=100" --jq \
    '[.runners[] | select(.status == "online" and any(.labels[]; .name == "timetrack-mac")) | .busy]
      | if any(not) then "idle" elif length > 0 then "busy" else "offline" end'); then
    echo "::warning::Could not read the runner status. Has RUNNER_STATUS_TOKEN expired?"
    break
  fi
  echo "The Mac is $state." >&2
  if [ "$state" = idle ]; then runner=timetrack-mac; fi
  if [ "$state" != busy ] || [ "$(date +%s)" -ge "$deadline" ]; then break; fi
  sleep "${BUSY_POLL_SECONDS:-10}"
done
echo "Using $runner." >&2
echo "runner=$runner" >> "${GITHUB_OUTPUT:-/dev/stdout}"
