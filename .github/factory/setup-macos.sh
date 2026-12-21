#!/bin/bash
# Select the newest Xcode 27 on the runner (its default lags behind) and install the build tools.
set -euo pipefail
xcode=$(find /Applications -maxdepth 1 -name 'Xcode_27*.app' | sort -V | tail -1)
sudo xcode-select -s "${xcode:?no Xcode 27 on this runner}/Contents/Developer"
xcodebuild -version
for formula in xcodegen coreutils; do
  brew list "$formula" >/dev/null 2>&1 || HOMEBREW_NO_AUTO_UPDATE=1 brew install --quiet "$formula"
done
