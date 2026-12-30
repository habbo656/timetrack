---
name: readme
description: Recreate or update README.md and its screenshots from the current code. Use when the user asks for it, or when a change alters a core feature, a permission, a system requirement, the installation, or the look of the Report's Week or the Input Line.
---

The README is for a **potential user** deciding whether to install Timetrack: what it does, for whom, how to get it running, what it asks macOS for. Developer material stays in `AGENTS.md` and `docs/agents/`.

## Steps

1. **Collect the facts.** Read `README.md`, `GLOSSARY.md`, `docs/adr/`, `docs/agents/release.md` and `project.yml`, plus `git log` since the README's last commit. Done when every statement in the README is confirmed by the code or marked for change, including each default value and shortcut.
2. **Audit the permissions.** Search `App/` and `TimetrackCore/Sources/` for every API behind a macOS prompt or a System Settings switch (notifications, login items, Accessibility, Input Monitoring, screen recording, calendar, microphone, files), for network access, and `project.yml` for `*UsageDescription` keys and entitlements. Done when the Permissions table matches the findings in both directions, and the list of what Timetrack does not ask for holds.
3. **Render the screenshots:** `.claude/skills/readme/screenshots.sh`. Look at both PNGs: English, light, demo data, blocks filling the Timeline, Project suggestions showing. If they need another moment or text, change the script, so that the next run repeats it.
4. **Write.** Edit what changed and keep the rest word for word; write from scratch only if the README is missing or the user asks. Follow the outline below.
5. **Check.** Every relative link and image exists, the license named is the one in `LICENSE`, and the release link opens. Show the user a summary of what changed.

## Outline

1. Name, one-sentence pitch, screenshot of the Report's Week.
2. **Who it is for**, and who is better served elsewhere.
3. **Features**: at most eight bullets, each a bold benefit plus one or two sentences; the Input Line's screenshot sits here.
4. **Installation**: requirements, steps, the Gatekeeper approval with its reason and exact button names, update and how to learn about new versions, backup, restore and moving to a new Mac, uninstall with everything left behind.
5. **Permissions**: table of permission, purpose, and what happens without it; then what Timetrack does not ask for.
6. **Privacy**, **Building from source** (short, pointing to `AGENTS.md`), **Support** (one or two sentences with a text link to <https://buymeacoffee.com/habbo656>, no button image), **License**.

## Rules

- English, with the terms of `GLOSSARY.md`, each explained by its context on first use.
- Only features in the current code; open issues are not features.
- Say plainly that the app is not notarized. Recommend the per-app approval in System Settings as the only way; leave Gatekeeper on.
- Link to `/releases`, not `/releases/latest`: the latter skips pre-releases.
- For the Gatekeeper steps, check [Apple's page](https://support.apple.com/guide/mac-help/mh40616/mac) when the minimum macOS version changes.
