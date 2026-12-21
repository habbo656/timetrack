#!/bin/bash
# Set up this Mac as the self-hosted runner "timetrack-mac" under its own user without admin rights.
# Run it in Terminal as an admin user (not with sudo; it asks for the password). Safe to run again.
# See "Local runner" in docs/agents/factory.md.
set -euo pipefail
export PATH=/opt/homebrew/bin:$PATH
repo=habbo656/timetrack
user=ghrunner
home=/Users/$user
hook_dir=/usr/local/libexec/timetrack-runner
here=$(cd "$(dirname "$0")" && pwd)
cd / # the runner user cannot enter the current folder

if [ "$(id -u)" -eq 0 ]; then
  echo "Run this as your own user, without sudo." >&2
  exit 1
fi
# No "| grep -q" here: it ends the pipe early, which pipefail reports as a failure.
xcode_version=$(xcodebuild -version)
[[ $xcode_version == "Xcode 27"* ]] || { echo "Xcode 27 is not selected." >&2; exit 1; }
gh auth status >/dev/null
for formula in xcodegen coreutils; do
  brew list "$formula" >/dev/null 2>&1 || brew install "$formula"
done
sudo -v

if ! id "$user" >/dev/null 2>&1; then
  dscl . -read "/Groups/$user" >/dev/null 2>&1 || sudo dseditgroup -o create "$user"
  gid=$(dscl . -read "/Groups/$user" PrimaryGroupID | awk '{print $2}')
  echo "Choose a password for the new user $user."
  sudo sysadminctl -addUser "$user" -fullName "GitHub Runner" -GID "$gid" -home "$home" -password -
  id "$user" >/dev/null
fi
[ -d "$home" ] || sudo createhomedir -c -u "$user" >/dev/null
sudo chmod 700 "$home"

if [[ " $(id -Gn "$user") " == *" admin "* ]]; then
  echo "$user must not be in the group admin." >&2
  exit 1
fi
# macOS counts every local user as "staff", which may read home folders by default: lock this one user out.
acl=$(ls -lde "$HOME")
if [[ $acl != *"user:$user deny"* ]]; then
  chmod +a "user:$user deny list,search,add_file,add_subdirectory,delete_child" "$HOME"
fi
if sudo -u "$user" ls "$HOME" >/dev/null 2>&1 || sudo -u "$user" ls -d "$HOME/Library" >/dev/null 2>&1; then
  echo "$user can still read $HOME." >&2
  exit 1
fi

sudo install -d -o root -g wheel -m 755 "$hook_dir"
sudo install -o root -g wheel -m 755 "$here/job-started.sh" "$hook_dir/job-started.sh"

if ! sudo test -f "$home/actions-runner/.runner"; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  gh api repos/actions/runner/releases/latest \
    --jq '.assets[] | select(.name | test("^actions-runner-osx-arm64-[0-9.]+\\.tar\\.gz$")) | "\(.browser_download_url) \(.digest)"' > "$tmp/asset"
  read -r url digest < "$tmp/asset"
  curl -fsSL -o "$tmp/runner.tar.gz" "$url"
  echo "${digest#sha256:}  $tmp/runner.tar.gz" | shasum -a 256 -c -
  sudo -u "$user" mkdir -p "$home/actions-runner"
  sudo -u "$user" tar -xz -C "$home/actions-runner" < "$tmp/runner.tar.gz"
  token=$(gh api -X POST "repos/$repo/actions/runners/registration-token" --jq .token)
  sudo -u "$user" -H bash -c 'cd ~/actions-runner && ./config.sh --unattended --replace \
    --url "$1" --token "$2" --name "$3" --labels timetrack-mac --no-default-labels' \
    _ "https://github.com/$repo" "$token" "$(hostname -s)"
fi

sudo -u "$user" -H bash -c '
  set -euo pipefail
  cd ~/actions-runner
  echo "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" > .path
  printf "%s\n" "LANG=en_US.UTF-8" "ACTIONS_RUNNER_HOOK_JOB_STARTED=$1/job-started.sh" > .env
  # Do not keep the short-lived tokens of a job in the keychain.
  git config --global credential.helper ""
  [ -f .service ] || ./svc.sh install
' _ "$hook_dir"

echo
echo "Done. Now log in once as \"GitHub Runner\" (fast user switching) and switch back."
echo "The runner starts with that login. If it was logged in already, log it out and in again."
