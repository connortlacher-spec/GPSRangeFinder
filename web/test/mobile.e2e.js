// Mobile end-to-end check of the Safari web app, on WebKit with iPhone sizes and touch.
// Run: node web/test/mobile.e2e.js   (needs Playwright + WebKit; serves web/ itself)
// Set SHOTS=/some/dir to save screenshots.
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { webkit, devices } = require('playwright');

const ROOT = path.join(__dirname, '..');
const SHOTS = process.env.SHOTS;
const DEVICES = (process.env.DEVICES || 'iPhone SE (3rd gen)|iPhone 15|iPhone 15 Pro Max').split('|');
const TEE1 = { latitude: 27.4644041, longitude: -82.3822059, accuracy: 5 };          // hole 1, back tee
const pack = JSON.parse(fs.readFileSync(path.join(ROOT, 'courses/coursepack-esplanade-at-azario.json'), 'utf8'));
const hole2Tee = pack.holes.find(h => h.number === 2).teeBoxes.at(-1);
const g2 = pack.greens.find(g => g.id === pack.holes.find(h => h.number === 2).green).outline;
const used = new Set(pack.holes.map(h => h.green).filter(Boolean));
const sp = pack.greens.find(g => !used.has(g.id)).outline;
const spare = { latitude: sp.reduce((s, q) => s + q.latitude, 0) / sp.length, longitude: sp.reduce((s, q) => s + q.longitude, 0) / sp.length };
const green2 = { latitude: g2.reduce((s, q) => s + q.latitude, 0) / g2.length, longitude: g2.reduce((s, q) => s + q.longitude, 0) / g2.length };

const types = { '.html': 'text/html', '.js': 'text/javascript', '.json': 'application/json', '.woff2': 'font/woff2', '.png': 'image/png', '.webmanifest': 'application/manifest+json' };
const NOFONTS = process.env.NOFONTS === '1';  // no signal: Google's Inter never arrives (the number font is bundled)
let serverDown = false;  // "no signal": every request fails, as on a course with no coverage
const server = http.createServer((req, res) => {
  if (serverDown) return req.socket.destroy();
  const p = path.join(ROOT, decodeURIComponent(req.url.split('?')[0]).replace(/^\/$/, '/index.html'));
  if (!p.startsWith(ROOT) || !fs.existsSync(p)) { res.writeHead(404); return res.end(); }
  res.writeHead(200, { 'content-type': types[path.extname(p)] || 'application/octet-stream' });
  fs.createReadStream(p).pipe(res);
});

let failures = 0;
const check = (ok, what) => { console.log(`  ${ok ? 'ok  ' : 'FAIL'} ${what}`); if (!ok) failures++; };
const text = async (p, sel) => (await p.innerText(sel)).replace(/\s+/g, ' ').trim();
const shot = async (p, name) => SHOTS && p.screenshot({ path: path.join(SHOTS, name + '.png') });

async function layout(p, label) {
  const r = await p.evaluate(() => {
    const vw = innerWidth, vh = innerHeight, box = s => document.querySelector(s).getBoundingClientRect();
    const bar = [...document.querySelectorAll('#bar button')].map(b => b.getBoundingClientRect());
    const side = document.querySelector('#side');
    return {
      overflowX: document.documentElement.scrollWidth > vw + 1,
      barInView: bar.every(b => b.bottom <= vh + 0.5 && b.left >= 0 && b.right <= vw + 0.5),
      barMin: Math.min(...bar.map(b => Math.min(b.width, b.height))),
      mapShare: box('#mapWrap').height / vh,
      centerClear: box('#center').right <= box('#side').left,
      sideOverflow: side.scrollWidth > side.clientWidth + 1 || side.scrollHeight > side.clientHeight + 1,
      headerOneLine: box('#holeMeta').height <= 48,
      clipped: [...document.querySelectorAll('#bar button, #side .row > span:first-child')].filter(e => e.scrollWidth > e.clientWidth + 1).map(e => e.textContent.trim()),
    };
  });
  check(!r.overflowX, `${label}: no sideways scrolling`);
  check(r.barInView, `${label}: control bar fully on screen`);
  check(r.barMin >= 44, `${label}: control buttons ≥ 44 pt (${r.barMin.toFixed(0)})`);
  check(r.mapShare >= 0.4, `${label}: map ≥ 40% of screen (${(r.mapShare * 100).toFixed(0)}%)`);
  check(r.centerClear, `${label}: center number doesn't run into the side panel`);
  check(!r.sideOverflow, `${label}: side panel content fits`);
  check(r.headerOneLine, `${label}: header holds two lines`);
  check(!r.clipped.length, `${label}: no clipped labels ${r.clipped.join(', ')}`);
}

async function swipe(p, dx) {
  const b = await p.locator('#map').boundingBox();
  const y = b.y + b.height / 2, x0 = b.x + b.width / 2 - dx / 2;
  await p.evaluate(({ x0, y, dx }) => {
    const m = document.getElementById('map');
    const ev = (t, x) => m.dispatchEvent(new PointerEvent(t, { clientX: x, clientY: y, pointerType: 'touch', isPrimary: true, bubbles: true }));
    ev('pointerdown', x0); ev('pointermove', x0 + dx / 2); ev('pointerup', x0 + dx);
  }, { x0, y, dx });
  await p.waitForTimeout(250);
}

async function run(browser, name, base) {
  console.log(`\n${name}`);
  const dev = devices[name];
  // --- live GPS ---
  const ctx = await browser.newContext({ ...dev, geolocation: TEE1, permissions: ['geolocation'] });
  const p = await ctx.newPage();
  if (NOFONTS) await p.route(/fonts\.(googleapis|gstatic)\.com/, r => r.abort());
  const errs = []; p.on('pageerror', e => errs.push(e.message));
  await p.goto(base);
  await p.waitForSelector('button.course');
  check((await p.locator('button.course').count()) === 2, 'home lists both trial courses');
  check(!(await p.evaluate(() => document.documentElement.scrollWidth > innerWidth + 1)), 'home: no sideways scrolling');
  await shot(p, `${name}-home`);
  await p.tap('button.course >> nth=0');
  await p.waitForFunction(() => /\d/.test(document.getElementById('center').textContent), null, { timeout: 8000 });
  const [F, C, B] = [await text(p, '#dF'), await text(p, '#center'), await text(p, '#dB')].map(Number);
  check(F < C && C < B, `front < center < back (${F} / ${C} / ${B})`);
  check(C > 360 && C < 420, `hole 1 from the back tee reads ~390 yd (${C})`);
  check((await text(p, '#gps')).includes('±5'), 'GPS badge shows accuracy');
  await p.waitForTimeout(1500);
  await layout(p, 'hole 1');
  await shot(p, `${name}-hole1`);

  // tap to measure
  const mb = await p.locator('#map').boundingBox();
  await p.touchscreen.tap(mb.x + mb.width / 2, mb.y + mb.height * 0.45);
  await p.waitForTimeout(200);
  const side = await text(p, '#side');
  check(/To target .*?\d+ To green/.test(side) && /To green \d+/.test(side), `tap sets a target (${side})`);
  await layout(p, 'target');
  await shot(p, `${name}-target`);
  // drag the target 80 pt up the hole
  const before = Number((await text(p, '#side')).match(/To target .*?(\d+) To green/)[1]);
  await p.evaluate(({ x, y }) => {
    const m = document.getElementById('map');
    const ev = (type, yy) => m.dispatchEvent(new PointerEvent(type, { clientX: x, clientY: yy, pointerType: 'touch', isPrimary: true, pointerId: 7, bubbles: true }));
    ev('pointerdown', y); ev('pointermove', y - 40); ev('pointermove', y - 80); ev('pointerup', y - 80);
  }, { x: mb.x + mb.width / 2, y: mb.y + mb.height * 0.45 });
  await p.waitForTimeout(250);
  const after = Number((await text(p, '#side')).match(/To target .*?(\d+) To green/)[1]);
  check(after > before + 15, `dragging the target moves it (${before} → ${after})`);
  await p.tap('[data-act=clearTarget]');

  // swipe to change hole, both ways
  await swipe(p, -150);
  check((await text(p, '#holeNo')) === '2', 'swipe left → hole 2');
  await swipe(p, 150);
  check((await text(p, '#holeNo')) === '1', 'swipe right → hole 1');

  // green view: tap the green to move the pin; distances follow it
  await p.tap('#viewBtn'); await p.waitForTimeout(300);
  const c0 = Number(await text(p, '#center'));
  const gb = await p.evaluate(() => { const r = document.querySelector('#ov path[stroke="rgba(255,255,255,.9)"]').getBBox(), m = document.getElementById('map').getBoundingClientRect(); return { x: m.left + r.x + r.width / 2, y: m.top + r.y + r.height * 0.2 }; });
  await p.touchscreen.tap(gb.x, gb.y); await p.waitForTimeout(250);
  const c1 = Number(await text(p, '#center'));
  check((await text(p, '#clab')) === 'Pin' && c1 > c0, `moving the pin to the back changes the number (${c0} → ${c1})`);
  await p.tap('#menuBtn'); await p.tap('[data-m=resetPin]');
  check(Number(await text(p, '#center')) === c0 && (await text(p, '#clab')) === '', 'reset pin returns to centre');
  await p.tap('#viewBtn');

  // menu: meters, then back to yards
  await p.tap('#menuBtn');
  await p.selectOption('#selUnit', 'm');
  await p.tap('[data-m=close]');
  const Cm = Number(await text(p, '#center'));
  check(Math.abs(Cm - C * 0.9144) <= 1.5 && (await text(p, '#unit')) === 'm', `meters: ${Cm} m`);
  await p.tap('#menuBtn'); await p.selectOption('#selUnit', 'yd'); await p.tap('[data-m=close]');

  // score sheet
  await p.tap('#scoreBtn');
  await p.tap('[data-s="st+"]');
  check((await text(p, '#scoreSheet .step .v')) === '4', 'first + on strokes starts at par');
  const dlgFits = await p.evaluate(() => { const r = document.querySelector('#scoreDlg').getBoundingClientRect(); return r.top >= 0 && r.bottom <= innerHeight + 0.5; });
  check(dlgFits, 'scorecard sheet fits the screen');
  await shot(p, `${name}-score`);
  await p.tap('[data-s=set][data-v="5"]');
  check((await text(p, '#scoreSheet .step .v')) === '5', 'quick chip sets the score (Bogey = 5)');
  await p.tap('[data-s=set][data-v="4"]');
  // tap hole 7 on the card: edit it there, and jump to it
  await p.tap('[data-s=pick][data-n="7"]');
  check((await text(p, '#scoreSheet h2')).startsWith('Hole 7'), 'tapping a hole on the card edits that hole');
  await p.tap('[data-s=go]');
  check((await text(p, '#holeNo')) === '7', '“Go to hole” jumps the map to it');
  await p.tap('#prev'); for (let i = 0; i < 5; i++) await p.tap('#prev');
  check((await text(p, '#holeNo')) === '1' && (await text(p, '#scoreBtn')) === 'Score 4', 'score shows on the bar');

  // mark shot, then walk 150 m
  await p.tap('#shotBtn');
  const walk = { latitude: 27.4644041 - 0.00095, longitude: -82.3822059 - 0.00080, accuracy: 5 };
  await ctx.setGeolocation(walk);
  await p.waitForTimeout(1200);
  const s2 = await text(p, '#side');
  check(/Shot 1 Undo \d+/.test(s2) && Number(s2.match(/Shot 1 Undo (\d+)/)[1]) > 100, `live shot distance (${s2.slice(0, 40)})`);
  const cNow = Number(await text(p, '#center'));
  if (cNow <= 240) check(/Club to centre \S+/.test(s2), `club tip for ${cNow} yd (${s2.slice(0, 60)})`);
  await layout(p, 'shot + club');
  await shot(p, `${name}-shot`);
  await p.tap('[data-act=undo]');
  check(!/Shot 1/.test(await text(p, '#side')), 'undo removes the shot');
  // my bag: set a 7 iron distance and see it used
  await p.tap('#menuBtn'); await p.tap('[data-m=bag]');
  check((await p.$$('[data-club]')).length === 13, 'my bag lists the clubs');
  await p.tap('[data-m=bagDone]'); await p.tap('[data-m=close]');

  check(!errs.length, `no page errors ${errs.join(' | ')}`);
  await ctx.close();

  // --- auto-advance, in a fresh round (a manual hole change pauses it for 2 minutes by design) ---
  const ctx3 = await browser.newContext({ ...dev, geolocation: TEE1, permissions: ['geolocation'] });
  const a = await ctx3.newPage();
  await a.goto(base);
  await a.tap('button.course >> nth=0');
  await a.waitForFunction(() => /\d/.test(document.getElementById('center').textContent), null, { timeout: 8000 });
  check((await text(a, '#holeNo')) === '1', 'standing on hole 1 tee starts the round on hole 1');
  // walk to hole 2's forward tee and stand still: one GPS update only
  await ctx3.setGeolocation({ ...hole2Tee, accuracy: 5 });
  await a.waitForFunction(() => document.getElementById('holeNo').textContent === '2', null, { timeout: 15000 }).catch(() => {});
  check((await text(a, '#holeNo')) === '2', 'auto-advances to hole 2 while standing still on its tee');
  await a.reload();
  await a.waitForFunction(() => !document.getElementById('round').classList.contains('hide'), null, { timeout: 8000 }).catch(() => {});
  check((await text(a, '#holeNo')) === '2', 'reload resumes the round on the same hole');
  // hole 3's tee isn't mapped: finishing hole 2 (on its green) and walking off must still move on
  await ctx3.setGeolocation({ ...green2, accuracy: 4 });
  await a.waitForTimeout(2500);
  await ctx3.setGeolocation({ latitude: green2.latitude, longitude: green2.longitude + 0.0009, accuracy: 4 }); // ~90 m east
  await a.waitForFunction(() => document.getElementById('holeNo').textContent === '3', null, { timeout: 15000 }).catch(() => {});
  check((await text(a, '#holeNo')) === '3', 'after putting out on 2 and walking off, moves to hole 3 (next tee unknown)');
  // leaving a played hole asks for its score, one tap
  const qs = await a.isVisible('#qs');
  check(qs && /Hole 2/.test(await text(a, '#qs')), 'leaving hole 2 asks for its score');
  await shot(a, `${name}-quickscore`);
  if (qs) {
    await a.tap('#qs [data-q]:not([data-q=x]):not([data-q=more]) >> nth=1');
    check(!(await a.isVisible('#qs')), 'one tap scores it and the prompt goes');
    await a.tap('#scoreBtn');
    check(/\d/.test(await a.innerText('.card tr:nth-child(3) td:nth-child(3)')), 'quick score is on the card');
    await a.tap('[data-s=close]');
  }
  // hole 3 has no green yet: putting on an unassigned mapped green offers it as hole 3's
  await ctx3.setGeolocation({ ...spare, accuracy: 4 });
  await a.waitForSelector('[data-act=useGreen]', { timeout: 25000 }).catch(() => {});
  const offered = await a.$('[data-act=useGreen]');
  check(!!offered, 'standing on an unassigned green offers it as this hole’s green');
  if (offered) {
    await a.tap('[data-act=useGreen]');
    check(/\d/.test(await text(a, '#center')), 'one tap sets it; distances appear');
  }
  // no signal: the page, the course and your round still open
  await a.evaluate(() => navigator.serviceWorker && navigator.serviceWorker.ready).catch(() => {});
  await a.reload(); await a.waitForTimeout(800);
  serverDown = true;
  const okOffline = await a.reload().then(() => true, () => false);
  await a.waitForFunction(() => !document.getElementById('round').classList.contains('hide'), null, { timeout: 8000 }).catch(() => {});
  check(okOffline && (await text(a, '#holeNo')) === '3', 'opens offline and resumes the round (service worker)');
  serverDown = false;
  await ctx3.close();

  // --- location denied → test mode, dark ---
  const ctx2 = await browser.newContext({ ...dev, colorScheme: 'dark' });
  const q = await ctx2.newPage();
  if (NOFONTS) await q.route(/fonts\.(googleapis|gstatic)\.com/, r => r.abort());
  const e2 = []; q.on('pageerror', e => e2.push(e.message));
  await q.goto(base);
  await q.tap('button.course >> nth=0');
  await q.waitForTimeout(2000);
  check((await text(q, '#gps')) === 'Test', 'location denied → test mode');
  check(/\d/.test(await text(q, '#center')), 'test mode shows distances from the tee');
  const panelBg = () => q.evaluate(() => getComputedStyle(document.getElementById('panel')).backgroundColor);
  check((await panelBg()) === 'rgb(255, 255, 255)', 'bright display is the default, even with the phone in dark mode');
  await q.tap('#menuBtn'); await q.tap('[data-m=bright]'); await q.tap('[data-m=close]');
  const bg = await panelBg();
  check(bg === 'rgb(14, 21, 16)', `bright off follows the phone: dark panel colour (${bg})`);
  await layout(q, 'dark/test');
  // place yourself 100 m short of hole 1 green
  const mb2 = await q.locator('#map').boundingBox();
  await q.touchscreen.tap(mb2.x + mb2.width / 2, mb2.y + mb2.height * 0.35);
  await q.tap('[data-act=moveHere]');
  const C2 = Number(await text(q, '#center'));
  check(C2 < 200, `move me here updates distances (${C2})`);
  // set a green on an unmapped hole
  await q.tap('#next'); await q.tap('#next');
  await q.waitForTimeout(300);
  const pt = await q.evaluate(() => {
    const path = document.querySelector('#ov path[stroke-dasharray]'), r = document.getElementById('map').getBoundingClientRect();
    for (let l = 0; l < path.getTotalLength(); l += 4) { const z = path.getPointAtLength(l); if (z.x > 30 && z.y > 100 && z.x < r.width - 30 && z.y < r.height - 70) return { x: r.left + z.x, y: r.top + z.y }; }
    return null;
  });
  check(!!pt, 'hole 3 shows candidate greens to pick');
  if (pt) {
    await q.touchscreen.tap(pt.x, pt.y);
    await q.tap('[data-act=setGreen]');
    check(/\d/.test(await text(q, '#center')), 'Set as green gives distances on hole 3');
  }
  await shot(q, `${name}-dark`);
  check(!e2.length, `no page errors in test mode ${e2.join(' | ')}`);
  await ctx2.close();
}

(async () => {
  await new Promise(r => server.listen(0, r));
  const base = `http://localhost:${server.address().port}/index.html`;
  const browser = await webkit.launch();
  try { for (const d of DEVICES) await run(browser, d, base); }
  finally { await browser.close(); server.close(); }
  console.log(failures ? `\n${failures} check(s) failed` : '\nall checks passed');
  process.exit(failures ? 1 : 0);
})();
