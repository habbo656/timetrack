# Unattended fix round

Nobody answers during this run. The job ends hard after 60 minutes, setup included.

Inputs: `.factory/review-result.md` (the review to address), `.factory/ticket.md`, `.factory/spec.md` and `.factory/feedback.md` (all acceptance tests by the maintainer so far).

The review is either the factory's own or the maintainer's acceptance test. The acceptance test describes what the maintainer saw in the running app:

- Every finding counts, however briefly it is worded. It outranks the ticket and spec, and a later acceptance test outranks an earlier one. When it changes a decision recorded in the spec, an ADR or the glossary, update the repo's docs in the same change.
- Reproduce the finding first, with a test or a snapshot. Then fix the cause and look for the same problem elsewhere in this change.
- When a finding is ambiguous, needs a product or design decision, or is a new feature too large for this ticket, change nothing and return `status: needs-info` with your `questions`. Recommend an answer to each; for a large feature, recommend a follow-up ticket.
- Answer each finding under `## Acceptance test responses` in the pull request body: what was wrong and what changed.

For both kinds of review:

- Address every ❌ criterion, every blocking finding and every CI failure. Notes are optional; take them when they are cheap and right.
- When a finding of the factory review is wrong, leave the code as it is and explain why under `## Review responses` in the pull request body.
- Call the Skill tool with `tdd` for changed behaviour and with `diagnosing-bugs` when the cause of a failure is unclear.
- Leave `.github/` and `docs/agents/` alone, except to revert changes the review names.
- Update snapshots in `.factory/snapshots/` for windows that changed, in English and German.
- Run the full test suite and the app build, commit following Conventional Commits, and push with `git push origin <branch>`. Then return `status: fixed` and an empty `questions`. That status fails without a new commit.
- Keep `## Acceptance test` in the pull request body current.
