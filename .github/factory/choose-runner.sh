#!/bin/bash
# Output the runs-on label for macOS jobs: the maintainer's Mac when it is online and idle, else GitHub's.
# GitHub has no such fallback itself, and a self-hosted runner cannot share a hosted label (docs/adr/0007).
# Never fails: without a token (fork pull requests) or on an API error, the hosted runner is used.
# Env: RUNNER_STATUS_TOKEN (may be empty), GH_REPO
set -euo pipefail
runner=xcode-27
if [ -z "${RUNNER_STATUS_TOKEN:-}" ]; then
  echo "No RUNNER_STATUS_TOKEN." >&2
elif idle=$(GH_TOKEN=$RUNNER_STATUS_TOKEN gh api "repos/$GH_REPO/actions/runners?per_page=100" --jq \
  '[.runners[] | select(.status == "online" and (.busy | not) and any(.labels[]; .name == "timetrack-mac"))] | length'); then
  if [ "$idle" -gt 0 ]; then runner=timetrack-mac; fi
else
  echo "::warning::Could not read the runner status. Has RUNNER_STATUS_TOKEN expired?"
fi
echo "Using $runner." >&2
echo "runner=$runner" >> "${GITHUB_OUTPUT:-/dev/stdout}"
