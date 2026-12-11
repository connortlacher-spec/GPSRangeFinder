# Web app review loops

Rubric: PLAN.md §7, with category 9 read as "web/iOS Safari correctness" for this build. Checked with Playwright on iPhone SE and iPhone 13 profiles with simulated GPS; satellite tiles and Overpass are blocked in the build sandbox, so those were verified by code review only.

## Loop 1: first build
| Review item | Category | Fix |
|---|---|---|
| Map didn't turn the hole to play up the screen (bearing sign) | 2 | `setBearing(-bearing)`; verified on all 8 mapped Azario holes: green straight above the player |
| Player dot framed under the card | 2 | Frame after the card renders; zoom fits player→green inside the visible strip |
| GPS badge stuck on "GPS…" until the next fix | 5 | Badge refreshed on every render |
| "Hole 1" and par wrapped onto 2 lines | 2 | Single line, dropped stroke index from the bar |
| Map attribution hidden under the card | 9 | Moved above the card, shortened |
| Hazard chips "40/54" unclear | 2 | "Bunker L **40** · carry **54**" |

## Loop 2
| Review item | Category | Fix |
|---|---|---|
| Card grew when a target was set, pushing the player dot under it | 3 | Target row replaces the hazard row; fixed card height |
| Long course note banner hid the green on first open | 2 | Note moved to the menu; in-card "Tap the middle of the green" hint covers unmapped holes |
| iPhone SE: hole bar clipped "490 y" | 2 | Smaller hole bar on ≤360 px |
| Verified offline: app reload with network off still opens a course and shows distances | 5 | — |

## Loop 3
| Review item | Category | Fix |
|---|---|---|
| Numbers flick ±1 y every second while standing still | 1 | Fixes inside the accuracy circle are blended (steady number); real movement passes straight through |
| GPS kept running in the background | 7 | Location watch stops when the app is hidden, restarts on return |
| Nearest course not obvious | 4 | Course you're standing at is outlined and marked "You're here"; an unfinished round reopens on launch |
| VoiceOver read the center number on every fix | 6 | Removed live region; distances still have a full spoken label |

## Score
| # | Category | Weight | L1 | L3 |
|---|---|---|---|---|
| 1 | Distance correctness | 20 | 18 | 19 |
| 2 | Glanceability | 15 | 10 | 13 |
| 3 | One-handed ergonomics | 10 | 8 | 9 |
| 4 | Zero-tap flow | 10 | 7 | 9 |
| 5 | Offline & resilience | 10 | 8 | 9 |
| 6 | Accessibility | 10 | 6 | 7 |
| 7 | Battery & performance | 5 | 3 | 4 |
| 8 | Architecture & tests | 10 | 9 | 9 |
| 9 | Web / iOS Safari correctness | 10 | 7 | 8 |
| | **Total** | **100** | **76** | **87** |

Plateau: the remaining points need a real iPhone on a course.

### Deferred
| Item | Why |
|---|---|
| Check satellite framing, sunlight readability and wake lock on a real iPhone | Needs the device; Safari supports Screen Wake Lock from iOS 16.4 |
| Haptics | iOS Safari has no vibration API |
| Dynamic Type | Web apps don't receive the iOS text size setting |
| Name search for courses beyond 25 km | Overpass is slow for global name search; "near me" covers on-course use |
