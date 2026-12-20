# timetrack

Mac app for logging working hours and assigning activities to projects. Core output: a daily summary per project and day: time spent plus a summary of the activities.

## Working with the user

- Resolve ambiguity by asking the user. Every product, tech-stack and design decision is theirs; record the answer (see Knowledge base) so it is asked once.
- When a requirement inflates complexity disproportionately, tell the user and propose simpler alternatives; the user decides.
- Build UI-first: a clickable UI prototype on mock data comes first so the user can verify the experience; real functionality is wired in afterwards.
- Build MVP-first: ship the smallest useful version, then extend. Deferred ideas become GitHub issues labelled `needs-triage`.
- Conversation language is German; all repo documentation is written in English.

## Knowledge base

The agent maintains the repo's knowledge base and keeps it current in the same change that alters the facts:

- **Domain terms** → `GLOSSARY.md`; **decisions and their reasons** → `docs/adr/`. Layout and reading rules: `docs/agents/domain.md`.
- **Conventions and gotchas** an agent cannot discover from the code → this file.
- **Specs and tickets** → the issue tracker below.

## Agent skills

### Issue tracker

GitHub Issues on `habbo656/timetrack` via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical labels, unchanged (`needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` plus `docs/adr/` at the repo root. See `docs/agents/domain.md`.
