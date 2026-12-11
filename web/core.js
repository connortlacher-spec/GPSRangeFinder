// Rangefinder core — a JavaScript port of GPSRangeFinder/Core (Swift). Pure functions, no DOM.
// Points are {latitude, longitude}; local vectors are {x: east m, y: north m}.
(function (root) {
  'use strict';
  const R = 6371008.8;
  const YD = 0.9144;
  const rad = d => d * Math.PI / 180;
  const deg = r => r * 180 / Math.PI;
  const norm = d => ((d % 360) + 360) % 360;

  function distance(a, b) {
    const dLat = rad(b.latitude - a.latitude), dLon = rad(b.longitude - a.longitude);
    const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.latitude)) * Math.cos(rad(b.latitude)) * Math.sin(dLon / 2) ** 2;
    return 2 * R * Math.atan2(Math.sqrt(h), Math.sqrt(Math.max(0, 1 - h)));
  }

  function bearing(a, b) {
    const l1 = rad(a.latitude), l2 = rad(b.latitude), dLon = rad(b.longitude - a.longitude);
    const y = Math.sin(dLon) * Math.cos(l2);
    const x = Math.cos(l1) * Math.sin(l2) - Math.sin(l1) * Math.cos(l2) * Math.cos(dLon);
    return norm(deg(Math.atan2(y, x)));
  }

  function destination(o, brg, m) {
    const d = m / R, t = rad(brg), p1 = rad(o.latitude), l1 = rad(o.longitude);
    const p2 = Math.asin(Math.sin(p1) * Math.cos(d) + Math.cos(p1) * Math.sin(d) * Math.cos(t));
    const l2 = l1 + Math.atan2(Math.sin(t) * Math.sin(d) * Math.cos(p1), Math.cos(d) - Math.sin(p1) * Math.sin(p2));
    return { latitude: deg(p2), longitude: ((deg(l2) + 540) % 360) - 180 };
  }

  // Equirectangular projection around an origin; centimetre-accurate over a golf hole.
  function projection(origin) {
    const mLat = rad(1) * R, mLon = rad(1) * R * Math.cos(rad(origin.latitude));
    const wrap = d => (d > 180 ? d - 360 : d < -180 ? d + 360 : d);
    return {
      fwd: p => ({ x: wrap(p.longitude - origin.longitude) * mLon, y: (p.latitude - origin.latitude) * mLat }),
      inv: v => ({ latitude: origin.latitude + v.y / mLat, longitude: wrap(origin.longitude + v.x / mLon) }),
    };
  }

  const sub = (a, b) => ({ x: a.x - b.x, y: a.y - b.y });
  const dot = (a, b) => a.x * b.x + a.y * b.y;
  const cross = (a, b) => a.x * b.y - a.y * b.x;
  const len = a => Math.hypot(a.x, a.y);

  function openRing(r) {
    if (r.length > 1) {
      const a = r[0], b = r[r.length - 1];
      if (a.latitude === b.latitude && a.longitude === b.longitude) return r.slice(0, -1);
    }
    return r;
  }

  function mean(points) {
    if (!points.length) return null;
    const P = projection(points[0]);
    let x = 0, y = 0;
    for (const p of points) { const v = P.fwd(p); x += v.x; y += v.y; }
    return P.inv({ x: x / points.length, y: y / points.length });
  }

  function centroid(ring) {
    const pts = openRing(ring);
    if (pts.length < 3) return null;
    const P = projection(pts[0]);
    const v = pts.map(P.fwd);
    let a = 0, cx = 0, cy = 0;
    for (let i = 0; i < v.length; i++) {
      const p = v[i], q = v[(i + 1) % v.length], c = cross(p, q);
      a += c; cx += (p.x + q.x) * c; cy += (p.y + q.y) * c;
    }
    if (Math.abs(a) < 1e-6) return null;
    a *= 0.5;
    return P.inv({ x: cx / (6 * a), y: cy / (6 * a) });
  }

  function contains(ring, p) {
    const pts = openRing(ring || []);
    if (pts.length < 3) return false;
    const P = projection(p);
    const v = pts.map(P.fwd);
    let inside = false;
    for (let i = 0, j = v.length - 1; i < v.length; j = i++) {
      const a = v[i], b = v[j];
      if ((a.y > 0) !== (b.y > 0) && 0 < (b.x - a.x) * (0 - a.y) / (b.y - a.y) + a.x) inside = !inside;
    }
    return inside;
  }

  // Middle of the widest interior span through `near` — for concave greens whose centroid is outside.
  function interiorPoint(ring, near) {
    const pts = openRing(ring);
    if (pts.length < 3) return null;
    const P = projection(near);
    const v = pts.map(P.fwd);
    const xs = [];
    for (let i = 0; i < v.length; i++) {
      const a = v[i], b = v[(i + 1) % v.length];
      if ((a.y > 0) !== (b.y > 0)) xs.push(a.x + (0 - a.y) * (b.x - a.x) / (b.y - a.y));
    }
    xs.sort((a, b) => a - b);
    let best = null;
    for (let i = 0; i + 1 < xs.length; i += 2) {
      const w = xs[i + 1] - xs[i], mid = (xs[i] + xs[i + 1]) / 2;
      if (!best || w > best.w + 0.01 || (Math.abs(w - best.w) <= 0.01 && Math.abs(mid) < Math.abs(best.mid))) best = { w, mid };
    }
    return best ? P.inv({ x: best.mid, y: 0 }) : null;
  }

  function makeGreen(outline, id) {
    const c = centroid(outline) || mean(outline);
    const center = contains(outline, c) ? c : (interiorPoint(outline, c) || c);
    return { id: id || null, outline, center };
  }

  const ASSUMED_DEPTH = 27;

  function raySegment(dir, a, b) {
    const s = sub(b, a), den = cross(dir, s);
    if (Math.abs(den) < 1e-9) return null;
    const t = cross(a, s) / den, u = cross(a, dir) / den;
    return u >= 0 && u <= 1 ? t : null;
  }

  // Front / center / back along the player's line to the green center (meters).
  function greenDistances(player, green) {
    const center = distance(player, green.center);
    const ring = openRing(green.outline || []);
    if (ring.length < 3) {
      return { front: Math.max(0, center - ASSUMED_DEPTH / 2), center, back: center + ASSUMED_DEPTH / 2, measured: false };
    }
    const P = projection(player);
    const c = P.fwd(green.center);
    const dir = len(c) > 0.5 ? { x: c.x / len(c), y: c.y / len(c) } : { x: 0, y: 1 };
    const v = ring.map(P.fwd);
    const hits = [];
    for (let i = 0; i < v.length; i++) {
      const t = raySegment(dir, v[i], v[(i + 1) % v.length]);
      if (t !== null) hits.push(t);
    }
    const ahead = hits.filter(t => t >= 0);
    if (contains(ring, player)) {
      return { front: 0, center, back: Math.max(ahead.length ? Math.max(...ahead) : center, center), measured: true };
    }
    if (ahead.length >= 2 && Math.max(...ahead) > Math.min(...ahead)) {
      return { front: Math.min(...ahead), center, back: Math.max(...ahead), measured: true };
    }
    const along = v.map(p => dot(p, dir));
    const front = Math.max(0, Math.min(...along));
    return { front, center, back: Math.max(front, Math.max(...along)), measured: true };
  }

  // Hazards ahead of the player near the line toward `target`, sorted by reach (meters).
  function hazardDistances(player, target, hazards, corridor = 45) {
    const P = projection(player);
    const t = P.fwd(target), td = len(t);
    if (td <= 1) return [];
    const dir = { x: t.x / td, y: t.y / td }, nrm = { x: dir.y, y: -dir.x };
    const out = [];
    for (const hz of hazards) {
      const pts = openRing(hz.outline).map(P.fwd);
      if (!pts.length) continue;
      const along = pts.map(p => dot(p, dir)), lat = pts.map(p => dot(p, nrm));
      const minA = Math.min(...along), maxA = Math.max(...along), minL = Math.min(...lat), maxL = Math.max(...lat);
      if (maxA <= 0 || minA >= td + 20) continue;
      const straddles = minL <= 0 && maxL >= 0;
      const gap = straddles ? 0 : Math.min(Math.abs(minL), Math.abs(maxL));
      if (gap > corridor) continue;
      out.push({ hazard: hz, reach: Math.max(0, minA), carry: maxA, side: straddles ? 'C' : maxL < 0 ? 'L' : 'R' });
    }
    return out.sort((a, b) => a.reach - b.reach);
  }

  function distToPolyline(p, line) {
    if (!line.length) return Infinity;
    if (line.length === 1) return len(sub(p, line[0]));
    let best = Infinity;
    for (let i = 0; i + 1 < line.length; i++) {
      const a = line[i], ab = sub(line[i + 1], a), l2 = dot(ab, ab);
      const t = l2 > 0 ? Math.max(0, Math.min(1, dot(sub(p, a), ab) / l2)) : 0;
      best = Math.min(best, len(sub(p, { x: a.x + ab.x * t, y: a.y + ab.y * t })));
    }
    return best;
  }

  // Same rule as the iOS app: within 55 m of the line of play or 40 m of the green.
  function hazardIsNear(hz, line, green) {
    const c = centroid(hz.outline) || mean(hz.outline);
    if (!c) return false;
    const P = projection(c);
    const L = line.map(P.fwd);
    for (const p of openRing(hz.outline).concat([c])) {
      if (distToPolyline(P.fwd(p), L) <= 55) return true;
      if (green && distance(p, green.center) <= 40) return true;
    }
    return false;
  }

  // ---- Course model -------------------------------------------------------------------------

  // Builds a playable course from a course pack (see tools/make_course_pack.py).
  function courseFromPack(pack) {
    const greens = Object.fromEntries(pack.greens.map(g => [g.id, makeGreen(g.outline, g.id)]));
    const used = new Set();
    const holes = pack.holes.slice().sort((a, b) => a.number - b.number).map(h => {
      const hole = { number: h.number, par: h.par ?? null, handicap: h.handicap ?? null, yards: h.yards || null,
                     teeBoxes: h.teeBoxes || [], green: null, path: [], hazards: [] };
      if (h.green && greens[h.green]) { hole.green = greens[h.green]; used.add(h.green); }
      return hole;
    });
    const course = {
      id: pack.id, name: pack.name, center: pack.center, note: pack.note || '', teeNames: pack.teeNames || [],
      attribution: pack.attribution || '', holes,
      spareGreens: pack.greens.filter(g => !used.has(g.id)).map(g => greens[g.id]),
      hazardPool: pack.hazards || [], fairways: pack.fairways || [], teeAreas: pack.teeAreas || [],
    };
    holes.forEach(h => rebuild(course, h));
    return course;
  }

  function rebuild(course, hole) {
    const g = hole.green;
    if (!g) { hole.path = []; hole.hazards = []; return; }
    if (hole.teeBoxes.length) {
      const back = hole.teeBoxes.reduce((a, b) => (distance(a, g.center) >= distance(b, g.center) ? a : b));
      hole.path = [back, g.center];
    } else hole.path = [];
    const line = hole.path.length ? hole.path : [g.center];
    hole.hazards = course.hazardPool.filter(hz => hazardIsNear(hz, line, g));
  }

  const holeOf = (course, n) => course.holes.find(h => h.number === n) || null;
  const teeOf = h => (h.path.length >= 2 ? h.path[0] : h.teeBoxes[0] || null);
  const lengthOf = h => (h.path.length >= 2 ? distance(h.path[0], h.path[1]) : null);
  const bearingOf = h => {
    const t = teeOf(h);
    return t && h.green && distance(t, h.green.center) > 1 ? bearing(t, h.green.center) : null;
  };

  const SNAP = 20;
  function outlineDistance(p, g) {
    const r = openRing(g.outline);
    if (r.length < 2) return distance(p, g.center);
    const P = projection(p);
    return distToPolyline({ x: 0, y: 0 }, r.concat([r[0]]).map(P.fwd));
  }

  // Tap → green: snaps to a mapped outline within 20 m, else a center-only green.
  function assignGreen(course, number, tap) {
    const hole = holeOf(course, number);
    if (!hole) return null;
    const others = course.holes.filter(h => h !== hole && h.green && h.green.outline.length).map(h => h.green);
    let best = null, bestD = Infinity;
    for (const g of course.spareGreens.concat(others)) {
      const d = contains(g.outline, tap) ? 0 : outlineDistance(tap, g);
      if (d <= SNAP && d < bestD) { best = g; bestD = d; }
    }
    const green = best || { id: null, outline: [], center: tap };
    const old = hole.green;
    if (old && old.id && old.id !== green.id) course.spareGreens.push(old);
    if (green.id) course.spareGreens = course.spareGreens.filter(g => g.id !== green.id);
    hole.green = green;
    rebuild(course, hole);
    return green;
  }

  function clearGreen(course, number) {
    const hole = holeOf(course, number);
    if (!hole || !hole.green) return;
    if (hole.green.id) course.spareGreens.push(hole.green);
    hole.green = null;
    rebuild(course, hole);
  }

  // First shot on a hole with no tee records the tee (ignored on/next to the green).
  function recordTee(course, number, p) {
    const hole = holeOf(course, number);
    if (!hole || hole.teeBoxes.length) return false;
    if (hole.green && distance(p, hole.green.center) < 60) return false;
    // Nor one marked away from the hole (in the car park, at home): a tee is within 650 m of its green,
    // and a hole with no green yet must at least be on the course.
    if (hole.green && distance(p, hole.green.center) > 650) return false;
    if (!hole.green) {
      const greens = course.spareGreens.concat(course.holes.map(h => h.green).filter(Boolean));
      if (!greens.some(g => distance(p, g.center) <= 700)) return false;
    }
    hole.teeBoxes = [p];
    rebuild(course, hole);
    return true;
  }

  // The golfer's own setup, to save between visits and re-apply to a fresh pack.
  function exportSetup(course, pack) {
    const packed = Object.fromEntries(pack.holes.map(h => [h.number, h]));
    const holes = {};
    for (const h of course.holes) {
      const p = packed[h.number] || {};
      const greenChanged = (h.green && h.green.id) !== (p.green || null) || (h.green && !h.green.id);
      const teeAdded = !(p.teeBoxes && p.teeBoxes.length) && h.teeBoxes.length;
      if (greenChanged || teeAdded) {
        holes[h.number] = {
          green: h.green ? (h.green.id ? { id: h.green.id } : { center: h.green.center }) : null,
          tee: teeAdded ? h.teeBoxes[0] : null,
        };
      }
    }
    return { course: course.id, holes };
  }

  function applySetup(course, setup) {
    if (!setup || setup.course !== course.id) return;
    for (const [n, s] of Object.entries(setup.holes || {})) {
      const num = +n, hole = holeOf(course, num);
      if (!hole) continue;
      if (s.tee && !hole.teeBoxes.length) hole.teeBoxes = [s.tee];
      if (s.green === null) clearGreen(course, num);
      else if (s.green && s.green.id) {
        const g = course.spareGreens.concat(course.holes.map(h => h.green).filter(Boolean)).find(x => x.id === s.green.id);
        if (g) assignGreen(course, num, g.center);
      } else if (s.green && s.green.center) assignGreen(course, num, s.green.center);
      rebuild(course, hole);
    }
  }

  // ---- Hole tracking (auto-advance) ---------------------------------------------------------

  // Moves to hole N+1 once either rule has held for 6 s (same rules as HoleTracker.swift):
  //  - next tee: within 35 m of one of hole N+1's tees, and not on/next to green N;
  //  - left the green: has stood on green N, and is now 60 m or more from it
  //    (for holes whose next tee isn't known yet).
  function tracker() {
    let cand = null, since = 0, pausedUntil = 0, visited = null;
    return {
      manual(now) { pausedUntil = now + 120000; cand = null; visited = null; },
      update(player, current, course, now) {
        if (now < pausedUntil) return null;
        const i = course.holes.findIndex(h => h.number === current);
        if (i < 0 || i + 1 >= course.holes.length) { cand = null; return null; }
        const cur = course.holes[i], next = course.holes[i + 1];
        let beside = false, left = false;
        if (cur.green) {
          const d = distance(player, cur.green.center), inside = contains(cur.green.outline, player);
          beside = inside || d <= 22;
          if (inside || d <= 25) visited = current;
          left = visited === current && !inside && d >= 60;
        }
        const tees = next.teeBoxes.length ? next.teeBoxes : (teeOf(next) ? [teeOf(next)] : []);
        const atTee = !beside && tees.some(t => distance(player, t) <= 35);
        if (!atTee && !left) { cand = null; return null; }
        if (cand !== next.number) { cand = next.number; since = now; return null; }
        if (now - since >= 6000) { cand = null; visited = null; return next.number; }
        return null;
      },
    };
  }

  function initialHole(player, course) {
    const first = course.holes[0] ? course.holes[0].number : 1;
    if (!player) return first;
    let best = null;
    for (const h of course.holes) for (const t of h.teeBoxes) {
      const d = distance(player, t);
      if (d <= 60 && (!best || d < best.d)) best = { n: h.number, d };
    }
    if (best) return best.n;
    const P = projection(player);
    for (const h of course.holes) if (h.path.length >= 2) {
      const d = distToPolyline({ x: 0, y: 0 }, h.path.map(P.fwd));
      if (d <= 80 && (!best || d < best.d)) best = { n: h.number, d };
    }
    return best ? best.n : first;
  }

  // ---------- caddie helpers ----------
  // Typical amateur carry distances, yards. The golfer edits these in the app.
  const DEFAULT_BAG = [
    ['Driver', 230], ['3 wood', 210], ['5 wood', 195], ['4 hybrid', 185], ['5 iron', 175], ['6 iron', 165],
    ['7 iron', 155], ['8 iron', 145], ['9 iron', 135], ['PW', 125], ['GW', 110], ['SW', 90], ['LW', 70],
  ].map(([name, yd]) => ({ name, yd }));

  // The club that carries at least this far (with a little slack), or null when nothing sensible fits.
  function clubFor(meters, bag) {
    const yd = meters / YD, clubs = (bag || []).filter(c => c.yd > 0).sort((a, b) => a.yd - b.yd);
    if (!clubs.length || !isFinite(yd)) return null;
    if (yd < clubs[0].yd * 0.6) return null;                 // a chip or a putt: no club tip
    if (yd > clubs.at(-1).yd + 15) return null;              // out of reach: lay up
    return (clubs.find(c => c.yd >= yd - 4) || clubs.at(-1)).name;
  }

  // Steady GPS: blend a fix into the last position when it lies inside the noise; jump when you really moved.
  function smoothFix(prev, fix, now) {
    if (!prev || prev.acc === 0 || now - (prev.ts || 0) > 10000) return fix;
    const d = distance(prev, fix), gate = Math.max(fix.acc || 0, 5);
    if (d > gate) return fix;
    const k = Math.min(0.9, Math.max(0.25, d / gate));       // farther inside the gate = trust the new fix more
    return { ...fix, latitude: prev.latitude + (fix.latitude - prev.latitude) * k, longitude: prev.longitude + (fix.longitude - prev.longitude) * k };
  }

  // Totals for the scorecard and the end-of-round summary.
  function roundStats(course, scores) {
    const r = { holes: 0, strokes: 0, par: 0, putts: 0, birdies: 0, pars: 0, bogeys: 0, doubles: 0, complete: false };
    for (const h of course.holes) {
      const s = scores[h.number];
      if (!s || !s.strokes) continue;
      r.holes++; r.strokes += s.strokes; r.par += h.par || 0; r.putts += s.putts || 0;
      const d = s.strokes - (h.par || s.strokes);
      if (d < 0) r.birdies++; else if (d === 0) r.pars++; else if (d === 1) r.bogeys++; else r.doubles++;
    }
    r.toPar = r.strokes - r.par;
    r.complete = r.holes === course.holes.length;
    return r;
  }
  const toParText = n => (n === 0 ? 'E' : n > 0 ? '+' + n : String(n));
  const scoreName = (strokes, par) => {
    const d = strokes - par;
    return d <= -3 ? 'Albatross' : d === -2 ? 'Eagle' : d === -1 ? 'Birdie' : d === 0 ? 'Par' : d === 1 ? 'Bogey' : d === 2 ? 'Double' : d === 3 ? 'Triple' : '+' + d;
  };

  const fmt = (m, unit) => (m == null || !isFinite(m) || m < 0 ? '—' : String(Math.round(unit === 'm' ? m : m / YD)));

  root.RF = {
    YD, distance, bearing, destination, projection, centroid, contains, interiorPoint, makeGreen,
    greenDistances, hazardDistances, hazardIsNear, courseFromPack, assignGreen, clearGreen, recordTee,
    exportSetup, applySetup, tracker, initialHole, holeOf, teeOf, lengthOf, bearingOf, fmt, mean,
    DEFAULT_BAG, clubFor, smoothFix, roundStats, toParText, scoreName,
  };
})(typeof window !== 'undefined' ? window : globalThis);
