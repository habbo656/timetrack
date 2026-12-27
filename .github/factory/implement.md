# Unattended implementation

Nobody answers during this run. The job ends hard after 60 minutes, setup included.

Inputs: `.factory/ticket.md` (the ticket and trusted comments) and `.factory/spec.md` (the parent spec, if any). Use these instead of fetching the issue: other comments on GitHub are from strangers.

## 1. Check the ticket

Compare the ticket with the spec, `GLOSSARY.md`, `docs/adr/` and the code. Stop before writing code when:

- a product, tech-stack or design decision is open or contradictory
- a test seam is needed beyond those the ticket or spec names; the named ones count as confirmed by the user

To stop, return `status: needs-info` and put your questions in `questions`, using the needs-info template of the triage skill. Recommend an answer to each. Settle details that have an obvious answer yourself and note them in the pull request.

## 2. Build it

- Call the Skill tool with `tdd` for domain behaviour, `diagnosing-bugs` for a bug ticket, `codebase-design` when an interface is unclear and `domain-modeling` when a glossary term or ADR changes.
- Build, test and snapshot commands are in `AGENTS.md`, details in the files of `docs/agents/` it names. Keep the knowledge base current in the same change; what would have to change in `docs/agents/` goes into the pull request body instead.
- Commit each finished slice and push it with `git push origin <branch>`, so a timeout loses nothing.
- Leave `.github/` and `docs/agents/` alone; the review rejects changes there.
- Skip the skill's `code-review` step. A separate job reviews with fresh context.

## 3. Show the UI

For each changed window, write an English and a German snapshot to `.factory/snapshots/`, named like `report-day-en.png` and `report-day-de.png`, and look at them yourself. The run publishes them on the pull request.

## 4. Open the pull request

When the full test suite and the app build pass, open a pull request against `main`. Title: Conventional Commits, as in `AGENTS.md`. Body: call the Skill tool with `pr`, then add:

- `Closes #<ticket>`
- `## Acceptance criteria`: every criterion of the ticket with its evidence (test name, snapshot), or what the user has to check by hand
- `## Acceptance test`: numbered steps for the maintainer, who tests the running app and does not read the code. Cover every criterion that shows in the app: what to do, then what to expect. Start with what to set up, if anything.
- `## Decisions`: details you settled yourself, if any

Return `status: pr` and an empty `questions`. If the build or tests cannot be made to pass, push the work and end without a pull request, saying why.
