# Range Finder: iPhone web app

A golf GPS range finder that runs in Safari and installs to the iPhone home screen. No App Store, no Xcode.

## Install on iPhone
1. Open the app's link in **Safari** (not Chrome: only Safari can add web apps to the home screen with full features).
2. Tap **Share** → **Add to Home Screen** → **Add**.
3. Open **Range Finder** from the home screen and tap **Allow** when it asks for your location.
   If you tapped Don't Allow: Settings › Privacy & Security › Location Services › Safari Websites › While Using the App, with Precise Location on.
4. Before a round, with good signal: open your course, tap **•••** → **Save course map for no-signal play**.

## On the course
| You want to… | Do this |
|---|---|
| Front / center / back | Open the course. The big number is the center; back above front on the right |
| Distance to any spot (layup) | Tap the map. Drag the yellow ring to adjust. ✕ clears it |
| Hazards | Chips under the numbers: distance to reach / to carry each bunker or water ahead |
| Measure a drive | **Mark shot** before you hit, walk to the ball, tap it again |
| Change hole | Automatic when you stand on the next tee. Or swipe the card, ‹ ›, or tap "Hole N" |
| Hole has no green yet | Tap the middle of the green → **Set as green**. Snaps to the mapped outline when there is one; saved on the phone |
| Wrong green | **•••** → Change this hole's green |
| Score | **Score**: big − / + (first tap of + enters par) |
| Try it at home | Add `?demo` to the link for a simulated walk on Esplanade at Azario |

## How it's built
- `index.html`, `app.css`, `app.js`: the app. Satellite map via Leaflet + leaflet-rotate (vendored in `vendor/`), Esri World Imagery tiles. The map turns so the hole plays up the screen.
- `geo.js`: pure distance math and course parsing (ported from the native app's Core): haversine, front/center/back along the line of play, hazard reach/carry, auto hole advance, OpenStreetMap parsing. Tests: `node --test web/tests/*.test.js`.
- `courses/`: bundled course packs (same format as the native app). Other courses download from OpenStreetMap (Overpass API) with **Find courses near me** and are kept on the phone.
- `sw.js`: service worker. The app works offline; satellite tiles are cached as you see them or when you save a course.
- Deployed to GitHub Pages by `.github/workflows/pages.yml` on every push to `main` that touches `web/`.

## Why not a Claude artifact
Artifacts run in a sandboxed frame that blocks location, outside map tiles and network requests, so GPS distances can't work there. A normal HTTPS page has all three.
