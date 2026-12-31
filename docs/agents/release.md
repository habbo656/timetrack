# Releases

The maintainer publishes a GitHub release; `.github/workflows/release.yml` runs the tests of the core and the app and checks the German translations, builds the app, attaches `Timetrack-X.Y.Z.dmg` and updates the Homebrew tap. A failed test or a missing translation stops it before the DMG is attached. Reasons for signing it only ad hoc: `docs/adr/0002-personal-distribution-without-app-store.md`.

## Publish

1. Choose the next [semantic version](https://semver.org) from the commits since the last release: a `feat` raises the minor version, only `fix` and the like the patch version. Before `1.0.0`, a breaking change raises the minor version too.
2. Work through `docs/manual-test-plan.md`: what depends on macOS, a real mouse or another account, and no automated test covers. It builds the DMG of the commit to release and tests it in a separate macOS account.
3. `gh release create vX.Y.Z --target main --generate-notes`, or *Releases › Draft a new release* on GitHub. The tag must be exactly `vX.Y.Z`; anything else fails the run. A draft starts nothing until it is published.
4. The DMG appears on the release when the run is done. After a failure, re-run the jobs; an existing DMG is replaced.

## Release notes

GitHub generates them from the pull requests merged since the last release and groups them by label (`.github/release.yml`). The workflow `release-label.yml` sets the label from the PR title, again whenever the title changes:

| Title | Group |
|---|---|
| `type!: …`, `type(scope)!: …` | Breaking Changes |
| `type(security): …`, e.g. `fix(security): …` | Security |
| `feat` | Features |
| `fix` | Bug Fixes |
| `perf` | Performance |
| `docs` | Documentation |
| anything else (`ci`, `chore`, `build`, `refactor`, `test`) | Other Changes |

The first matching row wins. To move a pull request to another group before a release, change its title, even after the merge.

Pull requests from forks are not labelled, since GitHub gives their runs no write access. Label them by hand: `GH_REPO=habbo656/timetrack .github/release/label-pr.sh <number> "<title>"`.

## Version numbers

- **Version** (`CFBundleShortVersionString`): from the tag. It is stored nowhere in the repository.
- **Build number** (`CFBundleVersion`): the number of commits up to the tag.
- Local builds are `0.0.0 (0)`. Settings › General shows both numbers.

## Third-party licenses

`build-dmg.sh` collects the license of every Swift package into `Third-Party Licenses.txt` on the DMG, and fails if a package has none. Before adding a dependency, check that its license fits `docs/adr/0009-source-available-license.md`.

## Install

The app needs Apple Silicon and macOS 27. It is not notarized, so macOS blocks each downloaded version at its first start: allow it under *System Settings › Privacy & Security › Open Anyway*.

## Homebrew tap

`brew install --cask habbo656/tap/timetrack` installs from the public repository `habbo656/homebrew-tap`. Homebrew's own casks must be notarized, which `docs/adr/0002-personal-distribution-without-app-store.md` rules out.

- **The cask** is `.github/release/timetrack.rb`. Change it here, never in the tap: each release overwrites `Casks/timetrack.rb` there with it.
- **At a release**, the job *Update Homebrew tap* runs `.github/release/update-tap.sh`, which fills in the version and the checksum of the DMG. It never replaces a newer version. Without the secret `TAP_TOKEN` it only warns.
- **By hand**, e.g. after a failure: re-run the job, or `GH_REPO=habbo656/timetrack TAP_TOKEN=$(gh auth token) .github/release/update-tap.sh X.Y.Z`. `--print X.Y.Z` only shows the cask.
- **Data locations** in `zap` must match the table under *Uninstalling* in `README.md`.
- **Never remove the quarantine attribute** in the cask: that would bypass Gatekeeper without the user knowing.
- **Check a change** in a local tap: `brew style` and `brew audit --cask` pass; `brew audit --online` also objects to a release marked as pre-release, and `--new` to the missing notarization. Do not try `--zap` with the real cask on a Mac with real data.

Set up once (maintainer):

1. `gh repo create habbo656/homebrew-tap --public --add-readme`
2. Create a [fine-grained token](https://github.com/settings/personal-access-tokens/new) for that repository only, with *Contents: Read and write*, and store it: `gh secret set TAP_TOKEN`. When it has expired, the job fails; the DMG is attached all the same.
3. Fill the tap by hand (see above), unless a release follows anyway. v0.3.0 is not sandboxed yet.

## Try it without a release

`.github/release/build-dmg.sh 0.0.1` builds `build/release/Timetrack-0.0.1.dmg`.
