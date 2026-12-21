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
| Review passes | The maintainer is requested as reviewer. Merging closes the ticket and starts the next one. |
| Still failing, or a job failed | `ready-for-human` on the ticket. The open pull request pauses the queue. |

Only issues written by the owner are implemented, and only the owner's actions start a run. Specs (issues with sub-issues) are skipped. To implement someone else's issue, write your own ticket for it.

## Operating it

- **Stop or start:** `gh variable set FACTORY_ENABLED --body false` (or `true`). A run in progress finishes; cancel it with `gh run cancel <id>`.
- **Start by hand:** `gh workflow run factory.yml`. Needed after a `needs-info` stop when another ticket is ready.
- **Retry a ticket:** close its pull request, then apply `ready-for-agent` again. The branch `factory/issue-<n>` is continued; delete it to start over.

## Setup

1. Install the Claude GitHub App for this repository only: <https://github.com/apps/claude>.
2. Run `claude setup-token` and store the token: `gh secret set CLAUDE_CODE_OAUTH_TOKEN`.
3. Protect `main`: require a pull request with one approval and the checks `Core tests` and `App build`; let the repository admin bypass.
4. `gh variable set FACTORY_ENABLED --body true`.

## Where things live

- `.github/workflows/`: `ci.yml`, `factory.yml`, `factory-triage.yml`
- `.github/actions/`: the verify and fix steps, used once per round
- `.github/factory/`: scripts, and one instruction file per stage that adapts the mattpocock skill to an unattended run
- `.factory/` (gitignored): context, tools and snapshots of a run
- Branch `factory-snapshots`: images shown on pull requests

Actions and skills are pinned to commits. To update the skills, change `skills_commit` in `prepare.sh` and check the stage instructions against the new version.
