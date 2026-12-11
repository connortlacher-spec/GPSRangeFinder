{
'use strict';
const G = window.Geo;
const $ = id => document.getElementById(id);
const esc = s => String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

// ---------- storage ----------
const store = {
  get(k, d) { try { const v = localStorage.getItem('rf.' + k); return v ? JSON.parse(v) : d; } catch (e) { return d; } },
  set(k, v) { try { localStorage.setItem('rf.' + k, JSON.stringify(v)); } catch (e) { toast('Storage is full; this was not saved'); } },
  del(k) { try { localStorage.removeItem('rf.' + k); } catch (e) {} }
};

const S = {
  settings: Object.assign({ units: 'yd', autoAdvance: true, keepAwake: true }, store.get('settings', {})),
  pos: null,          // {p:[lat,lon], acc, t}
  geoErr: null,
  course: null,
  hole: 1,
  round: null,        // {courseId, hole, scores:{n:{s,p}}, started}
  target: null,
  shot: null,         // [lat,lon] where the shot was marked
  follow: true,
  framedFrom: null,
  bundled: [],
  demo: /[?&]demo\b/.test(location.search) || location.hash === '#demo'
};

const fmt = m => m == null || !isFinite(m) ? '–' : String(Math.round(S.settings.units === 'yd' ? m * G.YD : m));
const unitName = () => S.settings.units === 'yd' ? 'yards' : 'meters';
const ux = () => S.settings.units === 'yd' ? 'y' : 'm';

let toastTimer;
function toast(msg) {
  const t = $('toast'); t.textContent = msg; t.hidden = false;
  clearTimeout(toastTimer); toastTimer = setTimeout(() => { t.hidden = true; }, 2600);
}
function buzz(ms) { try { navigator.vibrate && navigator.vibrate(ms || 15); } catch (e) {} }

// ---------- location ----------
let watchId = null, demoTimer = null;
function startGPS() {
  if (S.demo) return startDemo();
  if (!('geolocation' in navigator)) { S.geoErr = 'unsupported'; onPos(); return; }
  if (watchId != null) return;
  try {
    watchId = navigator.geolocation.watchPosition(p => {
      S.geoErr = null;
      const raw = [p.coords.latitude, p.coords.longitude], acc = p.coords.accuracy;
      // Steady the number while standing still: blend fixes that fall inside the accuracy circle.
      let pt = raw;
      if (S.pos && Date.now() - S.pos.t < 15000 && G.dist(S.pos.p, raw) < Math.max(4, Math.min(acc, 12))) {
        pt = [S.pos.p[0] + (raw[0] - S.pos.p[0]) * 0.35, S.pos.p[1] + (raw[1] - S.pos.p[1]) * 0.35];
      }
      S.pos = { p: pt, acc, t: Date.now() };
      onPos();
    }, e => {
      S.geoErr = e.code === 1 ? 'denied' : (e.code === 3 ? 'timeout' : 'unavailable');
      onPos();
    }, { enableHighAccuracy: true, maximumAge: 2000, timeout: 20000 });
  } catch (e) { S.geoErr = 'unavailable'; onPos(); }
}
function stopGPS() {
  if (watchId != null) { navigator.geolocation.clearWatch(watchId); watchId = null; }
}

// Demo: walks the first mapped holes of Esplanade at Azario (or the open course) so the app can be tried at home.
function startDemo() {
  if (demoTimer) return;
  const run = async () => {
    const c = S.course && S.course.holes.some(h => h.green && h.tees.length) ? S.course : await loadBundled('esplanade-at-azario');
    const path = [];
    for (const h of c.holes) {
      if (!h.green || !h.tees.length) continue;
      const t = G.backTee(h), g = h.green.center, P = G.proj(t), v = P.to(g);
      for (let i = 0; i <= 40; i++) path.push(P.from([v[0] * i / 40 * 0.97 + Math.sin(i / 6) * 6, v[1] * i / 40 * 0.97]));
      for (let i = 0; i < 8; i++) path.push(g);
    }
    let i = 0;
    S.pos = { p: path[0], acc: 4, t: Date.now() }; onPos();
    demoTimer = setInterval(() => {
      i = (i + 1) % path.length;
      S.pos = { p: path[i], acc: 3 + (i % 5), t: Date.now() };
      onPos();
    }, 1000);
  };
  run();
}

function gpsQuality() {
  if (S.geoErr === 'denied') return { cls: 'bad', text: 'Location off' };
  if (!S.pos) return { cls: '', text: S.geoErr ? 'No GPS' : 'GPS…' };
  if (Date.now() - S.pos.t > 20000) return { cls: 'bad', text: 'GPS lost' };
  const a = S.pos.acc, s = '±' + fmt(a) + ' ' + ux();
  if (a <= 10) return { cls: 'good', text: s };
  if (a <= 25) return { cls: 'fair', text: s + ' fair' };
  return { cls: 'bad', text: s + ' weak' };
}

function onPos() {
  const q = gpsQuality();
  if (!$('home').hidden) renderHomeGPS();
  if (!$('round').hidden) {
    const b = $('gpsBadge'); b.textContent = q.text; b.className = 'chip gps ' + q.cls;
    b.setAttribute('aria-label', 'GPS accuracy ' + q.text);
    if (S.pos && S.course) {
      autoAdvance();
      if (S.follow && S.framedFrom && G.dist(S.framedFrom, S.pos.p) > 25 && onHole()) frame();
    }
    renderRound();
  }
}
setInterval(() => { if (!$('round').hidden) { const q = gpsQuality(); const b = $('gpsBadge'); b.textContent = q.text; b.className = 'chip gps ' + q.cls; } }, 5000);

// ---------- courses ----------
async function fetchJSON(url) {
  const r = await fetch(url);
  if (!r.ok) throw new Error(r.status);
  return r.json();
}
async function loadBundledIndex() {
  try { S.bundled = await fetchJSON('courses/index.json'); } catch (e) { S.bundled = []; }
}
const cache = {};
async function loadBundled(id) {
  if (cache[id]) return cache[id];
  const meta = S.bundled.find(b => b.id === id) || { file: id + '.json' };
  const c = G.fromPack(await fetchJSON('courses/' + meta.file));
  c.id = id;
  return (cache[id] = c);
}
function savedCourses() { return store.get('courses', {}); }
async function loadCourse(id) {
  let c;
  const saved = savedCourses()[id];
  if (saved) c = JSON.parse(JSON.stringify(saved));
  else c = JSON.parse(JSON.stringify(await loadBundled(id)));
  applySetup(c);
  return c;
}
// Greens/tees the golfer set up on the course, layered over the course data.
function applySetup(c) {
  const setup = store.get('setup.' + c.id, {});
  const pool = c.spareGreens || [];
  for (const h of c.holes) {
    const s = setup[h.number];
    if (!s) continue;
    if (s.green === null) { if (h.green && h.green.outline.length) pool.push(h.green); h.green = null; }
    else if (s.green) {
      const i = pool.findIndex(g => g.id === s.green.id); if (i >= 0) pool.splice(i, 1);
      h.green = s.green;
    }
    if (s.tee && !h.tees.length) h.tees = [s.tee];
  }
  c.spareGreens = pool;
}
function saveSetup(n, patch) {
  const k = 'setup.' + S.course.id, setup = store.get(k, {});
  setup[n] = Object.assign(setup[n] || {}, patch);
  store.set(k, setup);
}

// OpenStreetMap via Overpass
const OVERPASS = ['https://overpass-api.de/api/interpreter', 'https://overpass.kumi.systems/api/interpreter', 'https://maps.mail.ru/osm/tools/overpass/api/interpreter'];
async function overpass(q) {
  let last;
  for (const url of OVERPASS) {
    try {
      const ctl = new AbortController(); const t = setTimeout(() => ctl.abort(), 30000);
      const r = await fetch(url, { method: 'POST', body: 'data=' + encodeURIComponent(q), headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, signal: ctl.signal });
      clearTimeout(t);
      if (r.ok) return await r.json();
      last = new Error('HTTP ' + r.status);
    } catch (e) { last = e; }
  }
  throw last || new Error('offline');
}
async function findNearby() {
  const st = $('findStatus'), list = $('foundList');
  if (!S.pos) { st.textContent = S.geoErr === 'denied' ? 'Turn on location first (see above).' : 'Waiting for your location…'; return; }
  st.textContent = 'Searching OpenStreetMap…'; list.innerHTML = '';
  try {
    const [la, lo] = S.pos.p;
    const j = await overpass(`[out:json][timeout:25];(way["leisure"="golf_course"](around:25000,${la},${lo});relation["leisure"="golf_course"](around:25000,${la},${lo}););out tags center bb;`);
    const items = (j.elements || []).filter(e => e.center && e.bounds).map(e => ({
      id: 'osm-' + e.type + '-' + e.id, name: (e.tags && e.tags.name) || 'Golf course', center: [e.center.lat, e.center.lon], bounds: e.bounds
    })).filter(x => !S.bundled.some(b => b.name === x.name));
    items.forEach(x => { x.d = G.dist(S.pos.p, x.center); });
    items.sort((a, b) => a.d - b.d);
    S.found = items.slice(0, 25);
    st.textContent = items.length ? '' : 'No golf courses mapped within 25 km.';
    list.innerHTML = S.found.map((x, i) => `<li><button type="button" data-found="${i}"><span class="nm">${esc(x.name)}<span class="sub">OpenStreetMap</span></span><span class="km">${(x.d / 1609.34).toFixed(1)} mi</span><span class="go">›</span></button></li>`).join('');
  } catch (e) {
    st.textContent = 'Couldn’t reach the course map server. Check your signal and try again.';
  }
}
async function downloadCourse(x) {
  const st = $('findStatus');
  st.textContent = 'Downloading ' + x.name + '…';
  const b = x.bounds, pad = 0.0015;
  const bb = `${b.minlat - pad},${b.minlon - pad},${b.maxlat + pad},${b.maxlon + pad}`;
  try {
    const j = await overpass(`[out:json][timeout:60];(way["golf"~"^(hole|green|tee|bunker|water_hazard|lateral_water_hazard)$"](${bb});way["natural"="water"](${bb}););out geom;`);
    const c = G.fromOverpass({ id: x.id, name: x.name, center: x.center }, j);
    const all = savedCourses(); all[c.id] = c; store.set('courses', all);
    st.textContent = '';
    return c.id;
  } catch (e) {
    st.textContent = 'Download failed. Check your signal and try again.';
    return null;
  }
}

// ---------- home ----------
function renderHomeGPS() {
  const line = $('gpsLine');
  $('permHelp').hidden = S.geoErr !== 'denied' && S.geoErr !== 'unsupported';
  if (S.demo) line.textContent = 'Demo walk: simulated GPS on Esplanade at Azario';
  else if (S.geoErr === 'denied') line.textContent = 'Location permission is off';
  else if (S.geoErr === 'unsupported') line.textContent = 'This browser can’t share your location';
  else if (!S.pos) line.textContent = 'Finding your location…';
  else line.textContent = 'GPS ready · ' + gpsQuality().text;
  renderCourseList();
}
function renderCourseList() {
  const saved = savedCourses();
  const items = S.bundled.map(b => ({ id: b.id, name: b.name, sub: b.sub || 'Saved on this phone', center: b.center }))
    .concat(Object.values(saved).map(c => ({ id: c.id, name: c.name, sub: 'Downloaded from OpenStreetMap', center: c.center })));
  if (S.pos) items.forEach(x => { x.d = G.dist(S.pos.p, x.center); });
  items.sort((a, b) => (a.d ?? 1e9) - (b.d ?? 1e9));
  const near = items[0] && items[0].d != null && items[0].d < 2500;
  $('courseList').innerHTML = items.map((x, i) => `<li><button type="button" class="${i === 0 && near ? 'here' : ''}" data-course="${esc(x.id)}"><span class="nm">${esc(x.name)}<span class="sub">${i === 0 && near ? 'You’re here · ' : ''}${esc(x.sub)}</span></span>${x.d != null ? `<span class="km">${(x.d / 1609.34).toFixed(1)} mi</span>` : ''}<span class="go">›</span></button></li>`).join('');
  const r = S.round;
  const rb = $('resumeBtn');
  rb.hidden = !r;
  if (r) rb.textContent = `Resume round · ${r.courseName || ''} · Hole ${r.hole}`;
}
function showHome() {
  $('round').hidden = true; $('home').hidden = false;
  releaseWake();
  renderHomeGPS();
}

// ---------- round ----------
let map, layers = {}, tileLayer;
function initMap() {
  if (map) return;
  map = L.map('map', { zoomControl: false, rotate: true, bearing: 0, touchRotate: false, rotateControl: false, shiftKeyRotate: false,
    attributionControl: true, zoomSnap: 0, maxZoom: 21, minZoom: 3, tap: false, inertia: true });
  map.attributionControl.setPrefix(false);
  window.__rf = { map, S };
  tileLayer = L.tileLayer('https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}', {
    maxNativeZoom: 19, maxZoom: 21, crossOrigin: true, attribution: '© Esri, Maxar · © OpenStreetMap'
  }).addTo(map);
  layers.course = L.layerGroup().addTo(map);
  layers.hole = L.layerGroup().addTo(map);
  layers.tgt = L.layerGroup().addTo(map);
  layers.me = L.layerGroup().addTo(map);
  map.on('click', e => setTarget([e.latlng.lat, e.latlng.lng]));
  const off = () => { S.follow = false; $('recenterBtn').hidden = false; };
  map.on('dragstart', off);
  map.getContainer().addEventListener('touchstart', e => { if (e.touches.length > 1) off(); }, { passive: true });
  map.getContainer().addEventListener('wheel', off, { passive: true });
}

function currentHole() { return S.course && S.course.holes.find(h => h.number === S.hole); }
function holeGreen(h) { return h && h.green; }
// Is the golfer playing this hole (rather than miles away at home)?
function onHole() {
  const h = currentHole(), g = holeGreen(h);
  return S.pos && g && G.dist(S.pos.p, g.center) < 750;
}
function fromPoint() {
  const h = currentHole();
  if (onHole()) return S.pos.p;
  return G.backTee(h) || (S.pos && S.pos.p);
}

async function startRound(id, resume) {
  const c = await loadCourse(id);
  S.course = c;
  if (resume && S.round && S.round.courseId === id) S.hole = S.round.hole;
  else {
    S.hole = G.initialHole(S.pos && G.dist(S.pos.p, c.center) < 3000 ? S.pos.p : null, c.holes);
    S.round = { courseId: id, courseName: c.name, hole: S.hole, scores: {}, started: Date.now() };
    store.set('round', S.round);
  }
  S.target = null; S.shot = store.get('shot', null); S.follow = true;
  $('home').hidden = true; $('round').hidden = false;
  $('courseName').textContent = c.name;
  $('attrib').textContent = (c.note ? c.note + ' ' : '') + (c.attribution || '') + ' Imagery © Esri, Maxar, Earthstar Geographics.';
  initMap();
  map.invalidateSize();
  drawCourse();
  setHole(S.hole, true);
  requestWake();
}
function startFree() {
  S.course = { id: 'free', name: 'Measure anywhere', holes: [], hazards: [], spareGreens: [], attribution: '' };
  S.round = null; S.target = null; S.follow = true;
  $('home').hidden = true; $('round').hidden = false;
  $('courseName').textContent = 'Tap the map to measure';
  initMap(); map.invalidateSize();
  layers.course.clearLayers(); layers.hole.clearLayers(); layers.tgt.clearLayers();
  map.setBearing(0);
  if (S.pos) map.setView(S.pos.p, 17); else map.setView([39.5, -98.35], 4);
  renderRound();
}

let bannerTimer;
function banner(msg) {
  const b = $('banner'); b.textContent = msg; b.hidden = false;
  clearTimeout(bannerTimer); bannerTimer = setTimeout(() => { b.hidden = true; }, 9000);
}
$('banner').addEventListener('click', () => { $('banner').hidden = true; });

function drawCourse() {
  layers.course.clearLayers();
  const c = S.course;
  for (const z of c.hazards || []) {
    L.polygon(z.outline, { color: z.kind === 'water' ? '#4fb3ff' : '#f0d9a0', weight: 1, opacity: .55, fillOpacity: .06, interactive: false }).addTo(layers.course);
  }
  for (const g of c.spareGreens || []) L.polygon(g.outline, { color: '#fff', weight: 1, opacity: .45, dashArray: '3 4', fillOpacity: 0, interactive: false }).addTo(layers.course);
}

const flagIcon = L.divIcon({ className: '', iconSize: [30, 30], iconAnchor: [6, 28],
  html: '<svg class="pin-flag" viewBox="0 0 30 30"><path d="M6 28V3" stroke="#fff" stroke-width="2.6" stroke-linecap="round"/><path d="M7 3l16 5.5L7 14z" fill="#ff4b3e" stroke="#fff" stroke-width="1.2"/></svg>' });
const label = (p, text, cls) => L.marker(p, { interactive: false, keyboard: false, icon: L.divIcon({ className: '', iconSize: [0, 0], html: `<span class="dlabel ${cls || ''}">${esc(text)}</span>` }) });

function setHole(n, initial) {
  const c = S.course;
  const h = c.holes.find(x => x.number === n) || c.holes[0];
  if (!h) return;
  S.hole = h.number; S.target = null;
  if (S.round) { S.round.hole = S.hole; store.set('round', S.round); }
  layers.hole.clearLayers();
  const g = holeGreen(h);
  for (const other of c.holes) {
    if (other.green && other.green.outline.length) L.polygon(other.green.outline, { color: '#fff', weight: other === h ? 3 : 1, opacity: other === h ? 1 : .5, fillColor: '#5fd38a', fillOpacity: other === h ? .18 : 0, interactive: false }).addTo(layers.hole);
  }
  if (g) L.marker(g.center, { icon: flagIcon, interactive: false, keyboard: false }).addTo(layers.hole);
  for (const t of h.tees || []) L.circleMarker(t, { radius: 4, color: '#fff', weight: 2, fillColor: '#111', fillOpacity: 1, interactive: false }).addTo(layers.hole);
  S.follow = true; $('recenterBtn').hidden = true;
  renderRound();
  frame();
  if (!initial) buzz(20);
}

function frame() {
  if (!map) return;
  const h = currentHole(), g = holeGreen(h);
  const size = map.getSize(), cardH = $('card').offsetHeight, topH = 62;
  document.documentElement.style.setProperty('--card-h', cardH + 'px');
  if (!g) {
    const p = (S.pos && S.course && G.dist(S.pos.p, S.course.center) < 3000) ? S.pos.p : (h && h.tees[0]) || S.course.center;
    map.setBearing(0);
    map.setView(p, h && h.tees[0] ? 17.3 : 16.3, { animate: false });
    map.panBy([0, (cardH - topH) / 2], { animate: false });
    S.framedFrom = S.pos ? S.pos.p : null;
    return;
  }
  const from = fromPoint() || g.center;
  const d = Math.max(60, G.dist(from, g.center));
  const brg = d > 15 ? G.bearing(from, g.center) : 0;
  const availH = Math.max(160, size.y - cardH - topH - 70);
  const availW = Math.max(160, size.x - 40);
  const lat = g.center[0];
  const mpp = 156543.034 * Math.cos(lat * Math.PI / 180);
  let z = Math.log2(mpp * availH / (d + 40));
  z = Math.min(z, Math.log2(mpp * availW / 110)); // keep ~100 m of width in view
  z = Math.max(15, Math.min(19.6, z));
  map.setBearing(-brg);
  map.setView(G.midpoint(from, g.center), z, { animate: false });
  map.panBy([0, (cardH - topH) / 2], { animate: false });
  S.framedFrom = S.pos ? S.pos.p : null;
}

function setTarget(p) {
  if (!S.course) return;
  S.target = p;
  renderRound();
}

function renderRound() {
  if ($('round').hidden || !S.course) return;
  const h = currentHole(), g = holeGreen(h), free = S.course.id === 'free';
  const me = S.pos && S.pos.p;
  const from = me || (h && G.backTee(h));
  $('card').classList.toggle('free', free);
  $('prevBtn').disabled = free || !S.course.holes.length || S.course.holes[0].number === S.hole;
  $('nextBtn').disabled = free || !S.course.holes.length || S.course.holes[S.course.holes.length - 1].number === S.hole;
  if (free) {
    $('holeNum').textContent = 'Measure';
    $('holeMeta').textContent = 'tap anywhere';
  } else if (h) {
    $('holeNum').textContent = 'Hole ' + h.number;
    const meta = [];
    if (h.par) meta.push('Par ' + h.par);
    const card = h.yards && h.yards.length ? (S.settings.units === 'yd' ? Math.max(...h.yards) : Math.round(Math.max(...h.yards) / G.YD)) : null;
    if (card) meta.push(card + ' ' + ux());
    $('holeMeta').textContent = meta.join(' · ');
  }

  const q = gpsQuality(), gb = $('gpsBadge');
  gb.textContent = q.text; gb.className = 'chip gps ' + q.cls; gb.setAttribute('aria-label', 'GPS accuracy ' + q.text);

  // F/C/B
  const fcb = $('fcb');
  $('fcb').hidden = free;
  $('setGreenHint').hidden = free || !!g || !!S.target;
  if (!free && g && from) {
    const d = G.greenDistances(from, g);
    $('dC').textContent = fmt(d.center); $('dF').textContent = fmt(d.front); $('dB').textContent = fmt(d.back);
    fcb.classList.toggle('est', !d.measured);
    fcb.classList.toggle('dim', !me || !onHole());
    fcb.setAttribute('aria-label', `${fmt(d.center)} ${unitName()} to the center, ${fmt(d.front)} to the front, ${fmt(d.back)} to the back` + (!onHole() ? ', measured from the tee' : ''));
  } else {
    ['dC', 'dF', 'dB'].forEach(i => { $(i).textContent = '–'; });
    fcb.classList.remove('est');
    fcb.hidden = free || !g;
  }
  document.querySelector('.fcb .center .lab').firstChild.textContent = (g && me && onHole()) ? 'center ' : (g ? 'center from tee ' : 'center ');
  document.querySelector('.fcb .center .u').textContent = unitName();

  // Target
  layers.tgt && layers.tgt.clearLayers();
  const tr = $('targetRow');
  tr.hidden = !S.target;
  if (S.target) {
    const t = S.target;
    const origin = me || from;
    $('dT').textContent = origin ? fmt(G.dist(origin, t)) : '–';
    $('tgRest').hidden = !g;
    if (g) $('dTG').textContent = fmt(G.dist(t, g.center));
    $('setGreenBtn').hidden = free || (!!g && !S.resetting);
    const tm = L.marker(t, { draggable: true, keyboard: false, icon: L.divIcon({ className: '', iconSize: [34, 34], iconAnchor: [17, 17], html: '<div class="pin-tgt"></div>' }) });
    tm.on('drag', e => { const ll = e.target.getLatLng(); S.target = [ll.lat, ll.lng]; renderTargetOnly(); });
    tm.on('dragend', () => renderRound());
    tm.addTo(layers.tgt);
    drawTargetLines();
  }
  if (!S.target && g && from) {
    L.polyline([from, g.center], { color: '#fff', weight: 2, opacity: .7, dashArray: '6 8', interactive: false }).addTo(layers.tgt);
  }

  // Hazards
  const hzEl = $('hazards');
  if (!free && g && from) {
    const list = G.hazardsAhead(from, g.center, S.course.hazards).slice(0, 4);
    const side = { L: 'left', C: 'in line', R: 'right' };
    hzEl.innerHTML = list.length ? list.map(x => `<span class="hz ${x.hazard.kind}" aria-label="${x.hazard.kind} ${side[x.side]}: ${fmt(x.reach)} to reach, ${fmt(x.carry)} to carry"><i></i>${x.hazard.kind === 'water' ? 'Water' : 'Bunker'} ${x.side} <b>${fmt(x.reach)}</b> · carry <b>${fmt(x.carry)}</b></span>`).join('') : '<span class="hz none">No bunkers or water in play</span>';
  } else hzEl.innerHTML = '';
  hzEl.hidden = !!S.target;

  // Me + shot
  layers.me.clearLayers();
  if (me) {
    if (S.pos.acc > 8) L.circle(me, { radius: S.pos.acc, color: '#2f8cff', weight: 1, fillOpacity: .12, interactive: false }).addTo(layers.me);
    L.marker(me, { interactive: false, keyboard: false, icon: L.divIcon({ className: '', iconSize: [22, 22], html: '<div class="pin-me"></div>' }) }).addTo(layers.me);
  }
  const sb = $('shotBtn');
  if (S.shot) {
    L.marker(S.shot, { interactive: false, keyboard: false, icon: L.divIcon({ className: '', iconSize: [14, 14], html: '<div class="pin-shot"></div>' }) }).addTo(layers.me);
    if (me) L.polyline([S.shot, me], { color: '#fff', weight: 2, opacity: .9, interactive: false }).addTo(layers.me);
    sb.classList.add('live');
    sb.textContent = me ? `Shot ${fmt(G.dist(S.shot, me))} · done` : 'Shot · done';
  } else { sb.classList.remove('live'); sb.textContent = 'Mark shot'; }
  sb.hidden = free;
  $('scoreBtn').hidden = free;
  const sc = S.round && S.round.scores[S.hole];
  $('scoreBtn').textContent = sc && sc.s ? `Score ${sc.s}` : 'Score';
  requestAnimationFrame(() => document.documentElement.style.setProperty('--card-h', $('card').offsetHeight + 'px'));
}

function drawTargetLines() {
  const h = currentHole(), g = holeGreen(h), t = S.target;
  const origin = (S.pos && S.pos.p) || G.backTee(h);
  if (origin) {
    L.polyline([origin, t], { color: '#ffd23f', weight: 3, opacity: .95, interactive: false }).addTo(layers.tgt);
    label(G.midpoint(origin, t), fmt(G.dist(origin, t)), 'y').addTo(layers.tgt);
  }
  if (g) {
    L.polyline([t, g.center], { color: '#fff', weight: 3, opacity: .9, interactive: false }).addTo(layers.tgt);
    label(G.midpoint(t, g.center), fmt(G.dist(t, g.center))).addTo(layers.tgt);
  }
}
function renderTargetOnly() {
  const h = currentHole(), g = holeGreen(h), t = S.target;
  const origin = (S.pos && S.pos.p) || G.backTee(h);
  layers.tgt.eachLayer(l => { if (!(l instanceof L.Marker && l.dragging)) layers.tgt.removeLayer(l); });
  drawTargetLines();
  $('dT').textContent = origin ? fmt(G.dist(origin, t)) : '–';
  if (g) $('dTG').textContent = fmt(G.dist(t, g.center));
}

// ---------- green setup ----------
function setGreenAtTarget() {
  const h = currentHole(); if (!h || !S.target) return;
  const c = S.course;
  const snap = G.snapGreen(S.target, c.spareGreens || []);
  let green;
  if (snap) {
    green = snap;
    c.spareGreens = c.spareGreens.filter(g => g !== snap);
  } else green = { id: 'tap/' + h.number + '/' + Date.now(), outline: [], center: S.target };
  if (h.green && h.green.outline.length && h.green !== green) c.spareGreens.push(h.green);
  h.green = green;
  saveSetup(h.number, { green });
  S.resetting = false;
  S.target = null;
  drawCourse();
  setHole(h.number);
  toast(snap ? `Green set for hole ${h.number} (outline found)` : `Green center set for hole ${h.number}`);
  buzz(30);
}
function resetGreen() {
  const h = currentHole(); if (!h) return;
  if (h.green && h.green.outline.length) S.course.spareGreens.push(h.green);
  h.green = null;
  saveSetup(h.number, { green: null });
  S.resetting = true;
  closeSheets(); drawCourse(); setHole(h.number);
  toast('Tap the middle of the right green');
}

// ---------- shots ----------
function shotTap() {
  if (!S.pos) { toast('Waiting for GPS'); return; }
  if (!S.shot) {
    S.shot = S.pos.p; store.set('shot', S.shot);
    const h = currentHole();
    if (h && !h.tees.length) { h.tees = [S.pos.p]; saveSetup(h.number, { tee: S.pos.p }); }
    toast('Shot marked. Walk to your ball, then tap again.');
  } else {
    const d = G.dist(S.shot, S.pos.p);
    S.shot = null; store.del('shot');
    const shots = store.get('shots', []); shots.push({ d: Math.round(d), hole: S.hole, course: S.course.id, t: Date.now() }); store.set('shots', shots.slice(-200));
    toast(`That shot went ${fmt(d)} ${unitName()}`);
  }
  buzz(25);
  renderRound();
}

// ---------- auto advance ----------
const tracker = G.makeTracker();
function autoAdvance() {
  if (!S.settings.autoAdvance || !S.course || !S.course.holes.length || !S.pos) return;
  const n = tracker.update(S.pos.p, S.hole, S.course.holes, Date.now());
  if (n) { setHole(n); toast('Hole ' + n); }
}
function manualHole(n) { tracker.manual(Date.now()); setHole(n); }
function step(d) {
  const hs = S.course.holes, i = hs.findIndex(h => h.number === S.hole);
  const j = i + d;
  if (j >= 0 && j < hs.length) manualHole(hs[j].number);
}

// ---------- wake lock ----------
let wake = null;
async function requestWake() {
  if (!S.settings.keepAwake || !('wakeLock' in navigator) || document.hidden) return;
  try { wake = await navigator.wakeLock.request('screen'); wake.addEventListener('release', () => { wake = null; }); } catch (e) { wake = null; }
}
function releaseWake() { if (wake) { wake.release().catch(() => {}); wake = null; } }
document.addEventListener('visibilitychange', () => {
  // Save battery: no GPS while the app is in the background.
  if (document.hidden) { if (!S.demo) stopGPS(); return; }
  startGPS();
  if (!$('round').hidden) { requestWake(); if (map) map.invalidateSize(); }
});

// ---------- sheets ----------
function openSheet(id) {
  closeSheets(true);
  $('scrim').hidden = false; $(id).hidden = false;
  const f = $(id).querySelector('[data-close]'); f && f.focus({ preventScroll: true });
}
function closeSheets(silent) {
  for (const s of document.querySelectorAll('.sheet')) s.hidden = true;
  $('scrim').hidden = true;
}
$('scrim').addEventListener('click', () => closeSheets());
document.querySelectorAll('[data-close]').forEach(b => b.addEventListener('click', () => closeSheets()));

let scoreHole = null;
function renderScore() {
  const c = S.course, r = S.round; if (!c || !r) return;
  const n = scoreHole || S.hole, h = c.holes.find(x => x.number === n) || {};
  const sc = r.scores[n] || {};
  $('scoreTitle').textContent = `Hole ${n}` + (h.par ? ` · Par ${h.par}` : '');
  $('sVal').textContent = sc.s || '–'; $('pVal').textContent = sc.p != null ? sc.p : '–';
  let tot = 0, par = 0, putts = 0, played = 0;
  $('cardGrid').innerHTML = c.holes.map(x => {
    const s = r.scores[x.number] || {};
    if (s.s) { tot += s.s; played++; putts += s.p || 0; if (x.par) par += x.par; }
    const diff = s.s && x.par ? Math.max(-2, Math.min(1, s.s - x.par)) : 0;
    return `<button type="button" data-sh="${x.number}" class="${x.number === n ? 'cur' : ''} u${diff}" aria-label="Hole ${x.number}${x.par ? ' par ' + x.par : ''}${s.s ? ', ' + s.s + ' strokes' : ''}"><small>${x.number}${x.par ? ' · ' + x.par : ''}</small><b>${s.s || '·'}</b></button>`;
  }).join('');
  const toPar = tot - par;
  $('totals').textContent = played ? `${tot} through ${played} · ${toPar === 0 ? 'Even' : (toPar > 0 ? '+' + toPar : toPar)} · ${putts} putts` : 'No scores yet. First tap of + enters par.';
}
function bump(k, d) {
  const n = scoreHole || S.hole, r = S.round, h = S.course.holes.find(x => x.number === n) || {};
  const sc = r.scores[n] || (r.scores[n] = {});
  if (k === 's') sc.s = sc.s ? Math.max(1, sc.s + d) : (d > 0 ? (h.par || 4) : 0) || undefined;
  else sc.p = Math.max(0, (sc.p == null ? (d > 0 ? 1 : 0) : sc.p + d));
  if (k === 's' && !sc.s) delete sc.s;
  store.set('round', r); buzz(10);
  renderScore(); renderRound();
}

function renderHoleGrid() {
  $('holeGrid').innerHTML = S.course.holes.map(h => `<button type="button" data-goto="${h.number}" class="${h.number === S.hole ? 'cur' : ''}">${h.number}<small>${h.par ? 'Par ' + h.par : (h.green ? '' : 'set up')}</small></button>`).join('');
}

function renderMenu() {
  document.querySelectorAll('#unitSeg button').forEach(b => b.classList.toggle('on', b.dataset.u === S.settings.units));
  $('autoAdv').checked = S.settings.autoAdvance;
  $('keepAwake').checked = S.settings.keepAwake;
  const h = currentHole();
  $('resetGreenBtn').hidden = !h || !h.green || S.course.id === 'free';
  $('offlineBtn').hidden = S.course.id === 'free';
  $('endBtn').hidden = S.course.id === 'free';
}

// Save satellite tiles over the course so it works with no signal.
async function saveOffline() {
  const st = $('offlineStatus'), c = S.course;
  const pts = [c.center];
  for (const h of c.holes) { if (h.green) pts.push(h.green.center); for (const t of h.tees) pts.push(t); }
  for (const g of c.spareGreens || []) pts.push(g.center);
  for (const z of c.hazards || []) pts.push(z.outline[0]);
  let s = Math.min(...pts.map(p => p[0])), n = Math.max(...pts.map(p => p[0])), w = Math.min(...pts.map(p => p[1])), e = Math.max(...pts.map(p => p[1]));
  if (pts.length < 3) { s -= .008; n += .008; w -= .01; e += .01; } else { s -= .0015; n += .0015; w -= .0015; e += .0015; }
  const urls = [];
  const tx = (lon, z) => Math.floor((lon + 180) / 360 * 2 ** z);
  const ty = (lat, z) => { const r = lat * Math.PI / 180; return Math.floor((1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2 * 2 ** z); };
  for (let z = 15; z <= 19; z++) for (let x = tx(w, z); x <= tx(e, z); x++) for (let y = ty(n, z); y <= ty(s, z); y++)
    urls.push(`https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/${z}/${y}/${x}`);
  if (urls.length > 4000) { st.textContent = 'This area is too large to save.'; return; }
  let done = 0, fail = 0;
  st.textContent = `Saving 0 of ${urls.length} map pieces…`;
  const queue = urls.slice();
  const worker = async () => {
    while (queue.length) {
      const u = queue.shift();
      try { const r = await fetch(u, { mode: 'cors' }); if (!r.ok) fail++; } catch (e) { fail++; }
      done++;
      if (done % 10 === 0 || done === urls.length) st.textContent = `Saving ${done} of ${urls.length} map pieces…`;
    }
  };
  await Promise.all([1, 2, 3, 4, 5, 6].map(worker));
  st.textContent = fail ? `Saved ${done - fail} of ${urls.length}. ${fail} failed; try again with better signal.` : `Saved. ${c.name} will show with no signal.`;
}

// ---------- events ----------
document.addEventListener('click', e => {
  const b = e.target.closest('button'); if (!b) return;
  if (b.dataset.course) startRound(b.dataset.course, S.round && S.round.courseId === b.dataset.course);
  else if (b.dataset.found != null) {
    const x = S.found[+b.dataset.found];
    b.disabled = true;
    downloadCourse(x).then(id => { b.disabled = false; if (id) { renderCourseList(); startRound(id); } });
  }
  else if (b.dataset.goto) { closeSheets(); manualHole(+b.dataset.goto); }
  else if (b.dataset.sh) { scoreHole = +b.dataset.sh; renderScore(); }
  else if (b.dataset.k) bump(b.dataset.k, +b.dataset.d);
  else if (b.dataset.u) { S.settings.units = b.dataset.u; store.set('settings', S.settings); renderMenu(); renderRound(); }
});
$('resumeBtn').addEventListener('click', () => S.round && startRound(S.round.courseId, true));
$('findBtn').addEventListener('click', findNearby);
$('freeBtn').addEventListener('click', startFree);
$('demoBtn').addEventListener('click', () => { S.demo = true; S.geoErr = null; stopGPS(); startDemo(); renderHomeGPS(); });
$('backBtn').addEventListener('click', showHome);
$('prevBtn').addEventListener('click', () => step(-1));
$('nextBtn').addEventListener('click', () => step(1));
$('holeInfo').addEventListener('click', () => { if (S.course.holes.length) { renderHoleGrid(); openSheet('holeSheet'); } });
$('recenterBtn').addEventListener('click', () => { S.follow = true; $('recenterBtn').hidden = true; frame(); });
$('clearTgt').addEventListener('click', () => { S.target = null; renderRound(); });
$('setGreenBtn').addEventListener('click', setGreenAtTarget);
$('shotBtn').addEventListener('click', shotTap);
$('scoreBtn').addEventListener('click', () => { scoreHole = null; renderScore(); openSheet('scoreSheet'); });
$('menuBtn').addEventListener('click', () => { renderMenu(); openSheet('menuSheet'); });
$('autoAdv').addEventListener('change', e => { S.settings.autoAdvance = e.target.checked; store.set('settings', S.settings); });
$('keepAwake').addEventListener('change', e => { S.settings.keepAwake = e.target.checked; store.set('settings', S.settings); e.target.checked ? requestWake() : releaseWake(); });
$('resetGreenBtn').addEventListener('click', resetGreen);
$('offlineBtn').addEventListener('click', saveOffline);
$('endBtn').addEventListener('click', () => {
  const b = $('endBtn');
  if (!b.dataset.sure) { b.dataset.sure = 1; b.textContent = 'Tap again to end the round'; setTimeout(() => { delete b.dataset.sure; b.textContent = 'End round'; }, 4000); return; }
  delete b.dataset.sure; b.textContent = 'End round';
  const hist = store.get('history', []); hist.push(S.round); store.set('history', hist.slice(-50));
  S.round = null; store.del('round'); S.shot = null; store.del('shot');
  closeSheets(); showHome();
});

// Swipe the card to change hole.
{
  let x0 = null, y0 = 0;
  const card = $('card');
  card.addEventListener('touchstart', e => { if (e.target.closest('.hazards')) return; x0 = e.touches[0].clientX; y0 = e.touches[0].clientY; }, { passive: true });
  card.addEventListener('touchend', e => {
    if (x0 == null) return;
    const dx = e.changedTouches[0].clientX - x0, dy = e.changedTouches[0].clientY - y0; x0 = null;
    if (Math.abs(dx) > 60 && Math.abs(dx) > Math.abs(dy) * 1.5 && S.course && S.course.holes.length) step(dx < 0 ? 1 : -1);
  }, { passive: true });
}
window.addEventListener('resize', () => { if (map && !$('round').hidden) { map.invalidateSize(); if (S.follow) frame(); } });

// ---------- boot ----------
(async () => {
  const standalone = navigator.standalone || matchMedia('(display-mode: standalone)').matches;
  $('installHint').hidden = standalone || !/iPhone|iPad|iPod/.test(navigator.userAgent);
  S.round = store.get('round', null);
  await loadBundledIndex();
  renderHomeGPS();
  startGPS();
  if ('serviceWorker' in navigator && (location.protocol === 'https:' || location.hostname === 'localhost')) navigator.serviceWorker.register('sw.js').catch(() => {});
  if (S.round) startRound(S.round.courseId, true).catch(() => {});
})();
}
