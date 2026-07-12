---
name: verify
description: Build, run, and verify the bable CLI and Bable.app end-to-end
---

# Verifying bable

## Build

- `swift build` — debug build of everything (BableCore, bable CLI, BableApp).
- `./scripts/make-app.sh` — release build + assembles `Bable.app` at repo root (ad-hoc signed).

## CLI surface (primary, fully drivable)

Binary: `.build/debug/bable`. Argument style mirrors gpsbabel:

```sh
.build/debug/bable formats                                   # list formats
.build/debug/bable -f in.gpx -x dedupe -x split,time=3600 -F out.kml
.build/debug/bable -f in.kmz -F back.gpx                     # round trip
.build/debug/bable -f in.gpx -x simplify,error=10            # summary only, no output file
```

Good probes: nonexistent input, `-F x.fit` (read-only format), unknown filter,
`simplify` with no args, dangling `-F`, unknown extension, corrupt XML.
All should exit 1 with a one-line `bable: ...` message; usage exits 64.

## GUI surface

`open Bable.app`, then `pgrep -x Bable` to confirm it stays alive; check
`~/Library/Logs/DiagnosticReports/` for crashes; quit with
`osascript -e 'tell application "Bable" to quit'` (falls back to `pkill -x Bable`).

**Gotcha:** screencapture and System Events scripting fail without Screen
Recording / Accessibility permission for the host terminal — GUI verification
beyond launch/alive/quit needs those granted in System Settings, or a human
looking at the screen.

## Tests (CI's job, not verification)

`swift test` — 36+ unit/round-trip tests. Oracle comparison against Homebrew
gpsbabel is planned but only runs when `gpsbabel` is on PATH.
