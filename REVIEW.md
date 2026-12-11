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

## Loop 3 — Real iOS build in CI

Build: pushed with `.github/workflows/ci.yml`. GitHub Actions run on macOS 15 / **Xcode 16.4**:

- `xcodebuild` for the iOS Simulator: **BUILD SUCCEEDED, 0 Swift warnings** (only Xcode tooling notices: AppIntents metadata skipped, ONLY_ACTIVE_ARCH for a generic destination)
- `swift test` on Linux and on macOS: **41 / 41 pass** on both

That closes the biggest open item (category 9).

### Score after loop 3

| # | Category | Weight | Score | Δ |
|---|---|---|---|---|
| 1 | Distance correctness | 20 | 18 | — |
| 2 | Glanceability | 15 | 13 | — |
| 3 | One-handed ergonomics | 10 | 9 | — |
| 4 | Zero-tap flow | 10 | 9 | — |
| 5 | Offline & resilience | 10 | 9 | — |
| 6 | Accessibility | 10 | 8 | — |
| 7 | Battery & performance | 5 | 4 | — |
| 8 | Architecture & tests | 10 | 9 | — |
| 9 | iOS API correctness / buildability | 10 | 9 | +3 (compiles clean with Xcode; not yet run on a physical device) |
| | **Total** | **100** | **88** | |

### Deferred items (need a real device / course, or a later version)

| Item | Category | Why deferred |
|---|---|---|
| Validate parsing against live OSM data for several real courses | 1 | Overpass is unreachable from the build sandbox. The app has a cached + failover path; validate on device |
| Tune map framing (`d * 0.29`, altitude `2.3×`) on device | 2 | Needs a screen. Worst case is a slightly loose or tight fit; the re-center button is always one tap away |
| Sunlight "high-contrast" mode; Dynamic Type for the 84pt numbers | 2 / 6 | The numbers are already at max useful size; the captions already scale |
| Network-layer tests for CourseService (URLProtocol stub) | 8 | Needs an Xcode test target; Core logic it relies on is covered |
| Apple Watch, Live Activity, plays-like (elevation/wind) | — | Out of v1 scope per PLAN.md |

## Loop 4 — Trial courses: Calusa CC and Esplanade at Azario (Lakewood Ranch, FL)

Build: pulled the real OpenStreetMap data for both courses (OSM main API; Overpass is blocked
from the build sandbox) and checked it against Esri satellite imagery and the GolfPass scorecards.

| Review item found | Category | Fix |
|---|---|---|
| **Neither course has `golf=hole` lines in OSM** — the v1 parser would have shown both as "not mapped" | 1 / 5 | Bundled course packs (`tools/make_course_pack.py` + `tools/trial_courses.json`) built from OSM way ids, with the scorecard (par, stroke index, every tee set) |
| Azario has all 18 greens, 61 tee boxes and 92 hazards mapped, but no hole numbers | 1 | Paired tee strings → greens from the imagery and fairways; numbered only where clubhouse position, green→next-tee adjacency **and** the tee-yardage fingerprint agree (1, 2, 9, 13–16, 18). Automated routing (assignment / beam search) was tried and rejected — it produced plausible-looking but wrong pairings |
| Calusa's outline was added to OSM 9 days ago; none of its holes are mapped (the nearby greens belong to Lakewood National) | 5 | Scorecard-only pack; holes are set up in-round |
| "Set Green" created a center-only green even when the golfer tapped a mapped green outline | 1 | Taps within 20 m of a mapped green snap to its outline → real front/back |
| Holes set up in-round had no tee → no map orientation, no hazards, no auto-advance | 4 | The first **Mark Shot** on a hole records the tee; hazards are attached from the course's hazard pool |
| Auto-advance only recognised the back tee (tee 1 of 5) | 4 | `HoleTracker` matches any tee box |
| **Bug from v1:** with no green set, the "tap the green" message hid the target panel — the Set Green button could never appear | 4 / 9 | Target panel now takes precedence |
| Bundled-file lookup used an API that differs between Apple and Linux Foundation | 9 | Path-based lookup; type-checks on both |
| No way to fix a wrong green | 5 | Round menu → "Change This Hole's Green" (returns a mapped green to the pool) |

Verification: **54 / 54 tests**, including real-data tests — every pre-mapped Azario tee box sits
within 45 yd of one of that hole's card yardages, par 3s < 260 yd, par 5s > 420 yd, real green
depth 8–45 m, in-round setup (snap, record tee, clear) and backward-compatible decoding of
courses cached by v1. CI additionally checks the packs are inside the built `.app`.

### Score after loop 4

| # | Category | Weight | Score | Δ |
|---|---|---|---|---|
| 1 | Distance correctness | 20 | 19 | +1 validated on real course geometry |
| 2 | Glanceability | 15 | 13 | — |
| 3 | One-handed ergonomics | 10 | 9 | — |
| 4 | Zero-tap flow | 10 | 9 | — (one tap per unmapped hole, first round only) |
| 5 | Offline & resilience | 10 | 10 | +1 trial courses bundled; work with no signal or server |
| 6 | Accessibility | 10 | 8 | — |
| 7 | Battery & performance | 5 | 4 | — |
| 8 | Architecture & tests | 10 | 10 | +1 real-data tests, reproducible pack generator |
| 9 | iOS API correctness / buildability | 10 | 9 | — |
| | **Total** | **100** | **91** | |

### What the trial still depends on

- **Azario holes 3–8, 10–12, 17** and **all of Calusa**: tap the green once per hole on the first round.
- Azario hole numbering for the pre-mapped holes is inferred (no layout map was available) — if a
  green is wrong, use "Change This Hole's Green". A licensed course database (iGolf, GolfLogix,
  Golf Intelligence…) would remove this step for every course.


## Loop 5 — Safari web version

**Goal:** test on the course this week from Safari, without an Xcode build.

Build: `web/index.html` (single page, no framework) + `web/core.js` (port of Geo, Distances,
CourseSetup and HoleTracker) + the two course packs, which now also carry fairway and tee-area
outlines for drawing. Checked with headless iPhone 14 runs (GPS on, GPS denied, dark mode) and in
the claude.ai viewer.

| Review item | Category | Fix |
|---|---|---|
| Map squeezed to ~250 pt by a tall distance panel | 2 Glanceability | Single-line hazard rows, smaller labels; map now ~60% of the screen |
| Hazard distance chips overlapped on the map | 2 | Chips that would collide are skipped |
| Header wrapped to 3 lines; "Mark shot" wrapped | 2 / 3 | Ellipsis + nowrap |
| Map blank until satellite tiles loaded | 5 Resilience | Vector course drawn under the tiles |
| Satellite blocked in sandboxed preview | 5 | Probe tile; falls back to vector drawing, menu shows "Unavailable here" |
| Location blocked (preview, or permission off) | 4 Zero-tap | Switches to test mode and says so |
| Unassigned hole framed only around the player | 4 | View includes the 3 nearest unassigned greens |
| Saved tee included a GPS accuracy field | 8 | Stores lat/lon only |
| "End round" with no confirmation (no `confirm()` in sandbox) | 6 | Second tap confirms |
| Menu "Done" button styled as a full-width row | 2 | Fixed |

Verification: **15 / 15 Node tests** (haversine, F/C/B, U-shaped green, hazards with side,
real-pack yardages vs. card, snapping, setup export/re-apply, auto-advance and pause), 54 / 54
Swift tests unchanged, browser runs with no page errors.

### Score after loop 5 (web build, same rubric; category 9 judged as Safari/web API correctness)

| # | Category | Weight | Score |
|---|---|---|---|
| 1 | Distance correctness | 20 | 19 |
| 2 | Glanceability | 15 | 13 |
| 3 | One-handed ergonomics | 10 | 9 |
| 4 | Zero-tap flow | 10 | 8 (Safari asks for location on each visit; no background GPS) |
| 5 | Offline & resilience | 10 | 7 (needs signal to open the page; no service worker yet) |
| 6 | Accessibility | 10 | 8 |
| 7 | Battery & performance | 5 | 4 |
| 8 | Architecture & tests | 10 | 10 |
| 9 | Platform API correctness | 10 | 9 |
| | **Total** | **100** | **87** |

Next for the web build: a service worker so the page and packs load with no signal (+3),
and heading-up map rotation from the compass (needs a tap to grant motion access in iOS Safari).


## Loop 6 — mobile testing on Safari's engine

Every check so far had run in Chromium. iPhone Safari is WebKit, so `web/test/mobile.e2e.js`
now drives the page in WebKit with touch, at iPhone SE (3rd gen) 375×667, iPhone 15 393×852
and 15 Pro Max 430×932. Each device runs: live GPS on hole 1, layout checks (no sideways
scroll, controls on screen and ≥ 44 pt, map ≥ 40% of the screen, no overlapping or clipped text),
tap-to-measure, swipe both ways, meters, scorecard, mark shot + walk, auto-advance, reload, then
location-denied test mode in dark mode with "Move me here" and Set-as-green. It runs again with
Google Fonts blocked (no signal). CI runs it on every push.

| Found on mobile | Category | Fix |
|---|---|---|
| `light-dark()` colours need iOS 17.5; on older iPhones every colour var was invalid | 9 / 6 | Plain vars + `prefers-color-scheme` media query |
| Auto-advance needed two fixes 6 s apart; iOS may send none while you stand still on a tee | 4 Zero-tap | Re-checks the last good fix every 2 s |
| Test mode: moving to a hole with no tee erased your position (no distances after Set as green) | 4 | Keeps your position when the hole has no tee |
| No unassigned green within 550 m → nothing to tap on an unmapped hole | 4 | Always shows the nearest 2 within 1.5 km |
| iPhone SE: "Mark shot" clipped; "Target to green" and hazard names truncated | 2 / 3 | Narrow-screen layout (≤ 419 pt), "To green" |
| iPhone 15: hazard names clipped by 2–3 pt | 2 | Same narrow layout now covers 393 pt phones |
| Number font from Google: wider fallback with poor signal | 5 | Barlow Semi Condensed bundled (3 × 16 KB, OFL) |
| Oversized "—" before a distance is known | 2 | Smaller, muted placeholder |

Result: **all checks pass on all three iPhones**, with and without web fonts; 15/15 unit tests.
Not covered: a physical iPhone, real GPS noise, sunlight readability, and the iOS
"Add to Home Screen" mode; those need the on-course trial.

### Score after loop 6 (web build)

| # | Category | Weight | Score | Δ |
|---|---|---|---|---|
| 1 | Distance correctness | 20 | 19 | — |
| 2 | Glanceability | 15 | 14 | +1 verified at every iPhone width |
| 3 | One-handed ergonomics | 10 | 9 | — |
| 4 | Zero-tap flow | 10 | 9 | +1 auto-advance standing still; setup always shows candidates |
| 5 | Offline & resilience | 10 | 7 | — (fonts bundled; page itself still needs signal to open) |
| 6 | Accessibility | 10 | 8 | — |
| 7 | Battery & performance | 5 | 4 | — |
| 8 | Architecture & tests | 10 | 10 | — |
| 9 | Platform API correctness | 10 | 10 | +1 older iOS colour support, tested on WebKit |
| | **Total** | **100** | **90** | +3 |


## Loop 7 — hole stuck after 3; a map that looks like the course

**Reported:** "the app's hole doesn't change after hole 3" and "make the map more real looking —
compare to the top apps".

**Cause of the stuck hole:** auto-advance only fired at the *next hole's tee*. Azario holes 4–8,
10–12 and 17 have no tee yet, so from hole 3 on it never moved. Manual ‹ › worked on every hole
(checked 1→18 in WebKit).

| Fix | Where |
|---|---|
| Second rule: you were on green N, then you're 60 m+ from it for 6 s → hole N+1 (works with no tee) | `HoleTracker.swift`, `core.js` (+ tests on real Azario data) |
| On a hole with no green, standing on an unassigned mapped green for 15 s offers it as this hole's green (one tap); then the rule above works | web |

**Compared with the top apps** (18Birdies, Golfshot, Hole19, Garmin, SwingU — their standard
features; search results were thin and mostly vendor pages, so this goes by well-known features,
not a hands-on test):

| Feature they share | Before | Now |
|---|---|---|
| Satellite hole view, rotated tee-to-green | ✓ on a real host | ✓ (cleaner: only this hole's green outlined) |
| Illustrated map when imagery isn't there (Hole19 / Golf Pad style) | flat colour blocks | textured rough, mowing stripes across the line of play, greens with fringe, sand with lip and shadow, water with shoreline, roads, neighbourhoods, buildings, wetland, woods |
| Drag the target, live you→target→green | tap only | drag ✓ |
| Layup / distance arcs (Garmin, Golfshot) | — | every 50 yd/m from you ✓ |
| Hazard distances on the map | chips covered the bunkers | beside each hazard, away from the line, never overlapping |
| Move the pin (Garmin green view) | — | tap the green in Green view ✓ (menu → reset) |
| Hole preview when you're not on it | line to your real position, 1,000+ yd chips | measured from the tee ("Tee · reach / carry") |
| "Plays like" elevation | — | not done: needs elevation data |

Data: course packs for the web gained a `scenery` layer from OSM (boundary, rough, woods, wetland,
residential, buildings, roads/cart paths); the iOS packs are unchanged.

Verification: WebKit iPhone SE / 15 / 15 Pro Max, with and without web fonts — all checks pass,
now including drag, pin, and the hole 2 → 3 walk-off with no tee mapped. 16/16 web unit tests,
55/55 Swift tests.

### Score after loop 7 (web build)

| # | Category | Weight | Score | Δ |
|---|---|---|---|---|
| 1 | Distance correctness | 20 | 19 | — |
| 2 | Glanceability | 15 | 15 | +1 arcs, hazard labels beside hazards, realistic map |
| 3 | One-handed ergonomics | 10 | 9 | — |
| 4 | Zero-tap flow | 10 | 10 | +1 hole advances on every hole, green offered automatically |
| 5 | Offline & resilience | 10 | 7 | — |
| 6 | Accessibility | 10 | 8 | — |
| 7 | Battery & performance | 5 | 4 | — |
| 8 | Architecture & tests | 10 | 10 | — |
| 9 | Platform API correctness | 10 | 10 | — |
| | **Total** | **100** | **92** | +2 |

Still open: page loads with no signal (service worker), elevation ("plays like"), and the
"you're on an unassigned green" prompt in the iOS app.

## Loop 8 — a golfer's walk-through (web)

Played a round in the head of a weekend golfer, phone in one hand, glove on: what slows you down
or gets in the way between shots?

| Finding (golfer's view) | Fix |
|---|---|
| Scoring meant opening the card and pressing + several times, so most holes went unscored | Leaving a played hole shows a strip: *Hole 2 · Par 5 — your score?* with Birdie / Par / Bogey / Double chips, one tap. The card has the same chips |
| The centre number jumps a few yards while you stand still | GPS smoothing: fixes within the reported accuracy blend in; a real move (beyond it) jumps straight there |
| "What do I hit from here?" — the top apps answer this | Club tip for the centre / pin / target from an editable bag (typical amateur distances by default) |
| A mis-tapped *Mark shot* couldn't be taken back | *Undo* next to the live shot distance |
| Bug: *Mark shot* away from the hole (car park, range) saved a wrong tee | The tee is only recorded within 650 m of the hole's green, or on the course when the hole has no green yet (web and Swift, with tests) |
| A target stayed on the map after you walked to it | It clears when you get there |
| The scorecard only edited the current hole | Tap any hole on the card to edit it, or jump the map to it; putts row added |
| Dark mode is hard to read in sunshine | *Bright display* (default on) keeps the light theme; *Keep screen on* can be turned off |
| No sense of how the round went | Round summary on the card once 18 holes are scored: total, to par, putts, birdies / pars / bogeys / doubles |
| The "On to hole N" toast covered the map hint | The hint hides while a toast shows |
| No signal in the car park = no app | Service worker (adapted from the earlier PWA on `main`): page, course packs and fonts cached on first visit, imagery cached as you see it; Home Screen icon and manifest |

Verification: WebKit iPhone SE / 15 / 15 Pro Max, with and without web fonts — all checks pass,
now including quick score after walking off hole 2, card chips, hole jump from the card, undo,
bag editor, bright display and reopening with no signal. 20/20 web unit tests, 55/55 Swift tests.

### Score after loop 8 (web build)

| # | Category | Weight | Score | Δ |
|---|---|---|---|---|
| 1 | Distance correctness | 20 | 20 | +1 smoothing, no wrong tees off the hole |
| 2 | Glanceability | 15 | 15 | — |
| 3 | One-handed ergonomics | 10 | 10 | +1 one-tap scoring, undo |
| 4 | Zero-tap flow | 10 | 10 | — |
| 5 | Offline & resilience | 10 | 9 | +2 opens with no signal |
| 6 | Accessibility | 10 | 9 | +1 bright display in sun |
| 7 | Battery & performance | 5 | 5 | +1 screen-on toggle |
| 8 | Architecture & tests | 10 | 10 | — |
| 9 | Platform API correctness | 10 | 10 | — |
| | **Total** | **100** | **98** | +6 |

Still open: elevation ("plays like"); imagery for holes you haven't viewed yet isn't cached
ahead of time; the new web features (quick score, club tips, spare-green prompt) in the iOS app.
