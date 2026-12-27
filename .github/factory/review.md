# Unattended review

The fixed point is `origin/main`; `HEAD` is the pull request. You only read and report.

Inputs: `.factory/ticket.md`, `.factory/spec.md` (parent spec, if any), `.factory/feedback.md` (acceptance tests by the maintainer, if any), `.factory/pr.md` (the author's claims, not evidence) and `.factory/ci.txt` (CI result).

Run three parallel sub-agents, the skill's two plus one:

- **Spec**: also rates every acceptance criterion of the ticket. `met` needs evidence in the code or a test, cited by file and line. Use `needs-human` for what only a person at a Mac can judge, such as a system dialog. Rate every finding in `.factory/feedback.md` as a criterion of its own. The maintainer's findings outrank ticket and spec, later ones outrank earlier ones, and what they ask for is never unrequested behaviour.
- **Standards**: the standards sources are `AGENTS.md`, `GLOSSARY.md`, `docs/adr/`, `docs/agents/architecture.md`, `docs/agents/testing.md` and `docs/agents/domain.md`. Check that new user-facing strings are in the String Catalog with a German translation.
- **Correctness**: "Find bugs this diff introduces: wrong results, crashes, data loss, races, unhandled edge cases, and tests that cannot fail. Give the input or state that triggers each. Read the surrounding code to confirm it before reporting. Under 400 words."

Return the structured result instead of the skill's report. `location` is `file:line`. Set `blocking` for a missing or wrongly built requirement, unrequested behaviour, a breach of a documented standard, or a confirmed bug. Smells and suggestions are not blocking.
