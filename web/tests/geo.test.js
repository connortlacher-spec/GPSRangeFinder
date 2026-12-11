// Run: node --test web/tests
const test = require('node:test');
const assert = require('node:assert');
const path = require('path');
const G = require('../geo.js');
const pack = n => require(path.join(__dirname, '..', 'courses', n + '.json'));

const near = (a, b, tol, msg) => assert.ok(Math.abs(a - b) <= tol, `${msg || ''} ${a} vs ${b} (±${tol})`);
// Square green 20 m a side centred 150 m north of the player.
const P = [27.46, -82.38];
const pr = G.proj(P);
const sq = (cx, cy, s) => [[cx - s, cy - s], [cx + s, cy - s], [cx + s, cy + s], [cx - s, cy + s]].map(pr.from);

test('haversine matches a known distance', () => {
  // 1 degree of latitude ≈ 111.2 km
  near(G.dist([0, 0], [1, 0]), 111195, 50);
  near(G.dist([27.46, -82.38], [27.46, -82.37]), 987, 2);
});

test('bearing is clockwise from north and safe across the antimeridian', () => {
  near(G.bearing([0, 0], [1, 0]), 0, 0.01);
  near(G.bearing([0, 0], [0, 1]), 90, 0.01);
  near(G.bearing([0, 179.9], [0, -179.9]), 90, 0.01);
});

test('front/center/back straight on', () => {
  const g = { outline: sq(0, 150, 10), center: pr.from([0, 150]) };
  const d = G.greenDistances(P, g);
  near(d.front, 140, 0.3); near(d.center, 150, 0.3); near(d.back, 160, 0.3);
  assert.ok(d.measured);
});

test('front/back follow the line of play, not nearest vertex, from the side', () => {
  // Long thin green (10 m wide, 40 m deep) seen at 45 degrees
  const ring = [[-5, 130], [5, 130], [5, 170], [-5, 170]].map(([x, y]) => pr.from([x + 100, y]));
  const g = { outline: ring, center: pr.from([100, 150]) };
  const d = G.greenDistances(P, g);
  assert.ok(d.front < d.center && d.center < d.back);
  assert.ok(d.back - d.front < 40, 'depth along a diagonal line is less than the green length');
});

test('on the green: front is 0 and back beyond center', () => {
  const g = { outline: sq(0, 5, 10), center: pr.from([0, 5]) };
  const d = G.greenDistances(P, g);
  assert.strictEqual(d.front, 0); assert.ok(d.back >= d.center);
});

test('center-only green uses assumed depth', () => {
  const d = G.greenDistances(P, { outline: [], center: pr.from([0, 100]) });
  assert.ok(!d.measured); near(d.back - d.front, 27, 0.01);
});

test('crescent green: center stays inside the outline', () => {
  const pts = [];
  for (let a = 0; a <= 180; a += 15) pts.push([Math.cos(a * Math.PI / 180) * 20, 150 + Math.sin(a * Math.PI / 180) * 20]);
  for (let a = 180; a >= 0; a -= 15) pts.push([Math.cos(a * Math.PI / 180) * 12, 150 + Math.sin(a * Math.PI / 180) * 12]);
  const ring = pts.map(pr.from);
  const c = G.greenCenter(ring);
  assert.ok(G.contains(ring, c));
});

test('hazards: ahead, side and carry', () => {
  const bunkerR = { id: 'b', kind: 'bunker', outline: sq(15, 100, 5) };   // right of line, 95..105
  const waterC = { id: 'w', kind: 'water', outline: sq(0, 60, 10) };      // across line, 50..70
  const behind = { id: 'x', kind: 'water', outline: sq(0, -50, 10) };
  const far = { id: 'f', kind: 'bunker', outline: sq(120, 100, 5) };
  const h = G.hazardsAhead(P, pr.from([0, 150]), [bunkerR, waterC, behind, far]);
  assert.deepStrictEqual(h.map(x => x.hazard.id), ['w', 'b']);
  near(h[0].reach, 50, 0.3); near(h[0].carry, 70, 0.3); assert.strictEqual(h[0].side, 'C');
  assert.strictEqual(h[1].side, 'R');
});

test('tracker advances after dwell on next tee and respects manual pause', () => {
  const holes = [
    { number: 1, green: { outline: sq(0, 300, 10), center: pr.from([0, 300]) }, tees: [P] },
    { number: 2, green: null, tees: [pr.from([60, 320])] }
  ];
  const tr = G.makeTracker();
  const onTee2 = pr.from([60, 322]);
  assert.strictEqual(tr.update(onTee2, 1, holes, 0), null);
  assert.strictEqual(tr.update(onTee2, 1, holes, 3000), null);
  assert.strictEqual(tr.update(onTee2, 1, holes, 7000), 2);
  tr.manual(10000);
  assert.strictEqual(tr.update(onTee2, 1, holes, 11000), null);
  // On the current green next to the tee: no advance
  const tr2 = G.makeTracker({ teeRadius: 400 });
  const onGreen = pr.from([0, 300]);
  tr2.update(onGreen, 1, holes, 0);
  assert.strictEqual(tr2.update(onGreen, 1, holes, 9000), null);
});

test('Azario pack loads with real greens and sensible tee yardages', () => {
  const c = G.fromPack(pack('esplanade-at-azario'));
  assert.strictEqual(c.holes.length, 18);
  const mapped = c.holes.filter(h => h.green);
  assert.ok(mapped.length >= 8, 'several holes pre-mapped');
  for (const h of mapped) {
    assert.ok(G.contains(h.green.outline, h.green.center), 'hole ' + h.number + ' center inside green');
    const t = G.backTee(h); if (!t) continue;
    const yd = G.dist(t, h.green.center) * G.YD;
    const card = Math.max(...h.yards);
    assert.ok(Math.abs(yd - card) < 60, `hole ${h.number}: ${yd.toFixed(0)} y vs card ${card}`);
    const depth = G.greenDistances(t, h.green); assert.ok(depth.back - depth.front > 8 && depth.back - depth.front < 50);
  }
  assert.ok(c.spareGreens.length + mapped.length === 18);
  assert.ok(c.hazards.length > 50);
});

test('Calusa pack is scorecard-only', () => {
  const c = G.fromPack(pack('calusa-country-club'));
  assert.strictEqual(c.holes.length, 18);
  assert.ok(c.holes.every(h => !h.green && h.par));
});

test('initial hole picks the tee you stand on', () => {
  const c = G.fromPack(pack('esplanade-at-azario'));
  const h = c.holes.find(h => h.green && h.tees.length && h.number !== 1);
  assert.strictEqual(G.initialHole(h.tees[0], c.holes), h.number);
});

test('Overpass parser: numbered holes get greens, tees and hazards', () => {
  const way = (id, tags, pts) => ({ type: 'way', id, tags, geometry: pts.map(p => ({ lat: p[0], lon: p[1] })) });
  const close = r => r.concat([r[0]]);
  const json = { elements: [
    way(1, { golf: 'hole', ref: '1', par: '4' }, [pr.from([0, 0]), pr.from([0, 350])]),
    way(2, { golf: 'green' }, close(sq(0, 355, 12))),
    way(3, { golf: 'green' }, close(sq(300, 0, 12))),
    way(4, { golf: 'tee' }, close(sq(0, 20, 4))),
    way(5, { golf: 'bunker' }, close(sq(15, 300, 5))),
    way(6, { natural: 'water' }, close(sq(-30, 150, 15)))
  ] };
  const c = G.fromOverpass({ id: 'osm/1', name: 'Test', center: P }, json);
  assert.strictEqual(c.holes.length, 1);
  assert.strictEqual(c.holes[0].green.id, 'way/2');
  assert.strictEqual(c.holes[0].tees.length, 2);
  assert.strictEqual(c.spareGreens.length, 1);
  assert.strictEqual(c.hazards.length, 2);
  // Snap: a tap 5 m off the spare green's edge snaps to it
  assert.strictEqual(G.snapGreen(pr.from([300, 17]), c.spareGreens).id, 'way/3');
  assert.strictEqual(G.snapGreen(pr.from([300, 60]), c.spareGreens), null);
});

test('Overpass parser: greens without hole lines give 18 blank holes', () => {
  const json = { elements: Array.from({ length: 18 }, (_, i) => ({ type: 'way', id: i, tags: { golf: 'green' }, geometry: sq(i * 100, 0, 10).map(p => ({ lat: p[0], lon: p[1] })) })) };
  const c = G.fromOverpass({ id: 'x', name: 'x', center: P }, json);
  assert.strictEqual(c.holes.length, 18); assert.strictEqual(c.spareGreens.length, 18); assert.ok(c.note);
});
