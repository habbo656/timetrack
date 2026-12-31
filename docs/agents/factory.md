# Software factory

GitHub Actions takes one `ready-for-agent` ticket at a time to a reviewed pull request; the maintainer merges. Reasons: `docs/adr/0005-software-factory-on-github-actions.md`.

## Flow

| Trigger | What happens |
| --- | --- |
| `needs-triage` applied | `factory-triage.yml` comments a recommendation. The maintainer sets the label. |
| Owner comments on a `needs-info` issue | Back to `needs-triage`, triage runs again. |
| `ready-for-agent` applied, or an issue closed | `factory.yml` picks the lowest unblocked ticket, unless a factory pull request is open. |
| Ticket has an open question | The agent asks on the issue and sets `needs-info`. |
| Pull request opened | CI, then a review for spec, standards and correctness. Up to two fix rounds. |
| Review passes | The maintainer is asked for an acceptance test. |
| Acceptance test: review with **Request changes** | The agent reworks the pull request, then CI, review and up to two fix rounds run again, and the maintainer is asked once more. Repeats as often as needed. |
| Acceptance test: approved and merged | The ticket closes and the next one starts. |
| Still failing, or a job failed | `ready-for-human` on the ticket. The open pull request pauses the queue; **Request changes** starts another attempt. |

Only issues written by the owner are implemented, and only the owner's actions start a run. Specs (issues with sub-issues) are skipped. To implement someone else's issue, write your own ticket for it. The issue forms in `.github/ISSUE_TEMPLATE/` set only `bug` or `enhancement`: a `needs-triage` set by a stranger's issue would start no triage; apply it yourself.

## Acceptance test

The maintainer tests the app, not the code. The pull request lists the steps under `## Acceptance test`.

1. Get and start the build:

   ```sh
   gh pr checkout <n> && xcodegen generate
   xcodebuild -project Timetrack.xcodeproj -scheme Timetrack -configuration Debug -derivedDataPath build build
   pkill -x Timetrack; open build/Build/Products/Debug/Timetrack.app
   ```

2. Collect all findings in one review: *Files changed › Review changes › Request changes*, or `gh pr review <n> --request-changes --body "..."`. Say what you did, what you saw and what you expected. The agent reads text only, not attached images.
3. If everything fits, approve and merge.

A plain comment on the pull request starts nothing. When the agent has a question about a finding, it asks in a comment; answer with another **Request changes** review.

## Operating it

- **Stop or start:** `gh variable set FACTORY_ENABLED --body false` (or `true`). A run in progress finishes; cancel it with `gh run cancel <id>`.
- **Start by hand:** `gh workflow run factory.yml`. Needed after a `needs-info` stop when another ticket is ready.
- **Retry a ticket:** close its pull request, then apply `ready-for-agent` again. The branch `factory/issue-<n>` is continued; delete it to start over.

## Setup

1. Install the Claude GitHub App for this repository only: <https://github.com/apps/claude>.
2. Run `claude setup-token` and store the token: `gh secret set CLAUDE_CODE_OAUTH_TOKEN`.
3. Protect `main`: require a pull request with one approval and the check `Tests and build`; let the repository admin bypass.
4. `gh variable set FACTORY_ENABLED --body true`.

## Local runner

macOS jobs run on the maintainer's Mac (label `timetrack-mac`) when it is online and idle, else on GitHub's `xcode-27`. `choose-runner.sh` decides right before the jobs start; it waits up to 3 minutes for a busy Mac. Reasons and risks: `docs/adr/0007-local-runner-with-hosted-fallback.md`.

Set up:

1. In Terminal: `.github/runner/install.sh`. It creates the user `ghrunner` without admin rights and registers the runner.
2. Log in once as "GitHub Runner" with fast user switching, then switch back. Repeat after every restart: the runner lives in that login session, because snapshots need one.
3. Create a [fine-grained token](https://github.com/settings/personal-access-tokens/new) for this repository only, with *Administration: Read-only*, and store it: `gh secret set RUNNER_STATUS_TOKEN`. When it is missing or expired, all jobs run on GitHub.

Operate:

- **Check:** `gh api repos/habbo656/timetrack/actions/runners --jq '.runners[] | {name, status, busy}'`
- **Pause:** log "GitHub Runner" out. All jobs then run on GitHub.
- **A CI job stays queued:** nothing to do. After 5 minutes on the Mac or 15 minutes on GitHub the run is cancelled and restarted (see below).
- **A factory job stays queued for the Mac:** the Mac went offline or another job took it. Wake it, or cancel the run and re-run the failed jobs.
- **After changing `job-started.sh`:** run `install.sh` again.
- **Remove:** log "GitHub Runner" out, delete the runner under *Settings › Actions › Runners*, then `chmod -a "user:ghrunner deny list,search,add_file,add_subdirectory,delete_child" ~`, `sudo sysadminctl -deleteUser ghrunner`, `sudo dseditgroup -o delete ghrunner` and `sudo rm -r /usr/local/libexec/timetrack-runner`.

## Jobs without a runner

GitHub often has no free `xcode-27` machine and cancels the job after 15 minutes ("The job was not acquired by Runner of type hosted"). `restart.yml` starts such a run again, up to three times; other failures are left alone. CI and releases start over and choose the runner again. The factory also starts over when `Implement` or `Rework after acceptance test` got no runner; in later stages it repeats only the lost job and what follows it, on the same runner label. After the last attempt the ticket gets `ready-for-human`.

## Where things live

- `.github/workflows/`: `ci.yml`, `factory.yml`, `factory-triage.yml`, `restart.yml`; `release.yml` and `release-label.yml` belong to the releases (`docs/agents/release.md`)
- `.github/ci/`: CI's checks of the windows and translations, also to run locally
- `.github/actions/`: the verify and fix steps, used once per round
- `.github/factory/`: scripts, and one instruction file per stage that adapts the mattpocock skill to an unattended run
- `.github/runner/`: setup of the local runner and its job hook
- `.factory/` (gitignored): context, tools and snapshots of a run
- Branch `factory-snapshots`: images shown on pull requests

Actions and skills are pinned to commits. To update the skills, change `skills_commit` in `prepare.sh` and check the stage instructions against the new version.
