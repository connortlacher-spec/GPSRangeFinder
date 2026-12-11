# GPS Range Finder (iPhone)

A SwiftUI golf GPS rangefinder in the spirit of 18Birdies: front / center / back distances,
tap-to-measure layups, hazards, shot tracking, auto hole-advance and a scorecard — designed for
one-handed, glanceable use on the course. See [PLAN.md](PLAN.md) for the product plan and
[REVIEW.md](REVIEW.md) for the scored review loops.

## Run it on your iPhone

Requirements: a Mac with **Xcode 16 or later**, an iPhone on **iOS 17+**.

1. Open `GPSRangeFinder.xcodeproj` in Xcode.
2. Select the **GPSRangeFinder** target → *Signing & Capabilities* → choose your Team
   (a free Apple ID works for personal devices). Change the bundle identifier if Xcode asks
   (`com.example.gpsrangefinder` → something unique).
3. Plug in your iPhone (or pick a simulator), press **Run**.
4. Allow location when asked.

In the simulator, use *Features → Location → Custom Location…* and enter a coordinate on a
golf course to try it out.

## How to use it on the course

| You want to… | Do this |
|---|---|
| Start a round | Open the app at the course → tap **Play** on "You're at …" → **Start Round** |
| Front / center / back | It's the big card at the bottom. Back is on top, front below — like the green |
| Distance to any spot (layup) | Tap the spot on the map. You get *you → target* and *target → green* |
| Hazard carry | Shown in the card when relevant; **Hazards** lists every bunker/water ahead |
| Measure a drive | **Mark Shot** before you hit, walk to the ball, tap **Ball Here** |
| Change hole | Automatic when you reach the next tee. Or swipe the card, or use ‹ › |
| Hole has no green yet | Tap the green on the map → **Set as Green**. Mapped greens are outlined, and a tap snaps to the real outline (saved on device) |
| Wrong green | Round menu (•••) → **Change This Hole's Green** |
| Course not mapped at all | **Play with Tap-to-Measure** — measure anything on the satellite map |
| Score | **Score** button: big +/− (first tap enters par) |

## Project layout

```
GPSRangeFinder/
  App/        App entry, AppState (round lifecycle, settings, persistence)
  Core/       Pure Swift: geo math, green F/C/B, hazards, OSM parsing, hole tracking, scoring
  Services/   LocationService (CoreLocation), CourseService (Overpass API + offline cache)
  Views/      Course list, round screen, map, distance card, scorecard, hazards, settings
Tests/RangeFinderCoreTests/   Unit tests for Core (41 tests)
Package.swift                 Exposes Core as a Swift package so tests run with `swift test`
```

Run the Core tests on any Mac or Linux machine with Swift 5.9+:

```bash
swift test
```

CI (`.github/workflows/ci.yml`) runs the tests on Linux and builds the iOS app with Xcode on macOS.

## Course data

Course geometry (holes, greens, bunkers, water) comes from
[OpenStreetMap](https://www.openstreetmap.org/) via the Overpass API —
© OpenStreetMap contributors, ODbL. Coverage varies by course; anyone can improve a course's
mapping on OpenStreetMap, and the app's "Set as Green" fills gaps locally.

### Trial courses (bundled)

| Course | Pre-mapped | Set up in-round |
|---|---|---|
| Esplanade at Azario, Lakewood Ranch FL | Holes 1, 2, 9, 13–16, 18 (+ all 18 greens and 92 hazards) | Holes 3–8, 10–12, 17: tap the outlined green once |
| Calusa Country Club, Lakewood Ranch FL | Scorecard (par, stroke index) | All holes — not yet on OpenStreetMap |

The first **Mark Shot** on a hole records its tee, so after one round the course is fully set up.
Regenerate the packs with `python3 tools/make_course_pack.py` (config: `tools/trial_courses.json`).
