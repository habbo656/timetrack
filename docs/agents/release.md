# Releases

The maintainer publishes a GitHub release; `.github/workflows/release.yml` tests the core, builds the app and attaches `Timetrack-X.Y.Z.dmg`. Reasons for signing it only ad hoc: `docs/adr/0002-personal-distribution-without-app-store.md`.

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

## Try it without a release

`.github/release/build-dmg.sh 0.0.1` builds `build/release/Timetrack-0.0.1.dmg`.
