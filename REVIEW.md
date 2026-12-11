# Review loops — scored against the PLAN.md rubric

Each loop: build → score → list review items → fix the highest-value ones → re-score.

## Loop 1 — Core (distance math, models, parser, tracker, scoring)

Build: 41 unit tests written alongside the code. First run: **40 / 41 pass**.

| Review item found | Category | Fix |
|---|---|---|
| U-shaped green: area centroid lies *off* the putting surface, so "center" was shorter than "front" | 1 Correctness | `Green` now snaps its center to an interior point (`Polygon.interiorPoint`) when the centroid is outside; test asserts the center is on the green |
| Course summaries without a bounding box (recent/offline, point-mapped courses) queried only a 150 m box on refresh → holes missing | 1 / 5 | Fallback radius 1.2 km; refresh builds bounds from the hole lines |
| Live Overpass endpoints unreachable from the build sandbox (blocked / mirror outage) | 5 Resilience | Multi-endpoint failover, HTML/429 detection, distinct "offline" vs "server busy" errors, on-disk cache |

Re-run: **41 / 41 pass.**

## Loop 2 — Services & UI

Build: services, app state, 6 screens. Verified by `swiftc -parse` on all files and a full
`swiftc -typecheck` of Core + CourseService on Linux (SwiftUI/MapKit can't compile on Linux).

| Review item found | Category | Fix |
|---|---|---|
| Map framing put the camera center 62% along the line — the player would be hidden behind the bottom panel | 2 Glanceability | Re-derived from the real layout (visible band ≈ 10–70% of height): center 29% along the line, altitude 2.3× |
| `LocationService.init` read `manager` before `super.init()` (compile error) | 9 Buildability | Initialize authorization after `super.init()` |
| Fixes worse than 100 m were discarded → course list never loaded indoors / on Wi-Fi location | 5 Resilience | Accept up to 500 m; show accuracy in the badge |
| A weak fix (±40 m) still showed confident numbers | 1 / 6 | Card dims the numbers and shows "Weak GPS ±N — distances may be off" (text, not just color); VoiceOver says "about" |
| Empty score: "+" started at 1 | 3 Ergonomics | First "+" enters par, first "−" enters birdie; one tap for the common case |
| Row highlight applied to the label, not the list row | 2 | `listRowBackground` moved to the row |
| `URLSessionConfiguration.waitsForConnectivity` assignment fails to type-check on Linux | 9 | Removed (false is the default) |
| Overpass form body relied on `URLComponents`, which leaves `+ & =` ambiguous | 5 | Strict percent-encoding |
| SwiftUI/MapKit code can't be compiled in this environment | 9 | Added CI: Xcode build on macOS + tests on Linux (loop 3) |

### Score after loop 2

| # | Category | Weight | Score | Notes |
|---|---|---|---|---|
| 1 | Distance correctness | 20 | 18 | Thorough unit tests; not yet validated against live OSM data |
| 2 | Glanceability | 15 | 13 | 84pt center, F/C/B stacked like the green, labels on map lines |
| 3 | One-handed ergonomics | 10 | 9 | All controls bottom, 58–64pt targets, swipe card; menu top-right (rarely used) |
| 4 | Zero-tap flow | 10 | 9 | "You're at…" card, 2 taps to first number, auto-advance, screen awake |
| 5 | Offline & resilience | 10 | 9 | Cache, failover, round restore, manual greens, tap-to-measure for unmapped courses |
| 6 | Accessibility | 10 | 8 | VoiceOver labels/actions, haptics, color always paired with text |
| 7 | Battery & performance | 5 | 4 | GPS only while in-round & foreground |
| 8 | Architecture & tests | 10 | 9 | Pure Core, 41 tests; CourseService network layer untested |
| 9 | iOS API correctness / buildability | 10 | 6 | Parsed + reviewed, not yet compiled with the iOS SDK |
| | **Total** | **100** | **85** | |
