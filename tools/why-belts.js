/*
  Why the belts of a built base lie where they lie, and what they do. Node, no dependencies.
  why-here.js leaves belts out: a tile of a line is held by the next one. Here the unit is not the tile but

    run      a straight stretch: belts and underground pairs one after another, one way. Moved across its way by one tile, with
             the runs before and after made longer or shorter, it is held on a side by
               contact   an inserter or a drill that works this belt
               splitter  a splitter at its end
               target    the line it runs into from the side has no such place there
               corner    the run before or after cannot be shortened: it is one tile, or its last tile is worked
               taken     something stands there. Belts lying along it are pushed on with it, until one of them is held by its own
                         or something else stands in the way: that is the holder. If the bundle just moves on: slide
               later     what stands there was built more than WAVE minutes later: the side was open then
             and is open otherwise. The classes are those of why-here.js. link: held by its own both ways; wedged: closed both
             ways, one by a holder; leaned: closed, but on some side the bundle could slide; choice: a side is open. For a
             choice speak: every open side makes the belt longer (short), was taken later (later), it lies against something (hug).
    haul     what lies between two pinned tiles (worked by a machine, a joint, a splitter, an end): its length against the
             shortest way there was past what stood when it was laid, and against the way over empty ground
    under    an underground pair: what it passes under, now or before; else what a plain belt there would have caught
    joint    a belt that ends in another from the side: another item on the free lane, or more of the same
    lanes    what each lane carries, how full it lies and how much comes over it, from the save (dump-layout.ps1 -Flow)

  node tools/why-belts.js [x0,y0,x1,y1] [minute]   the whole base or a box
  node tools/why-belts.js <x,y> [minute]           one belt in full
  node tools/why-belts.js [box] --list             a line for each run, the longest first
  node tools/why-belts.js --items                  a line for each item: where it rides, how far, how full
  node tools/why-belts.js --order                  the dependency order: did a maker of what a machine takes stand when it was put up
                                                   (needs a log; makers that were taken down before the save are not seen)
  node tools/why-belts.js --selftest
  Any of them: --base <name or dump.json> [--log <log.jsonl>], as in explain-layout.js.

  Limits: loads are those of the save's last moment, whatever minute is asked for; trees are not known; a way round is looked
  for by one belt alone, the others left where they are; without a log "later" is not known.
*/
const L = require('./explain-layout.js'), { RU, born } = require('./why-here.js'), { ITEM } = require('./find-blocks.js');
const { at, grid, tilesOf, carries, isIns, isBelt, isSplit, isUnder, isDrill, isWell, isMachine, isChest, isPole, isPipe, reach, kindFor, turn, DIRS, inBox } = L;
const WAVE = 1.5, tile = Math.floor, K = (x, y) => tile(x) + ',' + tile(y);
const item = n => ITEM[n] || RU[n] || n, back = d => (d + 8) % 16, laneRate = n => (kindFor(n).speed || .03125) * 240;
const sum = o => Object.values(o || {}).reduce((a, b) => a + b, 0), sorted = c => Object.entries(c).sort((a, b) => b[1] - a[1]);
const add = (o, k, v = 1) => { o[k] = (o[k] || 0) + v; };

/* the belts at a minute with who works them and how they are joined */
function model(W, minute = W.end - .02) {
  const list = at(W, minute), g = grid(list), get = (x, y) => g.get(K(x, y)), belts = list.filter(e => carries(e) && e.d !== undefined);
  const outs = new Map(belts.map(e => [e, []])), ins = new Map(belts.map(e => [e, []])), touch = new Map();
  const work = (x, y, by, how, other) => { const e = get(x, y); if (!e || !carries(e)) return; if (!touch.has(e)) touch.set(e, []); touch.get(e).push({ by, how, other }); };
  for (const e of list) {
    if (e.d === undefined) continue;
    if (isIns(e.n)) { const v = DIRS[e.d], r = reach(e.n), a = [e.x + v[0] * r, e.y + v[1] * r], b = [e.x - v[0] * r, e.y - v[1] * r]; work(...a, e, 'take', get(...b)); work(...b, e, 'give', get(...a)); }
    else if (isDrill(e.n) && !isWell(e.n) && kindFor(e.n).out) { const q = turn(kindFor(e.n).out, e.d); work(e.x + q[0], e.y + q[1], e, 'ore', e); }
  }
  const join = (e, f, how) => { const l = { from: e, to: f, how }; outs.get(e).push(l); ins.get(f).push(l); };
  for (const e of belts) {
    const v = DIRS[e.d];
    if (isUnder(e.n) && e.u === 'input') { for (let i = 1; i <= (kindFor(e.n).under || 5); i++) { const o = get(e.x + v[0] * i, e.y + v[1] * i); if (o && o.n === e.n && o.d === e.d) { if (o.u !== 'input') join(e, o, 'straight'); break; } } continue; }
    for (const f of new Set(ahead(e).map(p => get(...p)))) {
      if (!f || !outs.has(f) || f.d === back(e.d)) continue;
      if (f.d === e.d) { if (!(isUnder(f.n) && f.u === 'output')) join(e, f, 'straight'); }
      else if (!isSplit(f.n)) join(e, f, 'side');
    }
  }
  // a belt nothing enters from behind bends to its only side input
  for (const [f, l] of ins) if (isBelt(f.n) && l.length === 1 && l[0].how === 'side') l[0].how = 'turn';
  return { W, minute, list, g, get, belts, outs, ins, touch, unknown: list.filter(e => carries(e) && e.d === undefined).length };
}
/* the tiles a belt or splitter runs out onto */
function ahead(e) { const v = DIRS[e.d]; return (isSplit(e.n) ? [[-.5, 0], [.5, 0]].map(p => turn(p, e.d)) : [[0, 0]]).map(p => [e.x + p[0] + v[0], e.y + p[1] + v[1]]); }

function runs(M) {
  const of = new Map(), all = [], on = e => M.outs.get(e).find(l => l.how === 'straight' && !isSplit(l.to.n));
  for (const e of M.belts) {
    if (isSplit(e.n) || M.ins.get(e).some(l => l.how === 'straight' && !isSplit(l.from.n))) continue;
    const r = { id: all.length, tiles: [e], d: e.d }; for (let l = on(e); l; l = on(l.to)) r.tiles.push(l.to);
    r.tiles.forEach(t => of.set(t, r)); all.push(r);
  }
  for (const r of all) {
    r.first = r.tiles[0]; r.last = r.tiles[r.tiles.length - 1];
    const i = M.ins.get(r.first).find(l => l.how !== 'side'), o = M.outs.get(r.last)[0];
    r.entry = !i ? 'start' : isSplit(i.from.n) ? 'splitter' : i.how; r.before = i && !isSplit(i.from.n) ? of.get(i.from) : null;
    r.exit = !o ? 'end' : isSplit(o.to.n) ? 'splitter' : o.how; r.target = o ? o.to : null; r.after = r.exit === 'turn' ? of.get(o.to) : null;
    r.sides = r.tiles.flatMap(t => M.ins.get(t).filter(l => l.how === 'side')); r.work = r.tiles.flatMap(t => (M.touch.get(t) || []).map(w => ({ ...w, on: t })));
    r.length = Math.round(Math.abs(r.last.x - r.first.x) + Math.abs(r.last.y - r.first.y)) + 1;
    const a = r.tiles.map(t => born(M.W, t)).sort((p, q) => p - q); r.born = a[a.length >> 1];
  }
  return { all, of };
}
const across = d => d === 0 || d === 8 ? [1, 0] : [0, 1];
const plain = (M, e) => isBelt(e.n) && !M.touch.has(e);
/* what bars a tile: null or a name / an object */
const bar = (M, x, y) => M.get(x, y) || (M.W.barred && M.W.barred.get(K(x, y))) || null;
/* belts that run onto a tile */
const aimed = (M, x, y, but) => Object.entries(DIRS).map(([d, w]) => { const o = M.get(x - w[0], y - w[1]); return o && !but.has(o) && carries(o) && o.d === +d && !(isUnder(o.n) && o.u === 'input') ? o : null; }).filter(Boolean);

/* a bundle on the move: the corner tiles it leaves and those its bends grow onto */
function bends(M, group, c, s) {
  const left = new Set(), filled = new Set(), dot = d => (DIRS[d][0] * c[0] + DIRS[d][1] * c[1]) * s;
  for (const q of group) { if (q.before) dot(q.before.d) > 0 ? filled.add(K(q.first.x, q.first.y)) : left.add(q.before.last); if (q.after) dot(q.after.d) > 0 ? left.add(q.after.first) : filled.add(K(q.after.first.x + c[0] * s, q.after.first.y + c[1] * s)); }
  return { left, filled };
}
/* the run moved by one tile across its way, s = 1 or -1 */
function shift(M, r, s, group = [r]) {
  const c = across(r.d), dot = d => (DIRS[d][0] * c[0] + DIRS[d][1] * c[1]) * s, free = new Set(group.flatMap(q => q.tiles)), legal = new Set(free), { left, filled } = group.length > 1 ? bends(M, group, c, s) : { left: [], filled: new Set() }; left.forEach(q => { free.add(q); legal.add(q); }); let gain = 0; const more = [];
  if (r.work.length) return { held: 'contact', by: r.work[0].by };
  if (r.entry === 'splitter' || r.exit === 'splitter') return { held: 'splitter' };
  const cut = q => { if (!plain(M, q)) return false; free.add(q); return true; };
  const shorten = p => p.tiles.length > 1 && !M.ins.get(p.last).some(l => l.how === 'side') && cut(p.last);
  if (r.before) { legal.add(r.before.last); if (dot(r.before.d) > 0) gain++; else { gain--; if (!shorten(r.before)) return { held: 'corner' }; legal.add(r.before.tiles[r.before.tiles.length - 2]); } }
  if (r.after) {
    const n = r.after, q = n.first;
    if (dot(n.d) > 0) { gain--; if (n.tiles.length < 2 || !isBelt(n.tiles[1].n) || M.ins.get(n.tiles[1]).length > 1 || !cut(q)) return { held: 'corner' }; }
    else { gain++; more.push([q.x + c[0] * s, q.y + c[1] * s]); }
  }
  if (r.exit === 'side') { const f = r.target, t = M.get(f.x + c[0] * s, f.y + c[1] * s); if (!isBelt(f.n) || !t || !isBelt(t.n) || t.d !== f.d || !M.ins.get(t).some(l => l.how === 'straight')) return { held: 'target', by: f }; }
  for (const l of r.sides) {
    if (isSplit(l.from.n)) return { held: 'splitter' };
    const p = M.of.get(l.from); legal.add(p.last); if (dot(p.d) > 0) gain++; else { gain--; if (!shorten(p)) return { held: 'corner' }; legal.add(p.tiles[p.tiles.length - 2]); }
  }
  const hit = new Set();
  for (const [x, y] of [...r.tiles.map(t => [t.x + c[0] * s, t.y + c[1] * s]), ...more]) {
    const o = bar(M, x, y); if (o && (!free.has(o) || filled.has(K(x, y)) && !r.tiles.includes(o) && !more.some(p => p[0] === x && p[1] === y))) hit.add(o);
    for (const q of aimed(M, x, y, legal)) if (!free.has(q)) hit.add(q);
  }
  // an underground of another line between the ends of a pair would take its place
  for (let i = 0; i + 1 < r.tiles.length; i++) { const a = r.tiles[i], b = r.tiles[i + 1]; if (!isUnder(a.n) || a.u !== 'input') continue;
    for (let p = [a.x, a.y], v = DIRS[r.d], n = 1; Math.abs(p[0] + v[0] * n - b.x) + Math.abs(p[1] + v[1] * n - b.y) > .5 && n < 40; n++) { const o = M.get(p[0] + v[0] * n + c[0] * s, p[1] + v[1] * n + c[1] * s); if (o && o.n === a.n && (o.d === a.d || o.d === back(a.d))) hit.add(o); } }
  if (!hit.size) return { gain };
  const old = [...hit].filter(o => typeof o === 'string' || born(M.W, o) <= r.born + WAVE);
  return old.length ? { held: 'taken', by: main(old, r), hit: old } : { gain, later: true };
}
/* the same with the belts along it pushed on */
function push(M, r, s) {
  const first = shift(M, r, s); if (first.held !== 'taken') return first.held ? { type: 'own', ...first } : { type: 'open', ...first };
  const set = [r], bend = o => { if (typeof o === 'string' || !carries(o) || isSplit(o.n)) return null; const x = M.of.get(o); return !x ? null : across(o.d)[0] === across(r.d)[0] ? x : o === x.last && x.after ? x.after : o === x.first && x.before ? x.before : null; };
  for (let more = true; more;) { more = false;
    for (let i = 0; i < set.length && i < 80; i++) {
      const q = set[i], w = shift(M, q, s, set); if (!w.held) continue;
      if (w.held !== 'taken') return { type: 'held', by: q.first, link: w.held, steps: i, next: first.by, held: 'taken' };
      const fix = w.hit.filter(o => !bend(o) || set.includes(bend(o))); if (fix.length) return { type: 'held', by: main(fix, r), link: 'stands', steps: i, next: first.by, held: 'taken' };
      for (const o of w.hit) if (!set.includes(bend(o))) { set.push(bend(o)); more = true; }
    } }
  return { type: 'slide', next: first.by, by: first.by, steps: set.length, held: 'taken' };
}
const what = (o, r) => typeof o === 'string' ? o : carries(o) && o.d === undefined ? 'other' : carries(o) ? (isSplit(o.n) ? 'splitter' : r && o.d === r.d ? 'belt alongside' : r && o.d === back(r.d) ? 'belt the other way' : 'belt across') : isIns(o.n) ? 'inserter' : isPole(o.n) ? 'pole' : isPipe(o.n) ? 'pipe' : isMachine(o.n) || isDrill(o.n) ? 'machine' : 'other';
const main = (a, r) => { const c = {}; a.forEach(o => add(c, what(o, r))); const k = sorted(c)[0][0]; return a.find(o => what(o, r) === k); };
function hold(M, r) {
  r.ways = [push(M, r, -1), push(M, r, 1)]; const is = t => r.ways.filter(w => w.type === t), open = is('open');
  r.cls = is('own').length === 2 ? 'link' : open.length ? 'choice' : is('slide').length ? 'leaned' : 'wedged'; r.shorter = open.some(w => w.gain < 0 && !w.later);
  if (r.cls === 'choice') r.why = r.shorter ? 'longer' : open.every(w => w.gain > 0) ? 'short' : open.some(w => w.later) ? 'later' : open.length === 1 ? 'hug' : 'free';
  return r;
}

/* What lay on every tile at any time: for the ways there were when a belt was laid. */
function ages(M) { const t = new Map(); for (const s of M.W.spans) for (const [x, y] of tilesOf({ ...s, d: s.d || 0 })) { const k = x + ',' + y; if (!t.has(k)) t.set(k, []); t.get(k).push(s); } return t; }
/* the stretches between pinned tiles and the shortest way there was */
function hauls(M) {
  const pin = e => !isBelt(e.n) && isSplit(e.n) || M.touch.has(e) || M.ins.get(e).length !== 1 || M.outs.get(e).length !== 1 || M.ins.get(e)[0].how === 'side' || M.outs.get(e)[0].how === 'side' || isSplit(M.ins.get(e)[0].from.n) || isSplit(M.outs.get(e)[0].to.n);
  const out = [];
  for (const a of M.belts) {
    if (isSplit(a.n) || !pin(a) || M.outs.get(a).length !== 1) continue; let e = M.outs.get(a)[0].to; if (isSplit(e.n) || M.outs.get(a)[0].how === 'side') continue; const mid = [];
    while (!pin(e) && mid.length < 4000) { mid.push(e); e = M.outs.get(e)[0].to; }
    if (!mid.length || isSplit(e.n)) continue;
    const path = [a, ...mid, e]; let length = 0, turns = 0, dips = 0; for (let i = 1; i < path.length; i++) { length += Math.abs(path[i].x - path[i - 1].x) + Math.abs(path[i].y - path[i - 1].y); if (path[i].d !== path[i - 1].d) turns++; if (isUnder(path[i].n) && path[i].u === 'input') dips++; }
    const t = mid.map(q => born(M.W, q)).sort((p, q) => p - q), h = { a, b: e, mid, length: Math.round(length), turns, dips, born: t[t.length >> 1], air: Math.round(Math.abs(a.x - e.x) + Math.abs(a.y - e.y)) };
    h.best = h.length <= h.air ? h.length : isUnder(a.n) && a.u === 'input' || isUnder(e.n) && e.u !== 'input' ? null : shortest(M, h); out.push(h);
  }
  return out;
}
/* the shortest belt from h.a to h.b past what stood then, h's own tiles free; at most as long as h itself */
function shortest(M, h) {
  const path = new Set(h.mid.map(e => K(e.x, e.y))), own = new Set([...h.mid, h.a, h.b]), T = h.born, W = M.W, reachU = (kindFor('underground-belt').under || 5), seen = new Map(), goal = [tile(h.b.x), tile(h.b.y)];
  const last = h.mid[h.mid.length - 1], came = last.d, strict = M.ins.get(h.b).length > 1 || isUnder(h.b.n);
  const stood = k => (M.ages.get(k) || []).filter(s => W.minuteOf(s.from) <= T + WAVE && W.minuteOf(s.to) > T && !(path.has(k) && carries(s)));
  const memo = new Map(), shut = (x, y) => { const k = x + ',' + y; if (memo.has(k)) return memo.get(k); const v = W.barred && W.barred.has(k) || stood(k).length > 0 || aimed(M, x + .5, y + .5, own).some(o => born(W, o) <= T + WAVE); memo.set(k, !!v); return !!v; };
  const level = [[]]; const push = (n, x, y, d) => { if (n >= h.length) return; if (n + Math.abs(goal[0] - x) + Math.abs(goal[1] - y) >= h.length) return; const k = x + ',' + y + ',' + d; if (seen.has(k) && seen.get(k) <= n) return; seen.set(k, n); (level[n] = level[n] || []).push([x, y, d]); };
  // a state is a belt tile and the way it runs on
  push(0, tile(h.a.x), tile(h.a.y), h.a.d);
  for (let n = 0; n < h.length; n++) for (const [x, y, d] of level[n] || []) {
    if (seen.get(x + ',' + y + ',' + d) < n) continue; const v = DIRS[d], nx = x + v[0], ny = y + v[1];
    if (nx === goal[0] && ny === goal[1]) { if (strict ? d === came : d !== back(h.b.d)) return n + 1; continue; }
    if (!shut(nx, ny)) {
      for (const q of [0, 4, 8, 12]) if (q !== back(d)) push(n + 1, nx, ny, q);
      // down here, up again further on
      for (let i = 1; i <= reachU; i++) { const ux = nx + v[0] * i, uy = ny + v[1] * i, o = M.get(ux + .5, uy + .5); if (ux === goal[0] && uy === goal[1]) break; if (o && isUnder(o.n) && !own.has(o) && (o.d === d || o.d === back(d))) break; if (!shut(ux, uy)) push(n + 1 + i, ux, uy, d); }
    }
  }
  return h.length;
}

/* what an underground pair is for */
function dive(M, e) {
  const o = M.outs.get(e)[0]; if (!o) return { e, why: 'no pair' }; const f = o.to, v = DIRS[e.d], n = Math.round(Math.abs(f.x - e.x) + Math.abs(f.y - e.y)) - 1, over = new Set(), gone = new Set(), t = born(M.W, e), later = new Set();
  let caught = false;
  for (let i = 1; i <= n; i++) {
    const x = e.x + v[0] * i, y = e.y + v[1] * i, k = K(x, y), q = bar(M, x, y); if (q) over.add(q);
    else if (aimed(M, x, y, new Set()).length) caught = true;
    for (const s of M.ages.get(k) || []) if (s !== q && M.W.minuteOf(s.to) > t - .05 && s.to !== Infinity && !(carries(s) && M.W.minuteOf(s.from) <= t && M.W.minuteOf(s.to) <= t + WAVE)) gone.add(s);
  }
  const kinds = {}; over.forEach(q => add(kinds, what(q, e))); const all = [...over].filter(q => typeof q !== 'string'); all.forEach(q => { if (born(M.W, q) > t + WAVE) later.add(q); });
  const side = [e, f].some(q => M.ins.get(q).some(l => l.how === 'side'));
  const order = ['machine', 'belt across', 'splitter', 'belt alongside', 'belt the other way', 'pipe', 'inserter', 'pole', 'water', 'cliff', 'other'], top = order.find(k => kinds[k]);
  return { e, f, n, over: [...over], later: later.size === all.length && all.length > 0, why: top || (side ? 'half lane' : caught ? 'side feed kept off' : gone.size ? 'stood before' : n ? 'nothing' : 'no gap') };
}

const FULL = 3.4, LONG = 10;
/* what one lane of a run does: items, how many lie on a tile, how many a second */
function lanes(r) {
  const T = r.tiles.filter(t => t.l && isBelt(t.n)); if (!T.length) return null;
  return [0, 1].map(i => { const lie = {}, came = {}; let max = 0; for (const t of T) { for (const [k, v] of Object.entries(t.l[i] || {})) add(lie, k, v); if (t.f) { for (const [k, v] of Object.entries(t.f[i] || {})) add(came, k, v); max = Math.max(max, sum(t.f[i])); } }
    const per = sum(lie) / T.length, rate = r.seconds ? max / r.seconds : null, cap = laneRate(T[0].n), all = {}; for (const c of [lie, came]) for (const k in c) add(all, k, c[k]);
    const items = sorted(all).filter(q => q[1] >= .03 * sum(all)).map(q => q[0]);
    return { items, per, rate, cap, state: !items.length ? 'empty' : rate === null ? 'unknown' : rate >= .9 * cap ? 'full flow' : per >= FULL ? (rate < .05 * cap ? 'standing' : 'backed up') : 'thin' }; });
}
/* how the two lanes are used */
const use = q => !q ? 'unknown' : q.every(l => !l.items.length) ? 'empty' : q.some(l => l.items.length > 1) ? 'mixed' : q.some(l => !l.items.length) ? 'one lane' : q[0].items[0] === q[1].items[0] ? 'both lanes' : 'an item each';

function joints(M) {
  const out = []; for (const [f, l] of M.ins) for (const j of l) if (j.how === 'side') {
    const s = isSplit(j.from.n) ? null : M.of.get(j.from), t = M.of.get(f), own = s && lanes(s), had = new Set(); if (!t) continue;
    // what the line carries before the joint
    const i = t.tiles.indexOf(f), up = t.tiles.slice(0, i); for (const q of up) for (const c of [...(q.l || []), ...(q.f || [])]) for (const k in c) had.add(k);
    const mine = own ? [...new Set(own.flatMap(o => o.items))] : [], blank = !up.length ? l.length > 1 : up.length < 3 && !M.ins.get(t.first).length;
    out.push({ from: j.from, to: f, why: isUnder(f.n) ? 'half lane' : !mine.length ? 'idle' : !up.length && l.length > 1 ? 'from both sides' : !had.size && blank ? 'stub: one lane only' : !had.size ? 'onto an empty line' : mine.some(k => had.has(k)) ? 'more of the same' : 'another item' }); }
  return out;
}
function analyse(W, minute) {
  W.minuteOf = W.minuteOf || L.min; const M = model(W, minute), R = runs(M); M.of = R.of; M.runs = R.all; M.ages = ages(M);
  for (const r of M.runs) { hold(M, r); r.seconds = W.flowTicks ? W.flowTicks / 60 : 0; r.lanes = lanes(r); r.use = use(r.lanes); r.role = r.work.length ? 'work' : 'way'; }
  M.hauls = hauls(M); M.dives = M.belts.filter(e => isUnder(e.n) && e.u === 'input').map(e => dive(M, e)); M.joints = joints(M);
  M.splitters = M.belts.filter(e => isSplit(e.n)).map(e => { const i = M.ins.get(e).length, o = M.outs.get(e).length; return { e, i, o, why: i < 2 && o > 1 ? 'parts' : i > 1 && o < 2 ? 'joins' : i > 1 && o > 1 ? 'evens' : 'one to one', prio: !!e.p && (e.p[0] !== 'none' || e.p[1] !== 'none'), filter: !!(e.p && e.p[2]) }; });
  // how many belts lie side by side, one way
  for (const r of M.runs) r.tiles.forEach(t => { const c = across(t.d); let n = 1; for (const s of [1, -1]) for (let i = 1; i < 40; i++) { const o = M.get(t.x + c[0] * i * s, t.y + c[1] * i * s); if (!o || !carries(o) || o.d !== t.d) break; n++; } M.wide = M.wide || new Map(); M.wide.set(t, n); });
  return M;
}

/* ---- words ---- */
const CLASS = { link: 'своя связь', wedged: 'зажата', leaned: 'прижата', choice: 'выбор' };
const TURN = { work: 'дальше лента идёт вдоль своих машин', splitter: 'дальше разделитель', side: 'дальше вход в другую ленту', wedged: 'дальше место зажато соседями', link: 'дальше отрезок держат его концы', leaned: 'дальше лента идёт в пучке', choice: 'дальше место можно было выбрать' };
const CHOICE = { short: 'любой сдвиг удлинил бы ленту', later: 'соседнее место заняли позже', hug: 'лежит вплотную к соседу', free: 'место равноценное, причины не видно', longer: 'сдвиг укоротил бы ленту' };
const HELD = { contact: 'манипулятор или бур', splitter: 'разделитель на конце', target: 'место входа в другую ленту', corner: 'соседний отрезок нельзя укоротить', taken: 'занято' };
const WHAT = { 'belt alongside': 'попутная лента', 'belt the other way': 'встречная лента', 'belt across': 'поперечная лента', splitter: 'разделитель', inserter: 'манипулятор', pole: 'столб', pipe: 'труба', machine: 'машина', water: 'вода', cliff: 'обрыв', other: 'другая постройка' };
const HOLDER = { ...WHAT, contact: 'лента пучка работает на машины', splitter: 'разделитель у ленты пучка', target: 'вход ленты пучка в другую', corner: 'у ленты пучка нельзя укоротить соседний отрезок', slide: 'ни во что: пучок мог бы отойти' };
const DIVE = { ...WHAT, 'half lane': 'срезает полосу у бокового входа', 'side feed kept off': 'не даёт чужой ленте войти сбоку', 'stood before': 'там раньше что-то стояло', nothing: 'пусто, причины не видно', 'no gap': 'вход и выход вплотную', 'no pair': 'без пары' };
const USE = { empty: 'пусто', mixed: 'на полосе вперемешку', 'one lane': 'одна полоса, вторая пуста', 'both lanes': 'один предмет на обеих', 'an item each': 'у каждой полосы свой предмет', unknown: 'неизвестно' };
const STATE = { empty: 'пустая', 'full flow': 'едет полная', standing: 'полная, стоит', 'backed up': 'полная, ползёт', thin: 'неполная', unknown: 'неизвестно' };
const JOINT = { 'half lane': 'в подземку, одна полоса', idle: 'пустая лента', 'from both sides': 'с двух сторон, каждому своя полоса', 'stub: one lane only': 'в упор: занять только одну полосу', 'onto an empty line': 'на пустую ленту', 'more of the same': 'добавить того же', 'another item': 'добавить другой предмет' };
const SPLIT = { parts: 'делит', joins: 'сводит', evens: 'два в два', 'one to one': 'один в один' };
const pct = (a, b) => b ? Math.round(100 * a / b) + ' %' : '-', num = v => String(Math.round(v * 10) / 10).replace('.', ',');
const table = (c, names, n) => sorted(c).map(([k, v]) => `  ${pct(v, n).padStart(5)}  ${v}  ${names[k] || k}`).join('\n');

/* the counts of a box: tiles of belt but where told */
function count(M, box) {
  const R = M.runs.filter(r => !box || r.tiles.some(t => inBox(t, box))), S = { turn: {}, turns: 0, why: {}, holder: {}, runs: R.length, tiles: 0, under: 0, role: {}, cls: {}, runCls: {}, held: {}, by: {}, use: {}, lane: {}, wide: {}, open: 0, shorter: 0, laneTiles: 0, first: {}, work: 0 };
  const inside = e => !box || inBox(e, box);
  for (const r of R) {
    const n = r.length; S.tiles += n; S.under += n - r.tiles.filter(t => isBelt(t.n)).length; add(S.role, r.role, n); add(S.cls, r.cls, n); add(S.runCls, r.cls); add(S.use, r.use, n); S.work += r.work.length;
    if (r.role === 'way') { S.way = S.way || { n: 0, cls: {} }; S.way.n += n; add(S.way.cls, r.cls, n); }
    if (r.cls === 'link') add(S.held, r.ways[0].held === 'contact' ? 'contact' : r.ways[0].held === r.ways[1].held ? r.ways[0].held : 'splitter', n);
    if (r.why) add(S.why, r.why, n);
    if (r.after) { S.turns++; add(S.turn, r.after.work.length ? 'work' : r.after.exit === 'splitter' ? 'splitter' : r.after.exit === 'side' ? 'side' : r.after.cls); }
    if (r.cls === 'wedged' || r.cls === 'leaned') for (const w of r.ways) if (w.type === 'held' || w.type === 'slide') { add(S.by, what(w.next, r), n); add(S.holder, w.type === 'slide' ? 'slide' : w.link === 'stands' ? what(w.by, r) : w.link, n); }
    if (r.shorter) { S.shorter += 1; }
    if (r.lanes) for (const l of r.lanes) { add(S.lane, l.state, n); S.laneTiles += n; }
    for (const t of r.tiles) add(S.wide, Math.min(M.wide.get(t), 5));
    if (M.W.logged && r.work.length) { const a = r.work.map(w => born(M.W, w.by)).sort((p, q) => p - q), m = a[a.length >> 1]; add(S.first, m > r.born + WAVE ? 'belt' : m < r.born - WAVE ? 'machine' : 'together', n); }
  }
  const H = M.hauls.filter(h => h.length >= LONG && inside(h.a) && inside(h.b)), known = H.filter(h => h.best !== null); S.haul = { n: H.length, length: 0, air: 0, best: 0, direct: 0, round: 0, long: 0, worst: [], turns: {} };
  for (const h of known) { S.haul.length += h.length; S.haul.air += h.air; S.haul.best += h.best; h.length === h.air ? S.haul.direct++ : h.length === h.best ? S.haul.round++ : S.haul.long++; add(S.haul.turns, Math.min(h.turns, 4)); }
  S.haul.known = known.length; S.haul.worst = known.filter(h => h.length > h.best).sort((a, b) => b.length - b.best - a.length + a.best).slice(0, 8);
  S.dive = {}; S.dives = 0; S.later = 0; for (const d of M.dives) if (inside(d.e)) { S.dives++; add(S.dive, d.why); if (d.later) S.later++; }
  S.joint = {}; for (const j of M.joints) if (inside(j.to)) add(S.joint, j.why);
  S.split = {}; S.prio = 0; S.filter = 0; S.splitters = 0; for (const s of M.splitters) if (inside(s.e)) { S.splitters++; add(S.split, s.why); if (s.prio) S.prio++; if (s.filter) S.filter++; }
  return S;
}
function report(S) {
  const h = S.haul, out = [];
  out.push(`клеток линий ${S.tiles}, из них под землёй и у входов ${S.under}; прямых отрезков ${S.runs}, в среднем ${num(S.tiles / S.runs)} клетки`);
  out.push(`обслуживают машины: ${pct(S.role.work || 0, S.tiles)} длины, просто везут: ${pct(S.role.way || 0, S.tiles)}; манипуляторов и буров у лент ${S.work}`);
  out.push('\nчто держит отрезок поперёк хода (по длине):\n' + table(S.cls, CLASS, S.tiles) + '\nтолько те, что просто везут:\n' + (S.way ? table(S.way.cls, CLASS, S.way.n) : '  нет') + '\nчем держит своя связь:\n' + table(S.held, HELD, sum(S.held)) + '\nчто стоит рядом у зажатых и прижатых:\n' + table(S.by, WHAT, sum(S.by)) + '\nво что они в итоге упираются:\n' + table(S.holder, HOLDER, sum(S.holder)) + '\nдовод за выбранное место:\n' + table(S.why, CHOICE, sum(S.why)) + `\nотрезков, которые сдвиг на клетку укоротил бы: ${S.shorter}`);
  out.push(`\nперегоны от ${LONG} клеток между машинами и стыками: ${h.n}, длина посчитана у ${h.known}\n  по прямой или одним углом без крюка: ${h.direct}; крюк, короче было нельзя: ${h.round}; можно было короче: ${h.long}\n  клеток ${h.length}, без препятствий хватило бы ${h.air}, кратчайший путь мимо стоявшего ${h.best} (лишних ${pct(h.length - h.best, h.length)})\n  поворотов на перегон: ` + Object.entries(h.turns).map(([k, v]) => `${k === '4' ? '4+' : k}: ${v}`).join(', '));
  out.push(`\nповоротов ${S.turns}, ради чего (что держит отрезок за поворотом):\n` + table(S.turn, TURN, S.turns));
  if (h.worst.length) out.push('  самые длинные крюки: ' + h.worst.map(q => `(${q.a.x}; ${q.a.y})→(${q.b.x}; ${q.b.y}) ${q.length} вместо ${q.best}`).join(', '));
  out.push(`\nподземок ${S.dives}, под чем:\n` + table(S.dive, DIVE, S.dives) + `\n  у ${S.later} всё, что над ними, построено позже`);
  out.push('\nбоковые входы:\n' + table(S.joint, JOINT, sum(S.joint)));
  out.push(`\nразделителей ${S.splitters}: ` + sorted(S.split).map(([k, v]) => SPLIT[k] + ' ' + v).join(', ') + `; с приоритетом ${S.prio}, с фильтром ${S.filter}`);
  out.push('\nполосы (по длине):\n' + table(S.use, USE, S.tiles) + '\nзагрузка полосы:\n' + table(S.lane, STATE, S.laneTiles));
  out.push('\nлент рядом в одну сторону (по клеткам): ' + Object.entries(S.wide).map(([k, v]) => `${k === '5' ? '5+' : k}: ${pct(v, sum(S.wide))}`).join(', '));
  if (sum(S.first)) out.push('рабочие отрезки: лента раньше машин ' + pct(S.first.belt || 0, sum(S.first)) + ', вместе ' + pct(S.first.together || 0, sum(S.first)) + ', машины раньше ' + pct(S.first.machine || 0, sum(S.first)));
  return out.join('\n');
}
/* by item: tiles, how much of them only carries, what the lanes do */
function items(M) {
  const by = {}; for (const r of M.runs) for (const l of r.lanes || []) for (const k of l.items) { const o = by[k] = by[k] || { tiles: 0, way: 0, rate: 0, state: {} }; o.tiles += r.length; if (r.role === 'way') o.way += r.length; o.rate = Math.max(o.rate, l.rate || 0); add(o.state, l.state, r.length); }
  return Object.entries(by).sort((a, b) => b[1].tiles - a[1].tiles);
}
const place = (o, r) => WHAT[what(o, r)] + (typeof o === 'string' ? '' : ` (${o.x}; ${o.y})`);
/* The dependency order as it was built. For every machine and item it is fed: the first maker of that item up the belts (or the
   machine that hands it over) against the machine: before, together (within WAVE), after; none: no maker found up the belts (a chest, robots, a maker since gone). */
function order(M) {
  const makes = o => o.ore || (o.r && o.r.replace(/-from-.*/, '')), memo = new Map(), zero = () => ({ before: 0, together: 0, after: 0, none: 0 }), out = { belt: zero(), hand: zero(), late: {} }, done = new Set();
  const up = e => { if (memo.has(e)) return memo.get(e); const seen = new Set([e]), q = [e], by = {}; memo.set(e, by);
    for (let i = 0; i < q.length; i++) { for (const w of M.touch.get(q[i]) || []) if (w.how !== 'take' && w.other && (isMachine(w.other.n) || isDrill(w.other.n))) { const p = makes(w.other), t = born(M.W, w.other); if (p && !(by[p] <= t)) by[p] = t; } // on up the belt, and over an inserter that lifts from another one
      for (const o of [...(M.ins.get(q[i]) || []).map(l => l.from), ...(M.touch.get(q[i]) || []).filter(w => w.how === 'give' && w.other && carries(w.other)).map(w => w.other)]) if (!seen.has(o)) { seen.add(o); q.push(o); } } return by; };
  const say = (c, maker, taker, item) => { const d = maker === undefined ? 'none' : maker > taker + WAVE ? 'after' : maker < taker - WAVE ? 'before' : 'together'; c[d]++; return d; };
  for (const [e, ws] of M.touch) for (const w of ws) if (w.how === 'take' && w.other && isMachine(w.other.n)) for (const p of new Set([...(e.l || []), ...(e.f || [])].flatMap(o => Object.keys(o)))) {
    const k = w.other.id + p; if (done.has(k)) continue; done.add(k); if (say(out.belt, up(e)[p], born(M.W, w.other)) === 'after') add(out.late, p + ' > ' + (w.other.r || w.other.n)); }
  for (const e of M.list) if (isIns(e.n) && e.d !== undefined) { const v = DIRS[e.d], r = reach(e.n), a = M.get(e.x + v[0] * r, e.y + v[1] * r), b = M.get(e.x - v[0] * r, e.y - v[1] * r); if (a && b && isMachine(a.n) && isMachine(b.n)) say(out.hand, born(M.W, a), born(M.W, b)); }
  return out;
}
/* one run in words */
function tell(M, r) {
  const side = r.d === 0 || r.d === 8 ? ['запад', 'восток'] : ['север', 'юг'], to = { 0: 'север', 4: 'восток', 8: 'юг', 12: 'запад' }[r.d], out = [];
  out.push(`${RU[r.first.n] || r.first.n}, отрезок на ${to}, ${r.length} кл.: (${r.first.x}; ${r.first.y}) → (${r.last.x}; ${r.last.y})${M.W.logged ? `, ${num(r.born)} мин` : ''}`);
  if (r.lanes) out.push(r.lanes.map((l, i) => `${i ? 'правая' : 'левая'} полоса: ${l.items.length ? `${l.items.map(item).join(' + ')}, ${STATE[l.state]}${l.rate === null ? '' : `, ${num(l.rate)}/с из ${num(l.cap)}`}` : 'пустая'}`).join('; '));
  const c = {}; for (const w of r.work) add(c, w.how === 'ore' ? 'сыплет бур' : (w.how === 'take' ? 'берут для: ' : 'кладут из: ') + (w.other ? (w.other.r && isMachine(w.other.n) ? item(w.other.r) : RU[w.other.n] || w.other.n) : 'пусто'));
  if (r.work.length) out.push('работает на машины: ' + sorted(c).map(([k, v]) => `${k} ×${v}`).join(', ')); else out.push('машин не касается, просто везёт');
  out.push(`держит место: ${CLASS[r.cls]}${r.why ? ', ' + CHOICE[r.why] : ''}`); r.ways.forEach((w, i) => out.push(`  ${side[i]}: ` + (w.held === 'taken' ? `рядом ${place(w.next, r)}` + (w.type === 'slide' ? `; весь пучок из ${w.steps} лент мог бы отойти` : w.steps ? `; если толкнуть, на ${w.steps + 1}-й ленте мешает: ${w.link === 'stands' ? place(w.by, r) : HELD[w.link] + ` у ленты (${w.by.x}; ${w.by.y})`}` : w.link === 'stands' ? '' : '') : w.held ? HELD[w.held] : `можно было сдвинуть, длина ${w.gain > 0 ? '+' + w.gain : w.gain}${w.later ? '; занято позже' : ''}`)));
  const ENTRY = { start: 'начинается здесь', splitter: 'от разделителя', turn: 'из-за поворота' }, EXIT = { end: 'кончается здесь', splitter: 'в разделитель', turn: 'поворачивает', side: 'входит сбоку в другую ленту' };
  out.push(`вход: ${ENTRY[r.entry]}, выход: ${EXIT[r.exit]}${r.after ? `, потому что дальше отрезок (${CLASS[r.after.cls]}${r.after.work.length ? ', у машин' : ''})` : ''}`);
  for (const d of M.dives) if (r.tiles.includes(d.e)) out.push(`подземка (${d.e.x}; ${d.e.y}), ${d.n || 0} кл.: ${DIVE[d.why]}`);
  const h = M.hauls.filter(q => q.mid.some(t => M.of.get(t) === r)); for (const q of h) if (q.best !== null) out.push(`перегон ${q.length} кл., по пустому месту ${q.air}, короче всего ${q.best}`);
  return out;
}

/* for the page of layout-page.js, at the last minute: a record for each run and splitter: p tiles, h what holds it, l load of its fuller lane, i main item, t text */
function forPage(M) {
  const RANK = ['full flow', 'standing', 'backed up', 'thin', 'empty', 'unknown'];
  return [...M.runs.map(r => { const q = (r.lanes || []).slice().sort((a, b) => RANK.indexOf(a.state) - RANK.indexOf(b.state))[0]; return { p: r.tiles.flatMap(t => [t.x, t.y]), h: r.cls === 'choice' && (r.why === 'free' || r.why === 'longer') ? 'even' : r.cls, l: q ? q.state : 'unknown', i: q && q.items[0] || '', t: tell(M, r) }; }),
    ...M.splitters.map(s => ({ p: [s.e.x, s.e.y], h: '', l: '', i: '', t: [`Разделитель ${SPLIT[s.why]}: входов ${s.i}, выходов ${s.o}` + (s.e.p ? [`, приоритет входа: ${SIDES[s.e.p[0]]}`, `, выхода: ${SIDES[s.e.p[1]]}`, s.filter ? `, отбирает: ${item(s.e.p[2])}` : ''].join('') : '')] }))];
}
const SIDES = { none: 'нет', left: 'левый', right: 'правый' };

function selftest() {
  const B = 'transport-belt', U = 'underground-belt', S = 'splitter', I = 'inserter', F = 'steel-furnace', P = 'small-electric-pole'; let bad = 0;
  const kinds = JSON.parse(require('fs').readFileSync(require('path').join(__dirname, 'layout-kinds.json')));
  // [name, x, y, direction, minute built, under end, what lies on the lanes, minute gone]
  const world = (a, flip, o = {}) => L.use({ kinds, ore: null, logged: true, ghosts: [], end: 100, barred: o.barred ? new Map(o.barred.map(p => [(flip ? [p[1], p[0]] : p).join(), 'water'])) : null, spans: a.map(([n, x, y, d = 0, t = 0, u, l, to]) => ({ n, x: flip ? y : x, y: flip ? x : y, d: flip ? { 0: 12, 12: 0, 4: 8, 8: 4 }[d] : d, u, l, from: t * 3600, to: to === undefined ? Infinity : to * 3600, by: 'hand', recipes: [], known: true })) });
  const line = (x0, y0, x1, y1, t, l) => { const o = [], dx = Math.sign(x1 - x0), dy = Math.sign(y1 - y0), d = dx > 0 ? 4 : dx < 0 ? 12 : dy > 0 ? 8 : 0; for (let x = x0, y = y0; ; x += dx, y += dy) { o.push([B, x + .5, y + .5, d, t, undefined, l]); if (x === x1 && y === y1) return o; } };
  const ask = (label, a, f, o) => { for (const flip of [false, true]) { let ok = false, e; try { const M = analyse(world(a, flip, o), 50); ok = f(M, (x, y) => M.of.get(M.get(...(flip ? [y + .5, x + .5] : [x + .5, y + .5])))); } catch (q) { e = q; } if (!ok) { bad++; console.log('FAIL ' + label + (flip ? ', turned' : '') + (e ? ': ' + e.stack.split('\n').slice(0, 3).join(' ') : '')); } else if (!flip) console.log('ok   ' + label); } };
  // north from (0,10), east along y 5, north again from x 10
  const Z = (t = 0) => [...line(0, 10, 0, 6, t), ...line(0, 5, 9, 5, t), ...line(10, 5, 10, 0, t)], ends = [[I, 1.5, 10.5, 4], [I, 11.5, .5, 12]], cl = (r, c) => r.cls === c, held = (r, k) => r.ways.some(w => w.held === k);
  ask('three runs, two turns', Z(), (M, at) => M.runs.length === 3 && at(5, 5).entry === 'turn' && at(5, 5).exit === 'turn' && at(5, 5).length === 10);
  ask('the middle run of a Z is a choice and costs nothing', [...Z(), ...ends], (M, at) => cl(at(5, 5), 'choice') && at(5, 5).why === 'free' && at(5, 5).ways.every(w => w.gain === 0));
  ask('runs at machines are links', [...Z(), ...ends], (M, at) => cl(at(0, 8), 'link') && held(at(0, 8), 'contact') && cl(at(10, 2), 'link'));
  ask('beside one neighbour it is a choice, against it', [...Z(), ...ends, [P, 5.5, 4.5]], (M, at) => at(5, 5).why === 'hug' && at(5, 5).ways.find(w => w.held).by.n === P);
  ask('two neighbours wedge it', [...Z(), ...ends, [P, 5.5, 4.5], [P, 7.5, 6.5]], (M, at) => cl(at(5, 5), 'wedged'));
  ask('a neighbour built later does not', [...Z(), ...ends, [P, 5.5, 4.5, 0, 9]], (M, at) => at(5, 5).why === 'later' && at(5, 5).ways.some(w => w.later));
  ask('water does', [...Z(), ...ends], (M, at) => at(5, 5).why === 'hug', { barred: [[5, 4]] });
  const U3 = [...line(0, 10, 0, 1), ...line(0, 0, 9, 0), ...line(10, 0, 10, 10)];
  ask('a U could be shorter by two', [...U3, [I, 1.5, 10.5, 4], [I, 9.5, 10.5, 4]], (M, at) => at(5, 0).why === 'longer' && at(5, 0).ways.some(w => w.gain === -2));
  ask('its haul is 30 long and 10 would do', [...U3, [I, 1.5, 10.5, 4], [I, 11.5, 10.5, 12]], M => M.hauls.length === 1 && M.hauls[0].length === 30 && M.hauls[0].air === 10 && M.hauls[0].best === 12);
  ask('a wall between makes the round way the shortest', [...U3, [I, 1.5, 10.5, 4], [I, 11.5, 10.5, 12], ...[...Array(24).keys()].flatMap(y => [3, 4, 5, 6, 7, 8].map(x => [P, x + .5, y + .5 + 1]))], M => M.hauls[0].best === 30);
  ask('one built later does not', [...U3, [I, 1.5, 10.5, 4], [I, 11.5, 10.5, 12], ...[...Array(24).keys()].flatMap(y => [3, 4, 5, 6, 7, 8].map(x => [P, x + .5, y + .5 + 1, 0, 9]))], M => M.hauls[0].best === 12);
  ask('an underground gets under a thin wall', [...U3, [I, 1.5, 10.5, 4], [I, 11.5, 10.5, 12], ...[...Array(24).keys()].map(y => [P, 5.5, y + 1.5])], M => M.hauls[0].best === 12);
  const dip = (x0, x1, y, l) => [...line(x0 - 3, y, x0 - 1, y, 0, l), [U, x0 + .5, y + .5, 4, 0, 'input'], [U, x1 + .5, y + .5, 4, 0, 'output'], ...line(x1 + 1, y, x1 + 4, y, 0, l)];
  ask('an underground under a belt', [...dip(3, 6, 5), ...line(4, 8, 4, 2)], (M, at) => M.dives.length === 1 && M.dives[0].why === 'belt across' && M.dives[0].n === 2 && at(1, 5) === at(8, 5));
  ask('under a machine', [...dip(3, 6, 5), [F, 5, 5, 0]], M => M.dives[0].why === 'machine');
  ask('under nothing', dip(3, 6, 5), M => M.dives[0].why === 'nothing');
  ask('where something stood', [...dip(3, 6, 5), [P, 4.5, 5.5, 0, 0, undefined, undefined, 9]], M => M.dives[0].why === 'stood before');
  ask('a side feed that a belt there would catch', [...dip(3, 6, 5), ...line(4, 9, 4, 6)], M => M.dives[0].why === 'side feed kept off');
  const iron = [{ 'iron-plate': 4 }, { 'iron-plate': 4 }], cu = [{ 'copper-plate': 4 }, { 'copper-plate': 4 }], half = [{ 'iron-plate': 4 }, {}];
  ask('a side input of another item', [...line(0, 5, 12, 5, 0, half), ...line(6, 9, 6, 6, 0, cu)], (M, at) => M.joints.length === 1 && M.joints[0].why === 'another item' && at(2, 5).use !== 'both lanes' && at(6, 8).use === 'both lanes' && at(6, 8).exit === 'side');
  ask('more of the same', [...line(0, 5, 12, 5, 0, iron), ...line(6, 9, 6, 6, 0, iron)], M => M.joints[0].why === 'more of the same');
  ask('a stub', [[B, 5.5, 5.5, 4], ...line(6, 5, 12, 5, 0, half), ...line(6, 9, 6, 6, 0, iron)], M => M.joints[0].why === 'stub: one lane only');
  ask('into a line it can move along', [...line(0, 5, 12, 5), ...line(6, 9, 6, 6)], (M, at) => cl(at(6, 8), 'choice'));
  ask('but not past its end', [...line(0, 5, 12, 5), ...line(12, 9, 12, 6)], (M, at) => cl(at(12, 8), 'choice') && held(at(12, 8), 'target'));
  ask('no belt from behind, a bend', [...line(6, 5, 12, 5), ...line(6, 9, 6, 6)], (M, at) => !M.joints.length && at(8, 5).entry === 'turn');
  ask('a splitter parts and holds', [...line(0, 5, 3, 5), [S, 4.5, 5, 4], ...line(5, 5, 9, 5), ...line(5, 4, 9, 4)], (M, at) => M.splitters[0].why === 'parts' && held(at(7, 5), 'splitter') && cl(at(7, 5), 'link'));
  ask('a corner that cannot give way holds', [...line(0, 7, 0, 6), ...line(0, 5, 9, 5), ...line(10, 5, 10, 0), [I, 1.5, 6.5, 4]], (M, at) => held(at(5, 5), 'corner') && at(5, 5).why === 'hug');
  ask('a bus of three is three wide', [...line(0, 5, 9, 5), ...line(0, 6, 9, 6), ...line(0, 7, 9, 7)], (M, at) => [...M.wide.values()].every(n => n === 3) && cl(at(5, 6), 'leaned'));
  const bus = [...line(0, 5, 9, 5), ...line(0, 6, 9, 6), ...line(0, 7, 9, 7)];
  ask('a pole on each side of the bus holds its middle', [...bus, [P, 5.5, 4.5], [P, 5.5, 8.5]], (M, at) => cl(at(5, 6), 'wedged') && at(5, 6).ways.every(w => w.link === 'stands' && w.by.n === P && w.steps === 1));
  const nest = [0, 1, 2].flatMap(k => [...line(k, 20, k, 11 + k), ...line(k, 10 + k, 14 + k, 10 + k), ...line(15 + k, 10 + k, 15 + k, 0)]);
  ask('nested bends move on together', nest, (M, at) => cl(at(8, 11), 'leaned') && at(8, 11).ways.every(w => w.type === 'slide'));
  ask('until a pole stops the bundle', [...nest, [P, 8.5, 9.5]], (M, at) => at(8, 11).ways.some(w => w.type === 'held' && w.by.n === P) && at(8, 11).ways.some(w => w.type === 'slide'));
  ask('a machine at the outer belt holds it too', [...bus, [P, 5.5, 4.5], [I, 5.5, 8.5, 0]], (M, at) => cl(at(5, 6), 'wedged') && at(5, 6).ways.some(w => w.link === 'contact'));
  // a furnace of minute t puts plates on a belt, an assembler of minute 10 takes them two bends on
  const fed = t => [[F, 0, 8, 0, t], [I, 1.5, 7.5, 12], ...line(2, 9, 2, 1, 0, iron), ...line(2, 0, 9, 0, 0, iron), [I, 6.5, 1.5, 0], ['assembling-machine-1', 6.5, 3.5, 0, 10]], mark = M => { M.list.forEach(e => { if (e.n === F) e.r = 'iron-plate'; }); return order(M); };
  ask('a maker that stood first', fed(2), M => mark(M).belt.before === 1);
  ask('a maker of the same minutes', fed(11), M => mark(M).belt.together === 1);
  ask('a maker that came later', fed(20), M => { const q = mark(M); return q.belt.after === 1 && Object.keys(q.late)[0] === 'iron-plate > assembling-machine-1'; });
  ask('a maker over an inserter between two belts', [[F, 0, 8, 0, 20], [I, 1.5, 7.5, 12], ...line(2, 9, 2, 1, 0, iron), [I, 3.5, 4.5, 12], ...line(4, 9, 4, 1, 0, iron), [I, 5.5, 4.5, 12], ['assembling-machine-1', 7.5, 4.5, 0, 10]], M => mark(M).belt.after === 1);
  console.log(bad ? bad + ' failed' : 'all right'); return bad;
}
module.exports = { model, order, forPage, HOLDER, CHOICE, analyse, count, report, items, tell, what, CLASS, HELD, WHAT, DIVE, USE, STATE, JOINT, item, num };
if (require.main === module) {
  const [o, a] = L.options(process.argv.slice(2)); if (a.includes('--selftest')) process.exit(selftest() ? 1 : 0);
  const free = a.filter(q => !q.startsWith('--')), nums = (free[0] || '').split(',').map(Number), box = nums.length === 4 ? nums : null, p = nums.length === 2 ? nums : null, m = box || p ? free[1] : free[0];
  const W = L.load(o), M = analyse(W, m === undefined ? W.end - .02 : +m);
  if (p) { const e = M.get(...p), r = e && M.of.get(e); console.log(r ? tell(M, r).join('\n') : e && isSplit(e.n) ? 'разделитель' : 'там нет ленты'); }
  else if (a.includes('--order')) { if (!W.logged) { console.log('журнала нет: порядок постройки неизвестен'); process.exit(1); } const q = order(M);
    for (const [k, t] of [['belt', 'по лентам'], ['hand', 'из рук в руки']]) { const c = q[k], n = c.before + c.together + c.after; console.log(`${t}: пар ${n}; поставщик раньше ${pct(c.before, n)}, вместе ${pct(c.together, n)}, позже ${pct(c.after, n)}${c.none ? `; поставщик не найден у ${c.none}` : ''}`); }
    if (sum(q.late)) console.log('позже своего потребителя: ' + sorted(q.late).slice(0, 8).map(([k, v]) => `${k.split(' > ').map(item).join(' → ')} ×${v}`).join(', ')); }
  else if (a.includes('--list')) { for (const r of M.runs.filter(r => !box || r.tiles.some(t => inBox(t, box))).sort((q, s) => s.length - q.length)) console.log(`${r.length} кл. | (${r.first.x}; ${r.first.y}) → (${r.last.x}; ${r.last.y}) | ${r.work.length ? 'машин ' + r.work.length : 'просто везёт'} | ${CLASS[r.cls]}${r.why ? ': ' + CHOICE[r.why] : ''} | ${(r.lanes || []).map(l => l.items.map(item).join('+') || '-').join(' / ')}`); }
  else if (a.includes('--items')) { console.log('предмет | клеток полос | просто везут | больше всего, шт/с | загрузка'); for (const [k, v] of items(M)) console.log(`${item(k)} | ${v.tiles} | ${pct(v.way, v.tiles)} | ${num(v.rate)} | ${sorted(v.state).map(([s, n]) => `${STATE[s]} ${pct(n, v.tiles)}`).join(', ')}`); }
  else { if (!W.logged) console.log('журнала нет: что построено раньше или позже, неизвестно'); console.log(`${W.base} @${num(M.minute)}\n` + report(count(M, box))); }
}
