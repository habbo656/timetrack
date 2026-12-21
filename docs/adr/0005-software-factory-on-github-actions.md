# Software factory on GitHub Actions

Tickets are implemented by Claude agents in GitHub Actions, driven by the existing triage labels, and merged only by the maintainer.

- **Public repository with GitHub-hosted runners.** Building the app needs macOS 27, and SwiftData rules out Linux. Hosted macOS minutes are free only for public repositories, which also get branch protection on the free plan. The maintainer's Mac takes the macOS jobs when it is available: see ADR 0007, which replaces the original rejection of a self-hosted runner.
- **One ticket at a time.** Most tickets build on each other and share files such as the String Catalog, so parallel work would mainly produce conflicts.
- **Two fix rounds, then the maintainer.** This caps the usage a stuck ticket can burn.
- **Review in separate jobs with fresh context**, on three axes (spec, standards, correctness), so the implementer does not grade its own work.
- **Claude subscription and the official Claude GitHub App.** No API costs and no private key to manage. In return, runs share the maintainer's usage limits, and the app has broader permissions than the factory needs.
- **Strangers cannot steer it.** On a public repository anyone can write issues and comments, so only the owner starts runs, only the owner's tickets are implemented, and other people's comments are withheld from the agents.
