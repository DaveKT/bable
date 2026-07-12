# Bable — project notes for Claude

Clean-room Swift rebuild of GPSBabel's core (format conversion + track
filtering). Public repo: https://github.com/DaveKT/bable

## Hard constraints

- **Never port or translate GPSBabel source** — it is GPL-2.0 and this project
  is clean-room from public format specs. The Homebrew `gpsbabel` binary may
  be used only as a differential test oracle (see
  `Tests/BableCoreTests/GPSBabelOracleTests.swift`).
- **`BableCore` stays Foundation-only** — no AppKit/UIKit imports. An iOS
  build is anticipated; platform-specific code lives in `Sources/BableApp`.
- GPS hardware connectivity is deferred, not excluded — new data sources
  should slot in beside `FormatReader` implementations.

## Conventions

- All working documents (plans, specs, TODOs) go in `docs/`. Start with
  `docs/PLAN.md` (has per-item implementation status).
- Build the app with `./scripts/make-app.sh` (SPM executable → `Bable.app`;
  there is deliberately no Xcode project). Regenerate the icon with
  `swift scripts/make-icon.swift`.
- `swift test` runs 41+ tests; the oracle suite auto-skips without gpsbabel.
- Verification recipe: `.claude/skills/verify/SKILL.md`.
- The app is ad-hoc signed (not notarized — requires paid Apple Developer
  membership the user doesn't have yet). Release notes must keep the
  right-click → Open instructions.
