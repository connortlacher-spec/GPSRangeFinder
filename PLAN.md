# GPS Range Finder — Product & Build Plan

## 1. What golfers actually need (the problem)

Apps like 18Birdies, Golfshot and The Grint win on a handful of moments, not on feature count:

| Moment on the course | What the golfer needs | Time budget |
|---|---|---|
| Walking to the ball | "How far to the middle of the green?" | < 2 seconds, one hand, glove on |
| Standing over an approach | Front / Center / Back, maybe a hazard carry | One glance |
| Laying up on a par 5 | "If I hit it to *there*, what's left?" | One drag |
| After a good drive | "How far did that go?" | One tap before, one glance after |
| Between holes | Next hole loads by itself | Zero taps |

Everything in this plan is judged against that table. If a feature costs taps during the round, it loses.

## 2. Usability principles (iPhone-specific)

1. **Glanceable first.** The center-of-green number is the biggest thing on screen (~96pt, monospaced digits, heavy weight). Front/back are secondary but still large.
2. **Thumb zone.** All in-round controls live in the bottom third of the screen. Nothing important in the top corners (unreachable one-handed on Pro Max).
3. **Sunlight readable.** Dark UI chrome with white/yellow numerals over satellite imagery; numbers sit on solid "glass" cards, never directly on the map.
4. **Zero-tap hole changes.** Auto-advance when the player is on the next tee or has walked well past the current green; swipe left/right or tap the arrows to override.
5. **Big hit targets.** Minimum 44pt; primary buttons 60pt+. Works with a glove.
6. **Screen stays awake** during a round (idle timer disabled), restored afterwards.
7. **Haptics confirm actions** (hole change, shot marked) so the golfer doesn't need to look.
8. **Honest accuracy.** A small GPS accuracy badge (±m) turns amber/red when the fix is poor, so a bad number is never silently trusted.
9. **Works offline.** Course data is cached on disk after the first download; cell service on courses is unreliable.
10. **Battery aware.** Best-accuracy GPS only while a round is active; stopped when the round ends.

## 3. Feature scope

### v1 (this build)
- **Course discovery**: find golf courses near the user (OpenStreetMap via Overpass API), sorted by distance, plus search by name.
- **Course model**: holes (tee → green line), greens (polygons), bunkers, water hazards, built from OSM `golf=*` tags.
- **Hole view**: satellite map rotated so the hole plays "up" the screen (tee at bottom, green at top).
- **Front / Center / Back** distances computed from the green polygon *along the player's line to the green* (front = nearest edge crossing, back = farthest), not just nearest/farthest vertex.
- **Target / layup**: drag a crosshair on the map → shows *you → target* and *target → green center*, with a line drawn on the map.
- **Hazards list**: per-hole bunker/water "reach" and "carry" distances, only hazards ahead of the player.
- **Shot tracking**: "Mark" button pins the ball position; the live distance from that mark is shown as you walk ("last shot: 247 y").
- **Auto hole advance** with manual override (swipe / arrows / hole picker).
- **Manual green fallback**: if a course's hole has no OSM green, long-press the map to set the green center; saved per course/hole.
- **Scorecard**: strokes and putts per hole, running total vs par.
- **Settings**: yards/meters, auto-advance on/off, keep screen awake.
- **Offline cache** of downloaded courses.

### Later (explicitly out of v1)
- Apple Watch companion (WatchConnectivity) and Live Activity / Dynamic Island distances
- Plays-like distance (elevation + wind)
- Club recommendations from shot history, stats, handicap
- Social / leaderboards, cloud sync

## 4. Architecture

**Native SwiftUI, iOS 17+.** Chosen over a web/PWA because a rangefinder lives or dies on GPS quality, background behavior, keeping the screen on, haptics and MapKit satellite imagery — all first-class natively. A future Watch app also requires native.

```
GPSRangeFinder/                 ← Xcode app target (synchronized folder)
  App/        GPSRangeFinderApp, AppState (round lifecycle, settings)
  Core/       Pure Swift, no Apple-only frameworks → unit-tested on Linux via SwiftPM
              Geo.swift          haversine distance, bearing, destination point, projections
              Green.swift        front/center/back along line of play, polygon centroid
              Course.swift       Course / Hole / Hazard models (Codable)
              OSMParser.swift    Overpass JSON → Course
              HoleTracker.swift  auto-advance logic
              Units.swift        yards/meters formatting
              Scorecard.swift
  Services/   LocationService (CoreLocation), CourseService (Overpass + disk cache)
  Views/      CourseListView, RoundView, HoleMapView, DistanceCard, TargetOverlay,
              HazardsSheet, ScorecardView, SettingsView
Tests/RangeFinderCoreTests/     ← SwiftPM tests for Core (runs anywhere Swift runs)
Package.swift                   ← exposes Core as `RangeFinderCore` for `swift test`
GPSRangeFinder.xcodeproj        ← open in Xcode 16+, build & run
```

Key decision: **all distance math and course parsing lives in `Core/` with no CoreLocation/MapKit imports**, so the parts that must be correct are covered by fast unit tests, and UI code stays thin.

### Data source: OpenStreetMap
- Overpass query around the selected course for `golf=hole|green|tee|bunker|fairway`, `natural=water`, `golf=water_hazard|lateral_water_hazard`.
- `golf=hole` ways give the hole number (`ref`), `par`, and the tee→green line. Greens are matched to holes by proximity to the hole line's last point.
- Coverage is good for many courses and improving; the manual green fallback covers the rest.

### Distance math
- Haversine on WGS-84 mean radius (sub-0.1% error at golf distances — far below GPS error).
- Front/back: cast the ray from the player through the green centroid, intersect with the green polygon in a local equirectangular projection (meters), take nearest/farthest intersections.

## 5. Execution plan

1. Core models + geo math + tests
2. OSM parser + green matching + tests
3. Hole tracker (auto-advance) + scorecard + tests
4. Location & course services (Overpass + cache)
5. SwiftUI screens: course list → round (map + distance card + target + hazards) → scorecard → settings
6. Xcode project, Info.plist location strings, README with run instructions
7. Verify: `swift test` on Core; review UI code for iOS API correctness

## 6. Success criteria
- From app launch to seeing a center-green number at a mapped course: ≤ 2 taps (tap course → Start Round).
- Center distance visible without scrolling on iPhone SE (smallest supported screen).
- Core test suite passes.

## 7. Execution loops & scoring rubric

Each phase runs as a loop: **build → score against the rubric → list review items → fix the highest-value items → re-score**, until a phase scores ≥ 90 or the remaining items are explicitly deferred. Every iteration is logged in `REVIEW.md` (score per category, review items found, what was fixed).

| # | Category | Weight | What earns full marks |
|---|---|---|---|
| 1 | Distance correctness | 20 | Core math unit-tested incl. edge cases (on/behind green, concave greens, antimeridian-safe bearings, missing data); all tests pass |
| 2 | Glanceability | 15 | Center number dominant, F/C/B readable in sunlight, no clutter over the numbers, fits iPhone SE |
| 3 | One-handed ergonomics | 10 | All in-round controls in bottom third, ≥44pt targets (primary ≥60pt), swipe between holes |
| 4 | Zero-tap flow | 10 | Course auto-suggested by GPS, ≤2 taps to first number, auto hole-advance, screen stays awake |
| 5 | Offline & resilience | 10 | Cached courses, clear states for no GPS / denied permission / poor accuracy / no data / network failure, manual green fallback |
| 6 | Accessibility | 10 | VoiceOver labels on distances & controls, Dynamic Type safe, color never the only signal, haptics |
| 7 | Battery & performance | 5 | GPS only active in-round, sensible distance filter, no per-frame heavy work |
| 8 | Architecture & tests | 10 | Pure Core separated from UI, Codable models, test coverage of parser/tracker/scorecard |
| 9 | iOS API correctness / buildability | 10 | Valid Xcode project, Info.plist privacy strings, current SwiftUI/MapKit APIs (iOS 17), no force-unwrap crashes |
