# Bable

[![CI](https://github.com/DaveKT/bable/actions/workflows/ci.yml/badge.svg)](https://github.com/DaveKT/bable/actions/workflows/ci.yml)

A native Swift rebuild of the parts of [GPSBabel](https://www.gpsbabel.org) that
matter for modern workflows: **file format conversion** and **track
cleanup/filtering**, on macOS Tahoe and later. No Qt, no legacy dependencies —
a SwiftUI app, a `gpsbabel`-style command-line tool, and a reusable
platform-independent core library.

Everything is implemented clean-room from public format specifications
(GPSBabel is GPL-2.0; no code was ported).

## Formats

| Format | Read | Write |
|---|---|---|
| GPX 1.1 (reads 1.0) | ✔ | ✔ |
| Google Earth KML / KMZ | ✔ | ✔ |
| Garmin Training Center TCX | ✔ | ✔ |
| Garmin FIT | ✔ | — |
| CSV (flexible column headers) | ✔ | ✔ |
| NMEA 0183 (GGA/RMC) | ✔ | — |

Heart rate, cadence, speed, power, and temperature travel across formats that
support them (GPX Garmin extensions ↔ TCX ↔ FIT).

## Filters

Duplicate removal · Douglas-Peucker simplification (max error or point
budget) · gap interpolation · radius and bounding-box include/exclude ·
reverse · waypoint sort · track merge/split · waypoint↔route↔track transforms.
Filters chain in order, exactly like `gpsbabel -x`.

## The app

```sh
./scripts/make-app.sh   # builds Bable.app in the repo root
```

Drop any supported file on the window, stack filters in the sidebar, watch the
live MapKit preview, export in your chosen format.

## The CLI

```sh
swift build
.build/debug/bable -f ride.fit -x simplify,error=5 -x dedupe -F ride.gpx
.build/debug/bable formats     # capability listing
.build/debug/bable --help      # filter reference
```

Formats are inferred from file extensions; use `-i`/`-o` to override.

## Library

`BableCore` is a Foundation-only Swift package target (macOS 15+/iOS 17+) —
usable from a future iOS app unchanged. `FormatRegistry.read(from:)`,
`FilterChain`, `FormatRegistry.write(_:to:)` is the whole API surface.

## Development

```sh
swift test              # unit + round-trip tests
```

If Homebrew `gpsbabel` is installed, differential oracle tests also run,
comparing Bable's output against GPSBabel's for the same inputs.

Working documents live in [docs/](docs/) — start with [docs/PLAN.md](docs/PLAN.md).
