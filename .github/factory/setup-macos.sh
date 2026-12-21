#!/bin/bash
# Select the newest Xcode 27 on the runner (its default lags behind) and install the build tools.
# The maintainer's Mac is set up by .github/runner/install.sh; its runner user has no sudo, so only check it.
set -euo pipefail
if [ "${RUNNER_ENVIRONMENT:-}" = self-hosted ]; then
  version=$(xcodebuild -version)
  echo "$version"
  [[ $version == "Xcode 27"* ]] || { echo "::error::The local runner needs Xcode 27."; exit 1; }
  for tool in xcodegen timeout gh jq; do
    command -v "$tool" >/dev/null || { echo "::error::$tool is missing on the local runner."; exit 1; }
  done
  exit 0
fi
xcode=$(find /Applications -maxdepth 1 -name 'Xcode_27*.app' | sort -V | tail -1)
sudo xcode-select -s "${xcode:?no Xcode 27 on this runner}/Contents/Developer"
xcodebuild -version
for formula in xcodegen coreutils; do
  brew list "$formula" >/dev/null 2>&1 || HOMEBREW_NO_AUTO_UPDATE=1 brew install --quiet "$formula"
done
