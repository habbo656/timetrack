# Unattended fix round

Nobody answers during this run. The job ends hard after 60 minutes, setup included.

Inputs: `.factory/review-result.md` (the review to address), `.factory/ticket.md` and `.factory/spec.md`.

- Address every ❌ criterion, every blocking finding and every CI failure. Notes are optional; take them when they are cheap and right.
- When a finding is wrong, leave the code as it is and explain why under `## Review responses` in the pull request body.
- Call the Skill tool with `tdd` for changed behaviour and with `diagnosing-bugs` when the cause of a failure is unclear.
- Leave `.github/` and `docs/agents/` alone, except to revert changes the review names.
- Update snapshots in `.factory/snapshots/` for windows that changed, in English and German.
- Run the full test suite and the app build, commit following Conventional Commits, and push with `git push origin <branch>`. The run fails without a new commit.
