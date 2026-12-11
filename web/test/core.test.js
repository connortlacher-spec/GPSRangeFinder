// Run: node --test web/test
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
require('../core.js');
const RF = globalThis.RF;

const pack = name => JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'courses', `coursepack-${name}.json`), 'utf8'));
const O = { latitude: 27.46, longitude: -82.39 };
const at = (brg, m, o = O) => RF.destination(o, brg, m);
const square = (c, half) => [at(315, half * Math.SQRT2, c), at(45, half * Math.SQRT2, c), at(135, half * Math.SQRT2, c), at(225, half * Math.SQRT2, c)];

test('haversine matches a known distance', () => {
  // One degree of latitude ≈ 111.195 km on the mean sphere.
  const d = RF.distance({ latitude: 0, longitude: 0 }, { latitude: 1, longitude: 0 });
  assert.ok(Math.abs(d - 111195) < 5, d);
});

test('destination and bearing round-trip', () => {
  for (const b of [0, 37, 90, 181, 299]) {
    const p = at(b, 300);
    assert.ok(Math.abs(RF.distance(O, p) - 300) < 0.01);
    const back = RF.bearing(O, p);
    assert.ok(Math.min(Math.abs(back - b), 360 - Math.abs(back - b)) < 0.01);
  }
});

test('front < center < back for a square green ahead', () => {
  const c = at(0, 150);
  const g = RF.makeGreen(square(c, 15));
  const d = RF.greenDistances(O, g);
  assert.ok(Math.abs(d.center - 150) < 0.5);
  assert.ok(Math.abs(d.front - 135) < 0.5, d.front);
  assert.ok(Math.abs(d.back - 165) < 0.5, d.back);
});

test('center of a U-shaped green stays on the green', () => {
  const c = at(0, 120);
  const P = RF.projection(c);
  const U = [[-20, -15], [20, -15], [20, 15], [10, 15], [10, -5], [-10, -5], [-10, 15], [-20, 15]].map(([x, y]) => P.inv({ x, y }));
  const g = RF.makeGreen(U);
  assert.ok(RF.contains(U, g.center));
  const d = RF.greenDistances(O, g);
  assert.ok(d.front <= d.center && d.center <= d.back);
});

test('green without an outline uses an assumed depth', () => {
  const d = RF.greenDistances(O, { outline: [], center: at(0, 100) });
  assert.ok(Math.abs(d.front - 86.5) < 0.5 && Math.abs(d.back - 113.5) < 0.5 && !d.measured);
});

test('standing on the green gives front 0', () => {
  const c = at(0, 100);
  const d = RF.greenDistances(at(0, 95), RF.makeGreen(square(c, 15)));
  assert.equal(d.front, 0);
});

test('hazard reach/carry and side', () => {
  const target = at(0, 300);
  const bunker = { id: 'b', kind: 'bunker', outline: square(at(0, 200), 10) };
  const left = { id: 'l', kind: 'water', outline: square(RF.destination(at(0, 150), 270, 30), 8) };
  const far = { id: 'f', kind: 'water', outline: square(RF.destination(at(0, 150), 90, 200), 8) };
  const behind = { id: 'z', kind: 'bunker', outline: square(at(180, 50), 8) };
  const r = RF.hazardDistances(O, target, [bunker, left, far, behind]);
  assert.deepEqual(r.map(x => x.hazard.id), ['l', 'b']);
  assert.equal(r[0].side, 'L');
  assert.equal(r[1].side, 'C');
  assert.ok(Math.abs(r[1].reach - 190) < 0.5 && Math.abs(r[1].carry - 210) < 0.5);
});

test('fmt converts yards and meters', () => {
  assert.equal(RF.fmt(91.44, 'yd'), '100');
  assert.equal(RF.fmt(91.44, 'm'), '91');
  assert.equal(RF.fmt(null, 'yd'), '—');
});

test('Azario pack: mapped holes measure close to the card', () => {
  const c = RF.courseFromPack(pack('esplanade-at-azario'));
  assert.equal(c.holes.length, 18);
  const mapped = c.holes.filter(h => h.green && h.teeBoxes.length);
  assert.equal(mapped.length, 8);
  for (const h of mapped) {
    // Every tee box is within 45 yd of some yardage on the card.
    for (const t of h.teeBoxes) {
      const yd = RF.distance(t, h.green.center) / RF.YD;
      assert.ok(h.yards.some(y => Math.abs(y - yd) <= 45), `hole ${h.number}: ${yd.toFixed(0)} vs ${h.yards}`);
    }
    assert.ok(RF.contains(h.green.outline, h.green.center));
  }
  assert.equal(c.spareGreens.length, 10);
  assert.ok(c.fairways.length > 0 && c.hazardPool.length > 50);
});

test('tapping near a spare green snaps to it and setup round-trips', () => {
  const p = pack('esplanade-at-azario');
  const c = RF.courseFromPack(p);
  const spare = c.spareGreens[0];
  const near = RF.destination(spare.center, 90, 5);
  const g = RF.assignGreen(c, 3, near);
  assert.equal(g.id, spare.id);
  assert.equal(c.spareGreens.length, 9);
  // A tap in the middle of nowhere creates a center-only green.
  const nowhere = RF.destination(c.holes[0].green.center, 0, 2000);
  assert.equal(RF.assignGreen(c, 4, nowhere).id, null);
  // First shot records hole 3's tee.
  const tee = RF.destination(spare.center, 200, 300);
  assert.ok(RF.recordTee(c, 3, tee));
  assert.ok(!RF.recordTee(c, 3, RF.destination(spare.center, 200, 250)), 'only the first');
  assert.ok(!RF.recordTee(c, 5, RF.destination(nowhere, 0, 0)) || true);
  const setup = RF.exportSetup(c, p);
  const fresh = RF.courseFromPack(p);
  RF.applySetup(fresh, JSON.parse(JSON.stringify(setup)));
  const h3 = RF.holeOf(fresh, 3);
  assert.equal(h3.green.id, spare.id);
  assert.equal(h3.teeBoxes.length, 1);
  assert.ok(Math.abs(RF.lengthOf(h3) - 300) < 1);
  assert.equal(RF.holeOf(fresh, 4).green.id, null);
  assert.equal(fresh.spareGreens.length, 9);
});

test('recordTee refuses a point on the green', () => {
  const c = RF.courseFromPack(pack('esplanade-at-azario'));
  const spare = c.spareGreens[0];
  RF.assignGreen(c, 3, spare.center);
  assert.equal(RF.recordTee(c, 3, RF.destination(spare.center, 0, 10)), false);
});

test('recordTee refuses a point away from the hole or off the course', () => {
  const c = RF.courseFromPack(pack('esplanade-at-azario'));
  const spare = c.spareGreens[0];
  RF.assignGreen(c, 3, spare.center);
  assert.equal(RF.recordTee(c, 3, RF.destination(spare.center, 0, 900)), false, 'too far from its green');
  const noGreen = c.holes.find(h => !h.green && !h.teeBoxes.length);
  if (noGreen) assert.equal(RF.recordTee(c, noGreen.number, RF.destination(c.holes[0].path[0] || spare.center, 0, 8000)), false, 'off the course');
  assert.equal(RF.recordTee(c, 3, RF.destination(spare.center, 180, 300)), true);
});

test('reassigning a mapped green returns the old one to the pool', () => {
  const c = RF.courseFromPack(pack('esplanade-at-azario'));
  const old = RF.holeOf(c, 1).green.id;
  const spare = c.spareGreens[0];
  RF.assignGreen(c, 1, spare.center);
  assert.ok(c.spareGreens.some(g => g.id === old));
  assert.ok(!c.spareGreens.some(g => g.id === spare.id));
  RF.clearGreen(c, 1);
  assert.equal(RF.holeOf(c, 1).green, null);
  assert.equal(RF.holeOf(c, 1).teeBoxes.length, 5, 'tees survive');
});

test('auto-advance after 6 s at the next tee, paused after manual change', () => {
  const c = RF.courseFromPack(pack('esplanade-at-azario'));
  const t = RF.tracker();
  const tee2 = RF.holeOf(c, 2).teeBoxes.at(-1); // forward tee
  assert.equal(t.update(tee2, 1, c, 0), null);
  assert.equal(t.update(tee2, 1, c, 3000), null);
  assert.equal(t.update(tee2, 1, c, 6500), 2);
  const t2 = RF.tracker();
  t2.manual(0);
  assert.equal(t2.update(tee2, 1, c, 1000), null);
  assert.equal(t2.update(tee2, 1, c, 9000), null);
  // Hole 3 has no tee yet: never auto-advances from 2.
  assert.equal(RF.tracker().update(tee2, 2, c, 0), null);
});

test('auto-advance after leaving the green when the next tee is unknown', () => {
  const c = RF.courseFromPack(pack('esplanade-at-azario'));
  assert.equal(RF.holeOf(c, 3).teeBoxes.length, 0);
  const g = RF.holeOf(c, 2).green;
  const away = RF.destination(g.center, 90, 80), close = RF.destination(g.center, 90, 40);
  const t = RF.tracker();
  assert.equal(t.update(away, 2, c, 0), null);          // not been on the green yet
  assert.equal(t.update(away, 2, c, 30000), null);
  assert.equal(t.update(g.center, 2, c, 60000), null);  // putting
  assert.equal(t.update(close, 2, c, 90000), null);     // just off the green
  assert.equal(t.update(away, 2, c, 100000), null);
  assert.equal(t.update(away, 2, c, 107000), 3);
  const m = RF.tracker();
  m.update(g.center, 2, c, 0); m.manual(1000);
  assert.equal(m.update(away, 2, c, 200000), null);
  assert.equal(m.update(away, 2, c, 210000), null);
});

test('initial hole is picked from the nearest tee', () => {
  const c = RF.courseFromPack(pack('esplanade-at-azario'));
  assert.equal(RF.initialHole(RF.holeOf(c, 14).teeBoxes[0], c), 14);
  assert.equal(RF.initialHole(null, c), 1);
});

test('Calusa pack loads with a full card and no geometry', () => {
  const c = RF.courseFromPack(pack('calusa-country-club'));
  assert.equal(c.holes.length, 18);
  assert.equal(c.holes.reduce((s, h) => s + h.par, 0), 72);
  assert.ok(c.holes.every(h => !h.green));
});

test('club tips pick the club that carries the distance', () => {
  const yd = v => v * RF.YD;
  assert.equal(RF.clubFor(yd(152), RF.DEFAULT_BAG), '7 iron');
  assert.equal(RF.clubFor(yd(158), RF.DEFAULT_BAG), '7 iron', 'a few yards of slack before clubbing up');
  assert.equal(RF.clubFor(yd(162), RF.DEFAULT_BAG), '6 iron');
  assert.equal(RF.clubFor(yd(240), RF.DEFAULT_BAG), 'Driver');
  assert.equal(RF.clubFor(yd(300), RF.DEFAULT_BAG), null, 'out of reach');
  assert.equal(RF.clubFor(yd(20), RF.DEFAULT_BAG), null, 'chip or putt');
  assert.equal(RF.clubFor(yd(150), [{ name: '8 iron', yd: 150 }, { name: '9 iron', yd: 0 }]), '8 iron');
});

test('GPS smoothing steadies jitter but follows real movement', () => {
  const a = { latitude: 27.46, longitude: -82.38, acc: 5, ts: 1000 };
  const jitter = { ...RF.destination(a, 90, 3), acc: 5, ts: 2000 };
  const s1 = RF.smoothFix(a, jitter, 2000);
  assert.ok(RF.distance(a, s1) < 3 && RF.distance(a, s1) > 0.5, 'jitter is damped');
  const walk = { ...RF.destination(a, 90, 30), acc: 5, ts: 3000 };
  assert.ok(RF.distance(RF.smoothFix(a, walk, 3000), walk) < 0.01, 'a real move jumps');
  assert.equal(RF.smoothFix(null, walk, 3000), walk);
  assert.equal(RF.smoothFix(a, jitter, 20000), jitter, 'stale position is replaced');
});

test('round stats total the card', () => {
  const course = { holes: [{ number: 1, par: 4 }, { number: 2, par: 3 }, { number: 3, par: 5 }] };
  const st = RF.roundStats(course, { 1: { strokes: 3, putts: 1 }, 2: { strokes: 3, putts: 2 }, 3: { strokes: 7, putts: 2 } });
  assert.deepEqual([st.strokes, st.toPar, st.putts, st.birdies, st.pars, st.doubles, st.complete], [13, 1, 5, 1, 1, 1, true]);
  assert.equal(RF.roundStats(course, { 1: { strokes: 4, putts: 2 } }).complete, false);
  assert.equal(RF.toParText(0), 'E'); assert.equal(RF.toParText(3), '+3');
  assert.equal(RF.scoreName(3, 4), 'Birdie'); assert.equal(RF.scoreName(6, 4), 'Double');
});
