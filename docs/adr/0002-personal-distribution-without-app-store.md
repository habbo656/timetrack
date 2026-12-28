# Personal distribution, no App Store

The app is made for the user's own Mac and never ships through the App Store. This drops App Store sandbox and review constraints, so the global shortcut, idle detection and screen-lock detection can use whatever macOS APIs fit best. Publishing later would require revisiting sandboxing, signing and notarization.

## Releases as an ad-hoc signed DMG (2026-12-23)

GitHub releases carry a DMG that is signed ad hoc and not notarized. macOS blocks each downloaded version until the user allows it once.

- **Not the free Apple account.** Its "Apple Development" certificate cannot be notarized, so the warning stays. It would also put the maintainer's name or email address into a public download, and needs renewing every year.
- **Not the Developer Program** (99 USD a year) while the app has one user. Only it removes the warning; the signing step can be replaced later.
- **Known limit:** macOS ties permissions such as calendar access to the signature, and an ad-hoc signature changes with every build, so it may ask again after an update. A self-signed certificate would be enough to fix that.

## Offered to other users (2026-12-23)

The app is now offered to others through the public repository, with a README for them. Releases stay ad-hoc signed for now, so the README explains why macOS blocks the app and how to allow it. "While the app has one user" no longer holds as the reason against the Developer Program; joining it stays open.

## App Store considered again and rejected (2026-12-28)

The App Store shows the legal name of an individual developer as the seller, and a Developer ID certificate contains it as well. The maintainer does not want to publish it, so the app stays an ad-hoc signed DMG (#138). It is sandboxed nevertheless (docs/adr/0013).

## Also through a Homebrew tap of our own (2026-12-28)

Homebrew's official casks have to be notarized, so the app is offered through the tap `habbo656/homebrew-timetrack-tap` (#149). The cask leaves the quarantine attribute alone, although macOS then blocks the app after every upgrade: removing it would bypass Gatekeeper without the user knowing.
