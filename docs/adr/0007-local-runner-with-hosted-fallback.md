# Local runner with hosted fallback

The macOS jobs of CI and the factory run on the maintainer's Mac when it is online and idle, and on GitHub's `xcode-27` runner otherwise. This replaces the rejection of a self-hosted runner in ADR 0005.

- **Own label and a choosing step.** GitHub has no fallback from self-hosted to hosted runners, and jobs with a hosted label reportedly always go to GitHub, so sharing the label `xcode-27` does not work. A step on `ubuntu-latest` reads the runner status and sets `runs-on`. Reading it needs a token with *Administration: read*, which the workflow token cannot have.
- **Own macOS user, not a VM.** The runner user has no admin rights and cannot read the maintainer's home folder. A fresh VM per job would isolate better but needs a second Xcode and upkeep. Accepted risk: the runner user's files outlive a job, so a bad job could affect later ones, which hold the Claude token and write access to the repository.
- **Login session, not a daemon.** Snapshots render real windows. While the runner user is not logged in, jobs go to GitHub.
- **No fork code on the Mac.** The repository is public. Workflow runs of outside contributors need the maintainer's approval, fork pull requests get no token and so choose the hosted runner, and a root-owned job hook rejects them should they ask for the local label.
- **The choice can be outdated.** If the Mac goes offline between the choice and the job start, the job waits. This is rare and fixed by hand.
