// Pure geometry + course logic. No DOM. Points are [lat, lon] arrays; distances are meters.
// Ported from the native app's Core (Geo.swift, Distances.swift, HoleTracker.swift).
(function (root) {
  'use strict';
  const R = 6371008.8; // WGS-84 mean radius
  const rad = d => d * Math.PI / 180, deg = r => r * 180 / Math.PI;
  const YD = 1.0936133;

  function dist(a, b) {
    const dLat = rad(b[0] - a[0]), dLon = rad(b[1] - a[1]);
    const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a[0])) * Math.cos(rad(b[0])) * Math.sin(dLon / 2) ** 2;
    return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
  }
  // Initial bearing a -> b, degrees clockwise from north, 0..360.
  function bearing(a, b) {
    const p1 = rad(a[0]), p2 = rad(b[0]), dl = rad(b[1] - a[1]);
    const y = Math.sin(dl) * Math.cos(p2);
    const x = Math.cos(p1) * Math.sin(p2) - Math.sin(p1) * Math.cos(p2) * Math.cos(dl);
    return (deg(Math.atan2(y, x)) + 360) % 360;
  }
  function midpoint(a, b) { return [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]; }

  // Local equirectangular projection around an origin: x east, y north, meters.
  function proj(origin) {
    const k = Math.cos(rad(origin[0]));
    return {
      to: p => [rad(p[1] - origin[1]) * R * k, rad(p[0] - origin[0]) * R],
      from: v => [origin[0] + deg(v[1] / R), origin[1] + deg(v[0] / (R * k))]
    };
  }
  const cross = (a, b) => a[0] * b[1] - a[1] * b[0];
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1];

  function openRing(r) {
    if (r && r.length > 1 && r[0][0] === r[r.length - 1][0] && r[0][1] === r[r.length - 1][1]) return r.slice(0, -1);
    return r || [];
  }

  function contains(ring, p) {
    const pts = openRing(ring);
    if (pts.length < 3) return false;
    const v = pts.map(proj(p).to);
    let inside = false;
    for (let i = 0, j = v.length - 1; i < v.length; j = i++) {
      const a = v[i], b = v[j];
      if ((a[1] > 0) !== (b[1] > 0) && 0 < (b[0] - a[0]) * (0 - a[1]) / (b[1] - a[1]) + a[0]) inside = !inside;
    }
    return inside;
  }

  function centroid(ring) {
    const pts = openRing(ring);
    if (pts.length < 3) return null;
    const P = proj(pts[0]), v = pts.map(P.to);
    let A = 0, cx = 0, cy = 0;
    for (let i = 0; i < v.length; i++) {
      const a = v[i], b = v[(i + 1) % v.length], c = cross(a, b);
      A += c; cx += (a[0] + b[0]) * c; cy += (a[1] + b[1]) * c;
    }
    if (Math.abs(A) < 1e-6) return null;
    A *= 0.5;
    return P.from([cx / (6 * A), cy / (6 * A)]);
  }

  // Middle of the widest interior span of the east-west line through `near`.
  function interiorPoint(ring, near) {
    const pts = openRing(ring);
    if (pts.length < 3) return null;
    const P = proj(near), v = pts.map(P.to), xs = [];
    for (let i = 0; i < v.length; i++) {
      const a = v[i], b = v[(i + 1) % v.length];
      if ((a[1] > 0) !== (b[1] > 0)) xs.push(a[0] + (0 - a[1]) * (b[0] - a[0]) / (b[1] - a[1]));
    }
    xs.sort((a, b) => a - b);
    let best = null;
    for (let i = 0; i + 1 < xs.length; i += 2) {
      const w = xs[i + 1] - xs[i], mid = (xs[i] + xs[i + 1]) / 2;
      if (!best || w > best.w + 0.01 || (Math.abs(w - best.w) <= 0.01 && Math.abs(mid) < Math.abs(best.mid))) best = { w, mid };
    }
    return best ? P.from([best.mid, 0]) : null;
  }

  // A green's center: area centroid, or an interior point when the centroid falls outside (crescent greens).
  function greenCenter(outline) {
    const c = centroid(outline);
    if (!c) { const p = openRing(outline); return p.length ? p[0] : null; }
    return contains(outline, c) ? c : (interiorPoint(outline, c) || c);
  }

  function raySeg(dir, a, b) {
    const s = [b[0] - a[0], b[1] - a[1]], den = cross(dir, s);
    if (Math.abs(den) < 1e-9) return null;
    const t = cross(a, s) / den, u = cross(a, dir) / den;
    return (u >= 0 && u <= 1) ? t : null;
  }

  const ASSUMED_DEPTH = 27; // ~30 yd when only a center is known

  // Front / center / back along the player's line to the green center.
  // green: { center:[lat,lon], outline?:[[lat,lon]] }
  function greenDistances(player, green) {
    const center = dist(player, green.center);
    const ring = openRing(green.outline);
    if (ring.length < 3) {
      return { front: Math.max(0, center - ASSUMED_DEPTH / 2), center, back: center + ASSUMED_DEPTH / 2, measured: false };
    }
    const P = proj(player), c = P.to(green.center), len = Math.hypot(c[0], c[1]);
    const dir = len > 0.5 ? [c[0] / len, c[1] / len] : [0, 1];
    const v = ring.map(P.to), hits = [];
    for (let i = 0; i < v.length; i++) {
      const t = raySeg(dir, v[i], v[(i + 1) % v.length]);
      if (t !== null) hits.push(t);
    }
    const ahead = hits.filter(t => t >= 0);
    if (contains(ring, player)) {
      const back = ahead.length ? Math.max(...ahead) : center;
      return { front: 0, center, back: Math.max(back, center), measured: true };
    }
    if (ahead.length >= 2) {
      const f = Math.min(...ahead), b = Math.max(...ahead);
      if (b > f) return { front: f, center, back: b, measured: true };
    }
    const along = v.map(p => dot(p, dir));
    const f = Math.max(0, Math.min(...along));
    return { front: f, center, back: Math.max(f, Math.max(...along)), measured: true };
  }

  // Hazards ahead of the player near the line toward `target`, sorted by reach.
  // Returns [{hazard, reach, carry, side:'L'|'C'|'R'}]
  function hazardsAhead(player, target, hazards, corridor = 40) {
    const P = proj(player), t = P.to(target), td = Math.hypot(t[0], t[1]);
    if (td < 1) return [];
    const dir = [t[0] / td, t[1] / td], normal = [dir[1], -dir[0]]; // normal points right
    const out = [];
    for (const hz of hazards || []) {
      const pts = openRing(hz.outline).map(P.to);
      if (!pts.length) continue;
      const al = pts.map(p => dot(p, dir)), la = pts.map(p => dot(p, normal));
      const minA = Math.min(...al), maxA = Math.max(...al), minL = Math.min(...la), maxL = Math.max(...la);
      if (maxA <= 0 || minA >= td + 20) continue;
      const straddle = minL <= 0 && maxL >= 0;
      const gap = straddle ? 0 : Math.min(Math.abs(minL), Math.abs(maxL));
      if (gap > corridor) continue;
      out.push({ hazard: hz, reach: Math.max(0, minA), carry: maxA, side: straddle ? 'C' : (maxL < 0 ? 'L' : 'R') });
    }
    return out.sort((a, b) => a.reach - b.reach);
  }

  function distToPolyline(p, line) {
    if (!line || !line.length) return Infinity;
    const P = proj(p), v = line.map(P.to);
    if (v.length === 1) return Math.hypot(v[0][0], v[0][1]);
    let best = Infinity;
    for (let i = 0; i + 1 < v.length; i++) {
      const a = v[i], b = v[i + 1], ab = [b[0] - a[0], b[1] - a[1]], L = dot(ab, ab);
      let t = L ? -dot(a, ab) / L : 0; t = Math.max(0, Math.min(1, t));
      best = Math.min(best, Math.hypot(a[0] + ab[0] * t, a[1] + ab[1] * t));
    }
    return best;
  }

  // ---- Course model helpers ----
  // hole: { number, par, handicap, yards[], green:{id,outline,center}|null, tees:[[lat,lon]] }
  function holeGreenCenter(h) { return h && h.green ? h.green.center : null; }
  function backTee(h) {
    const g = holeGreenCenter(h);
    if (!h || !h.tees || !h.tees.length) return null;
    if (!g) return h.tees[0];
    return h.tees.reduce((a, b) => dist(a, g) >= dist(b, g) ? a : b);
  }

  // Auto hole advance. Same rules as the native HoleTracker.
  function makeTracker(opts) {
    const o = Object.assign({ teeRadius: 35, greenExclusion: 22, dwell: 6000, pause: 120000 }, opts);
    let cand = null, since = 0, pausedUntil = 0;
    const reset = () => { cand = null; since = 0; };
    return {
      manual(now) { pausedUntil = now + o.pause; reset(); },
      update(player, current, holes, now) {
        if (now < pausedUntil) return null;
        const i = holes.findIndex(h => h.number === current);
        if (i < 0 || i + 1 >= holes.length) { reset(); return null; }
        const cur = holes[i], next = holes[i + 1];
        if (!(next.tees || []).some(t => dist(player, t) <= o.teeRadius)) { reset(); return null; }
        if (cur.green) {
          if (contains(cur.green.outline, player) || dist(player, cur.green.center) <= o.greenExclusion) { reset(); return null; }
        }
        if (cand !== next.number) { cand = next.number; since = now; return null; }
        if (now - since >= o.dwell) { reset(); return next.number; }
        return null;
      }
    };
  }

  // Best starting hole: on a tee, else nearest hole line within 80 m, else first.
  function initialHole(player, holes) {
    const first = holes.length ? holes[0].number : 1;
    if (!player) return first;
    let best = null;
    for (const h of holes) for (const t of h.tees || []) {
      const d = dist(player, t);
      if (d <= 60 && (!best || d < best.d)) best = { n: h.number, d };
    }
    if (best) return best.n;
    for (const h of holes) {
      const t = backTee(h), g = holeGreenCenter(h);
      if (!t || !g) continue;
      const d = distToPolyline(player, [t, g]);
      if (d <= 80 && (!best || d < best.d)) best = { n: h.number, d };
    }
    return best ? best.n : first;
  }

  // ---- Course packs (bundled JSON, same format as the native app) ----
  const ll = p => [p.latitude, p.longitude];
  function fromPack(pack) {
    const greens = {};
    for (const g of pack.greens || []) {
      const outline = g.outline.map(ll);
      greens[g.id] = { id: g.id, outline, center: greenCenter(outline) };
    }
    const used = new Set();
    const holes = (pack.holes || []).slice().sort((a, b) => a.number - b.number).map(h => {
      const g = h.green && greens[h.green] ? greens[h.green] : null;
      if (g) used.add(g.id);
      return { number: h.number, par: h.par || null, handicap: h.handicap || null, yards: h.yards || [], green: g, tees: (h.teeBoxes || []).map(ll) };
    });
    return {
      id: pack.id, name: pack.name, center: ll(pack.center), note: pack.note || '', attribution: pack.attribution || '',
      teeNames: pack.teeNames || [], holes,
      spareGreens: Object.values(greens).filter(g => !used.has(g.id)),
      hazards: (pack.hazards || []).map(z => ({ id: z.id, kind: z.kind, outline: z.outline.map(ll) }))
    };
  }

  // ---- OpenStreetMap (Overpass "out geom") -> course ----
  function fromOverpass(meta, json) {
    const els = json.elements || [];
    const geom = e => (e.geometry || []).map(p => [p.lat, p.lon]);
    const greens = [], tees = [], hazards = [], holeWays = [];
    for (const e of els) {
      if (e.type !== 'way' || !e.geometry) continue;
      const t = e.tags || {}, g = geom(e), id = 'way/' + e.id;
      if (t.golf === 'hole') holeWays.push({ t, g });
      else if (t.golf === 'green') greens.push({ id, outline: g, center: greenCenter(g) });
      else if (t.golf === 'tee') { const c = centroid(g) || g[0]; if (c) tees.push(c); }
      else if (t.golf === 'bunker') hazards.push({ id, kind: 'bunker', outline: g });
      else if (/water/.test(t.golf || '') || t.natural === 'water') hazards.push({ id, kind: 'water', outline: g });
    }
    const used = new Set();
    let holes = holeWays.map(({ t, g }) => {
      const n = parseInt(t.ref, 10);
      if (!n || g.length < 2) return null;
      const end = g[g.length - 1], start = g[0];
      let green = null, gd = 45;
      for (const gr of greens) {
        if (used.has(gr.id)) continue;
        const d = contains(gr.outline, end) ? 0 : dist(end, gr.center);
        if (d < gd) { gd = d; green = gr; }
      }
      if (green) used.add(green.id);
      else green = { id: 'hole-end/' + n, outline: [], center: end };
      const hTees = [start].concat(tees.filter(c => dist(c, start) < 45 && dist(c, start) > 3));
      return { number: n, par: parseInt(t.par, 10) || null, handicap: parseInt(t.handicap, 10) || null, yards: [], green, tees: hTees };
    }).filter(Boolean);
    const seen = new Set();
    holes = holes.sort((a, b) => a.number - b.number).filter(h => !seen.has(h.number) && seen.add(h.number));
    if (!holes.length) {
      const count = greens.length > 9 ? 18 : (greens.length ? 9 : 18);
      for (let n = 1; n <= count; n++) holes.push({ number: n, par: null, handicap: null, yards: [], green: null, tees: [] });
    }
    return {
      id: meta.id, name: meta.name, center: meta.center, holes,
      note: holeWays.length ? '' : 'This course has greens on OpenStreetMap but no hole numbers. On each hole, tap the green once; it’s saved for later rounds.',
      attribution: 'Course map © OpenStreetMap contributors (ODbL).',
      teeNames: [], spareGreens: greens.filter(g => !used.has(g.id)), hazards
    };
  }

  // Nearest mapped green to a tap (within `radius` m, or containing it).
  function snapGreen(p, greens, radius = 20) {
    let best = null;
    for (const g of greens || []) {
      const d = contains(g.outline, p) ? 0 : Math.min(dist(p, g.center), distToPolyline(p, g.outline.concat([g.outline[0]])));
      if (d <= radius && (!best || d < best.d)) best = { g, d };
    }
    return best ? best.g : null;
  }

  const api = { YD, dist, bearing, midpoint, proj, contains, centroid, interiorPoint, greenCenter, greenDistances, hazardsAhead,
    distToPolyline, backTee, makeTracker, initialHole, fromPack, fromOverpass, snapGreen, openRing };
  if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.Geo = api;
})(typeof self !== 'undefined' ? self : this);
