/*
  Why every object of a built layout stands where it stands. Node, no dependencies.

  Reads a base: a dump of a save by tools/dump-layout.ps1 (every building, the game's own numbers of each kind, the ore) and,
  if there is one, the game's action log (a replay's, or a -Record run's), joins them
  into spans (what stood on a tile from which tick to which), and for a box at a minute says for each object:
    role       what it does there (which item it moves, whom it powers, what the underground passes under)
    links      the relations that need this very tile
    moves      the same object one tile N / E / S / W, everything else left alone: hit (tile taken), lost (links gone), ok
    rigid      fixed: no move keeps its links; packed: a move would, but the tile is taken; free: some move costs nothing
    cell       the same test for a machine together with the inserters that serve only it
    score      the ways closed by function, by packing or open, counting a move with the cell or run and a change of places
               with the neighbour; letter A..U and origin (needed, packed, chosen, swappable)
    run        the same test for the whole straight run of belt, moved across its way

  node tools/explain-layout.js draw    <x0,y0,x1,y1> <minute>
  node tools/explain-layout.js explain <x0,y0,x1,y1> <minute> [--json | --sum] [--at x,y]
  node tools/explain-layout.js history <x0,y0,x1,y1>          waves: what was placed, taken, replaced, and how
  node tools/explain-layout.js pastes  [x0,y0,x1,y1]          the blueprints the player pasted, by shape
  node tools/explain-layout.js ports   <x0,y0,x1,y1> <minute>  what crosses the edge of the box, against the links inside
  node tools/explain-layout.js cuts    <x0,y0,x1,y1> <minute>  flow links cut by every line through the box
  node tools/explain-layout.js lineage                        each pasted blueprint against what stood before: its original
  node tools/explain-layout.js clusters [minute]              machines of one recipe standing together
  Any of them: --base <name or dump.json> [--log <log.jsonl>]. A name is .claude/runs/layouts/<name>.json with <name>.jsonl
  beside it as its log; zaspar (the first replay) if none is given. Without a log everything stands from minute 0 on, and
  history, pastes and lineage are empty. A minute left out is the last one.

  Limits: the log has no directions, so an object gone before the save has none (drawn ?, its links are not counted) unless it
  was upgraded on its tile;
  the ore is what is left at the save; a belt's items are guessed from the machines at it.
*/
const fs = require('fs'), path = require('path');
const root = path.join(__dirname, '..');
const HOME = path.join(root, '.claude/runs/layouts');
/* CODE: from here to load(), and from after it to the exports, also run by the page of layout-page.js */
// what the game says of each kind of building, by name: t type, w, h, electric, supply (poles, beacons), wire, under, radius, pickup, drop, out
let KINDS = {}, ORE = null;
/* the base all questions are about: one at a time. Each object keeps one number whatever minute is asked about */
function use(W) { KINDS = W.kinds; ORE = W.ore; if (W.spans) W.spans.forEach((s, i) => { s.id = i; }); return W; }
const kindFor = n => KINDS[n] || {};
const test = f => { let of = null, known; return n => { if (of !== KINDS) { of = KINDS; known = new Map(); } let v = known.get(n); if (v === undefined) known.set(n, v = !!f(kindFor(n))); return v; }; };
const DIRS = { 0: [0, -1], 4: [1, 0], 8: [0, 1], 12: [-1, 0] };
const SKIP = new Set(['land-mine', 'construction-robot', 'cargo-pod', 'entity-ghost', 'car', 'programmable-speaker']);
/* the ore at a tile: its name, null for none, undefined if the data does not say */
const oreAt = (x, y) => ORE ? ORE.get(x + ',' + y) || null : undefined;
const type = (...t) => test(k => t.includes(k.t));
const isBelt = type('transport-belt'), isUnder = type('underground-belt'), isSplit = type('splitter'), isIns = type('inserter'), isPole = type('electric-pole'), isBeacon = type('beacon');
const isChest = type('container', 'logistic-container'), isMachine = type('assembling-machine', 'furnace', 'lab', 'rocket-silo', 'boiler'), isFurnace = type('furnace');
const isPipe = type('pipe', 'pipe-to-ground'), isDuct = type('pipe-to-ground'), isDrill = type('mining-drill'), isWell = test(k => k.t === 'mining-drill' && k.radius < 1 && k.w > 2);
const ELECTRIC = test(k => k.electric && k.t !== 'generator' && k.t !== 'electric-pole'), hasEffects = type('assembling-machine', 'furnace', 'lab', 'rocket-silo');
/* what an upgrade on the same tile keeps: a kind without its number */
const family = n => { const k = kindFor(n); return k.t === 'assembling-machine' ? n.replace(/-?\d+$/, '') : k.t || n; };
const key = (x, y) => x.toFixed(1) + ',' + y.toFixed(1), min = t => t / 3600;
const dims = (n, d) => { const k = kindFor(n), s = [k.w || 1, k.h || 1]; return d === 4 || d === 12 ? [s[1], s[0]] : s; };
const tilesOf = (e, dx = 0, dy = 0) => { const [w, h] = dims(e.n, e.d), out = [];
  for (let i = 0; i < w; i++) for (let j = 0; j < h; j++) out.push([Math.floor(e.x - w / 2 + .01) + i + dx, Math.floor(e.y - h / 2 + .01) + j + dy]); return out; };

/* what the dump says of belts, splitters and inserters: what lies on the lanes, what came over them, priorities, filter */
const LOAD = ['l', 'f', 'p', 'q'];
/* o.base: a name in HOME or a dump's path; o.log: a log's path */
function load(o = {}) {
  const base = o.base || 'zaspar', named = path.join(HOME, base + '.json'), file = fs.existsSync(named) ? named : base; if (!fs.existsSync(file)) throw new Error('no such base: ' + base + ' (tools/dump-layout.ps1 makes one from a save)');
  const beside = file.replace(/\.json$/, '.jsonl'), logFile = o.log || (fs.existsSync(beside) ? beside : null);
  const raw = JSON.parse(fs.readFileSync(file)), dump = Array.isArray(raw) ? raw : raw.entities, until = raw.tick || Infinity;
  const W = { base, kinds: { ...JSON.parse(fs.readFileSync(path.join(__dirname, 'layout-kinds.json'))), ...(raw.kinds || {}) }, ore: null, logged: !!logFile };
  if (raw.ore) { W.ore = new Map(); for (const [n, a] of Object.entries(raw.ore)) for (const [x, y] of a) W.ore.set(Math.floor(x) + ',' + Math.floor(y), n); } use(W);
  if (raw.barred) { W.barred = new Map(); for (const [n, a] of Object.entries(raw.barred)) for (const [x, y] of Object.values(a)) W.barred.set(Math.floor(x) + ',' + Math.floor(y), n); }
  W.flowTicks = raw.flow_ticks || 0;
  const log = logFile ? fs.readFileSync(logFile, 'utf8').trim().split('\n').map(JSON.parse).filter(l => l.t <= until) : [];
  W.end = min(raw.tick || (log.length ? log[log.length - 1].t : 0));
  const final = new Map(dump.filter(e => !SKIP.has(e.n)).map(e => [e.n + '@' + key(e.x, e.y), e]));
  const open = new Map(), spans = [], ghosts = [];
  const close = (s, t, why) => { s.to = t; s.gone = why; };
  for (const l of log) {
    if (l.k === 'build' && l.n === 'entity-ghost') { ghosts.push({ t: l.t, n: l.g, x: l.p[0], y: l.p[1] }); continue; }
    if (l.k === 'build' || l.k === 'robot') {
      if (SKIP.has(l.n)) continue;
      const s = { n: l.n, x: l.p[0], y: l.p[1], from: l.t, to: Infinity, by: l.k === 'robot' ? 'robot' : 'hand', ore: l.o, r: l.r, recipes: l.r ? [[l.t, l.r]] : [] };
      // whatever stood on its tiles is gone: replaced
      for (const [tx, ty] of tilesOf({ ...s, d: 0 })) { const o = open.get(tx + ',' + ty); if (o && (o.to === Infinity || o.gone === 'taken' && l.t - o.to <= 2) && (o.x === s.x && o.y === s.y || kindFor(s.n).w === kindFor(s.n).h)) { close(o, l.t, 'replaced by ' + s.n); s.was = o.n; o.next = s; } }
      for (const [tx, ty] of tilesOf({ ...s, d: 0 })) open.set(tx + ',' + ty, s);
      spans.push(s);
    } else if ((l.k === 'pick' || l.k === 'removed') && l.p) {
      const s = open.get(Math.floor(l.p[0]) + ',' + Math.floor(l.p[1])) || open.get(Math.floor(l.p[0] - .01) + ',' + Math.floor(l.p[1] - .01));
      if (s && s.to === Infinity && s.n === l.n) close(s, l.t, 'taken');
    } else if (l.k === 'recipe' && l.p) {
      const s = open.get(Math.floor(l.p[0] - .01) + ',' + Math.floor(l.p[1] - .01)); if (s) { s.r = l.r; s.recipes.push([l.t, l.r]); }
    }
  }
  const last = new Map(); for (const s of spans) last.set(s.n + '@' + key(s.x, s.y), s);
  let known = 0;
  for (const [k, s] of last) { const e = final.get(k); if (e) { if (s.gone) { s.to = Infinity; delete s.gone; } s.d = e.d || 0; s.u = e.u; s.r = e.r || s.r; s.c = e.c; LOAD.forEach(q => { if (e[q]) s[q] = e[q]; }); s.ore = s.ore || e.m; s.known = true; known++; } }
  // what the log does not tell of: everything if there is none, else what was there before it began
  for (const [k, e] of final) if (!last.has(k)) { spans.push({ n: e.n, x: e.x, y: e.y, d: e.d || 0, u: e.u, r: e.r, c: e.c, ore: e.m, from: 0, to: Infinity, by: 'hand', recipes: [], known: true, ...Object.fromEntries(LOAD.filter(q => e[q]).map(q => [q, e[q]])) }); known++; }
  // an upgrade on the same tile (stone to steel, belt to fast belt) keeps the direction: taken back from the later one
  const klass = n => isBelt(n) || isFurnace(n) || isIns(n) && ELECTRIC(n) && reach(n) < 2 || kindFor(n).t === 'assembling-machine' ? family(n) : null;
  let guessed = 0; for (let i = spans.length - 1; i >= 0; i--) { const s = spans[i], o = s.next; if (s.d === undefined && o && o.d !== undefined && o.n !== s.n && klass(s.n) && klass(s.n) === klass(o.n) && o.x === s.x && o.y === s.y) { s.d = o.d; s.guess = true; guessed++; } }
  // robots take things down without a line in the log: such an object (50 here, 10 of them the beacons of the labs) is kept to the end
  for (const s of spans) if (!s.known && s.to === Infinity) s.lost = true;
  return use(Object.assign(W, { spans, ghosts, known, guessed }));
}
const inBox = (e, b) => e.x >= b[0] && e.x <= b[2] && e.y >= b[1] && e.y <= b[3];
// what stood at a minute, each machine with the recipe it had then
const at = (W, minute) => W.spans.filter(s => min(s.from) <= minute && min(s.to) > minute).map(s => { const p = s.recipes.length > 1 && s.recipes.filter(q => min(q[0]) <= minute).pop(); return p && p[1] !== s.r ? { ...s, r: p[1] } : s; });

function glyph(e) {
  const a = { 0: '^', 4: '>', 8: 'v', 12: '<' }[e.d] || '?';
  if (isBelt(e.n)) return a; if (isUnder(e.n)) return e.u === 'input' ? 'u' : 'n'; if (isSplit(e.n)) return 's';
  if (isIns(e.n)) return reach(e.n) > 1 ? 'L' : !ELECTRIC(e.n) ? 'b' : e.n === 'inserter' ? 'i' : 'f';
  if (isPole(e.n)) return '+'; if (isDuct(e.n)) return '~'; if (isPipe(e.n)) return '='; if (isChest(e.n)) return 'c';
  return { 'stone-furnace': 'F', 'steel-furnace': 'S', 'burner-mining-drill': 'd', 'electric-mining-drill': 'D', lab: 'B', 'assembling-machine-1': 'a', 'assembling-machine-2': 'A',
    'chemical-plant': 'C', 'oil-refinery': 'R', 'storage-tank': 'T', beacon: 'N', boiler: 'W', 'steam-engine': 'E', 'rocket-silo': 'O', pumpjack: 'P', roboport: 'r', 'gun-turret': 'G' }[e.n] || '*';
}
function draw(list, b) {
  const g = {}; for (const e of list) for (const [x, y] of tilesOf(e)) g[x + ',' + y] = glyph(e);
  const rows = []; for (let y = Math.floor(b[1]); y <= Math.floor(b[3]); y++) { let s = ''; for (let x = Math.floor(b[0]); x <= Math.floor(b[2]); x++) s += g[x + ',' + y] || '.'; rows.push(String(y).padStart(5) + ' ' + s); }
  return rows.join('\n');
}
const LEGEND = 'belt ^>v<  underground u in n out  splitter s  inserter i  long L  fast f  burner b  pole +  pipe = ~  chest c\n' +
  'furnace F stone S steel  drill d burner D electric  assembler a 1 A 2  lab B  chem C  refinery R  tank T  beacon N  boiler W  engine E  silo O  pumpjack P';

/* ---- links ---- */
function grid(list) { const g = new Map(); for (const e of list) for (const [x, y] of tilesOf(e)) g.set(x + ',' + y, e); return g; }
const reach = n => Math.round(Math.abs((kindFor(n).pickup || [0, 1])[1])) || 1;
const tile = v => Math.floor(v);
const name = e => e.r ? `${e.n}(${e.r})` : e.ore ? `${e.n}(${e.ore})` : e.n;
// pipe ports, unturned, as the tile outside: only for what is gone at the save; what stands has its own from the game (c)
const PORTS = { 'chemical-plant': [[-1, -2], [1, -2], [-1, 2], [1, 2]], 'oil-refinery': [[-1, 3], [1, 3], [-2, -3], [0, -3], [2, -3]],
  boiler: [[-2, .5], [2, .5], [0, -1.5]], 'steam-engine': [[0, -3], [0, 3]], 'assembling-machine-2': [[0, -2], [0, 2]], 'storage-tank': [[-1, -2], [2, 1], [1, 2], [-2, -1]], pumpjack: [[1, -2]], pump: [[0, -1.5], [0, 1.5]] };
// an assembler has liquid only for these recipes
const WET = new Set(['processing-unit', 'concrete', 'electric-engine-unit', 'rocket-fuel']);
const turn = ([x, y], d) => d === 4 ? [-y, x] : d === 8 ? [-x, -y] : d === 12 ? [y, -x] : [x, y];
/* the tiles outside e that its liquids go to, from its centre, as it is turned */
const portsOf = e => e.c || (e.known || /assembling/.test(e.n) && !WET.has(e.r) || !PORTS[e.n] || e.d === undefined ? null : PORTS[e.n].map(p => turn(p, e.d)));
/* The links object e has if it stands dx, dy away; g is the ground without e. Each: {to, kind, text}. */
function links(e, g, list, dx = 0, dy = 0) {
  const out = [], x = e.x + dx, y = e.y + dy, get = (a, b) => g.get(tile(a) + ',' + tile(b));
  const add = (kind, o, text) => out.push({ kind, id: kind + ':' + (o ? o.id : '-'), to: o, text });
  if (e.d === undefined && !(isPole(e.n) || isPipe(e.n) && !isDuct(e.n) || isChest(e.n) || isMachine(e.n) || isBeacon(e.n))) return out;
  const v = DIRS[e.d];
  if (isIns(e.n) && v) {
    const r = reach(e.n), a = get(x + v[0] * r, y + v[1] * r), b = get(x - v[0] * r, y - v[1] * r);
    if (a && takeable(a)) add('takes', a, 'takes from ' + name(a)); if (b && givable(b)) add('gives', b, 'gives to ' + name(b));
    // from hand to hand over bare ground
    const meets = (px, py, s) => [...near(g, tile(px), tile(py))].find(o => o !== e && isIns(o.n) && o.d !== undefined && tile(o.x + s * DIRS[o.d][0] * reach(o.n)) === tile(px) && tile(o.y + s * DIRS[o.d][1] * reach(o.n)) === tile(py));
    if (!a) { const o = meets(x + v[0] * r, y + v[1] * r, -1); if (o) add('takes', o, 'takes from the ground what ' + o.n + ' put'); }
    if (!b) { const o = meets(x - v[0] * r, y - v[1] * r, 1); if (o) add('gives', o, 'puts on the ground for ' + o.n); }
  }
  if ((isBelt(e.n) || isSplit(e.n)) && v) {
    const side = isSplit(e.n) ? [[-.5, 0], [.5, 0]].map(p => turn(p, e.d)) : [[0, 0]];
    for (const p of side) {
      const f = get(x + p[0] + v[0], y + p[1] + v[1]); if (f && carries(f) && !(f.d !== undefined && (f.d + 8) % 16 === e.d)) add('next', f, 'runs on into ' + f.n);
      // a belt nothing feeds, straight behind one fed from the side: it keeps that side input off one lane
      if (f && isBelt(e.n) && isBelt(f.n) && f.d === e.d && !entered(e, x, y, get) && entered(f, f.x, f.y, get, e)) add('stop', f, 'makes the side input of ' + f.n + ' fill one lane');
      for (const w of Object.values(DIRS)) { const o = get(x + p[0] - w[0], y + p[1] - w[1]); if (o && o.d !== undefined && carries(o) && !(isUnder(o.n) && o.u === 'input') && DIRS[o.d][0] === w[0] && DIRS[o.d][1] === w[1] && !(w[0] === -v[0] && w[1] === -v[1])) add('prev', o, 'fed by ' + o.n); }
    }
  }
  if (isUnder(e.n) && v) {
    const s = e.u === 'input' ? 1 : -1, over = [];
    for (let i = 1; i <= (kindFor(e.n).under || 5); i++) { const o = get(x + v[0] * i * s, y + v[1] * i * s); if (o && isUnder(o.n) && o.d === e.d && o.u !== e.u) { add('pair', o, `pair, ${i - 1} tiles under: ${[...new Set(over)].join(', ') || 'nothing'}`); break; } if (o) over.push(name(o)); }
    const f = get(x - v[0] * s, y - v[1] * s); if (f && carries(f)) add('next', f, (s === 1 ? 'fed by ' : 'runs on into ') + f.n);
  }
  if (carries(e) || isChest(e.n) || isMachine(e.n)) for (const [tx, ty] of tilesOf(e, dx, dy)) for (const o of near(g, tx, ty)) if (isIns(o.n) && o.d !== undefined && o !== e) {
    const w = DIRS[o.d], r = reach(o.n);
    if (tile(o.x + w[0] * r) === tx && tile(o.y + w[1] * r) === ty) add('taken', o, `${o.n} takes from it`);
    if (tile(o.x - w[0] * r) === tx && tile(o.y - w[1] * r) === ty) add('given', o, `${o.n} puts into it`);
  }
  if (isWell(e.n)) { if (!ORE || ORE.has(tile(x) + ',' + tile(y))) out.push({ kind: 'well', id: 'well', text: 'stands on its well' }); }
  else if (isDrill(e.n)) { if (v) { const q = turn(kindFor(e.n).out, e.d), o = get(x + q[0], y + q[1]); if (o) add('drops', o, 'drops ore on ' + name(o)); } }
  if (carries(e) || isFurnace(e.n) || isChest(e.n)) for (const [tx, ty] of tilesOf(e, dx, dy)) for (const o of near(g, tx, ty)) if (isDrill(o.n) && !isWell(o.n) && o.d !== undefined) { const q = turn(kindFor(o.n).out, o.d); if (tile(o.x + q[0]) === tx && tile(o.y + q[1]) === ty) add('ore', o, `${o.n} drops ore on it`); }
  if (isPole(e.n)) { const { wire, supply } = kindFor(e.n), far = Math.max(wire, supply + 5); for (const o of list) if (o !== e && Math.abs(o.x - x) <= far && Math.abs(o.y - y) <= far) {
    if (isPole(o.n)) { if (Math.hypot(o.x - x, o.y - y) <= Math.min(wire, kindFor(o.n).wire)) add('wire', o, 'wire'); }
    else if (ELECTRIC(o.n) && covers({ n: e.n, x, y }, o)) add('power', o, 'powers ' + name(o)); }
  }
  if (ELECTRIC(e.n)) { const m = { n: e.n, d: e.d, x, y }; if (list.some(o => isPole(o.n) && covers(o, m))) out.push({ kind: 'powered', id: 'powered', text: 'has power' }); }
  if (isBeacon(e.n)) for (const o of list) if (hasEffects(o.n)) { const [w, h] = dims(o.n, o.d), R = kindFor(e.n).supply + kindFor(e.n).w / 2; if (Math.abs(o.x - x) < R + w / 2 && Math.abs(o.y - y) < R + h / 2) add('beam', o, 'speeds ' + name(o)); }
  if (isPipe(e.n)) for (const w of Object.values(DIRS)) { const o = get(x + w[0], y + w[1]); if (isDuct(e.n) && v && !(w[0] === v[0] && w[1] === v[1])) continue; if (!o) continue;
    if (isPipe(o.n) && !(isDuct(o.n) && o.d !== undefined && !(DIRS[o.d][0] === -w[0] && DIRS[o.d][1] === -w[1])) || touches(o, x, y)) add('pipe', o, 'liquid with ' + name(o)); }
  if (isDuct(e.n) && v) for (let i = 1; i <= (kindFor(e.n).under || 10); i++) { const o = get(x - v[0] * i, y - v[1] * i); if (o && o.n === e.n && o.d === (e.d + 8) % 16) { add('pair', o, `pair, ${i - 1} tiles under`); break; } }
  for (const q of portsOf(e) || []) { const o = get(x + q[0], y + q[1]); if (o && (isPipe(o.n) || portsOf(o))) add('pipe', o, 'liquid with ' + o.n); }
  return out;
}
// does any belt run into this tile
function entered(e, x, y, get, but) { return Object.values(DIRS).some(w => { const o = get(x - w[0], y - w[1]); return o && o !== but && o.d !== undefined && carries(o) && !(isUnder(o.n) && o.u === 'input') && DIRS[o.d][0] === w[0] && DIRS[o.d][1] === w[1]; }); }
const carries = e => isBelt(e.n) || isUnder(e.n) || isSplit(e.n);
const takeable = e => carries(e) || isChest(e.n) || isMachine(e.n), givable = takeable;
function touches(m, x, y) { return (portsOf(m) || []).some(q => tile(m.x + q[0]) === tile(x) && tile(m.y + q[1]) === tile(y)); }
function near(g, tx, ty) { const s = new Set(); for (let i = -2; i <= 2; i++) for (let j = -2; j <= 2; j++) { const o = g.get((tx + i) + ',' + (ty + j)); if (o) s.add(o); } return s; }

const MOVES = { N: [0, -1], E: [1, 0], S: [0, 1], W: [-1, 0] };
/* The links of here (each with its object e) that are gone in there, the same objects' links after a move; rest: what stayed. */
function broken(here, there, rest) {
  const ids = new Set(there.map(l => l.id)), kinds = {}, was = {}; there.forEach(l => { const k = l.e.id + l.kind; kinds[k] = (kinds[k] || 0) + 1; });
  here.forEach(l => { const k = l.e.id + l.kind; was[k] = (was[k] || 0) + 1; });
  // a link to a belt or a wire is as good on the next tile of the same kind; to a machine it must be the same one
  const lost = here.filter(l => !ids.has(l.id) && !(l.to && (carries(l.to) || isPole(l.to.n)) && (kinds[l.e.id + l.kind] || 0) >= was[l.e.id + l.kind]));
  // a consumer another pole still powers, or a pole still in the net, is no loss
  return lost.filter(l => l.kind === 'power' ? !rest.some(p => isPole(p.n) && covers(p, l.to)) : l.kind === 'wire' ? !(kinds[l.e.id + 'wire'] > 0) : true);
}
/* A group (one object, or a machine with its own inserters) moved by one tile against everything left where it is. */
function judge(group, list) {
  const own = new Set(group), rest = list.filter(o => !own.has(o)), g = grid(rest), moves = {};
  const outer = (dx, dy) => group.flatMap(e => links(e, g, rest, dx, dy).map(l => ({ ...l, id: e.id + '/' + l.id, e })));
  const here = outer(0, 0);
  for (const [n, [dx, dy]] of Object.entries(MOVES)) {
    const hit = new Set(); for (const e of group) for (const [x, y] of tilesOf(e, dx, dy)) { const o = g.get(x + ',' + y); if (o) hit.add(o); }
    // the tiles of what is hit are not free, but whether the links would stand is asked apart: packing is not function
    moves[n] = { hit: [...hit].map(name), lost: broken(here, outer(dx, dy), rest).map(l => l.text) };
  }
  const M = Object.values(moves), rigid = M.some(m => !m.lost.length && !m.hit.length) ? 'free' : M.some(m => !m.lost.length) ? 'packed' : 'fixed';
  return { here, moves, rigid };
}
/* e and a neighbour of the same size change places: true if both keep every link they had */
function swap(e, dx, dy, list) {
  const [w, h] = dims(e.n, e.d), g = grid(list), hit = new Set(tilesOf(e, dx * w, dy * h).map(([x, y]) => g.get(x + ',' + y)));
  if (hit.size !== 1) return null; const o = [...hit][0]; if (!o || o === e || o.n === e.n && o.d === e.d && o.r === e.r) return null;
  const [w2, h2] = dims(o.n, o.d); if (w2 !== w || h2 !== h || Math.abs(o.x - e.x - dx * w) > .1 || Math.abs(o.y - e.y - dy * h) > .1) return null;
  const e2 = { ...e, x: o.x, y: o.y }, o2 = { ...o, x: e.x, y: e.y }, next = list.map(q => q === e ? e2 : q === o ? o2 : q), g2 = grid(next);
  const ids = (q, gr, li) => links(q, gr, li).filter(l => l.kind !== 'wire' || isPole(q.n)).map(l => l.id);
  const keeps = (a, b) => { const now = ids(b, g2, next); return ids(a, g, list).every(i => now.includes(i) || i.startsWith('power:') && list.some(p => isPole(p.n) && p !== e && p !== o && covers(p, list.find(q => 'power:' + q.id === i))) || i.startsWith('wire:') && now.some(n => n.startsWith('wire:'))); };
  return keeps(e, e2) && keeps(o, o2) ? o : null;
}
/* How strongly the reasons hold the object. A way is closed by function only if a link breaks however it is gone: alone, with
   its cell or run, or in exchange for the neighbour; closed by packing if the links would stand but the tile is taken.
     hold    closed by function / 4;  pack  closed by packing / 4;  only  what each kind of link closes alone (0 = doubled)
     letter  A all four by function, E two or more, I all closed but fewer than two by function, U an open way
     origin  needed, packed, chosen (an equal place is free), swappable (an equal place is a neighbour's), unknown */
const KIND = [[/^takes|^gives|^puts on|takes from it$|puts into it$/, 'transfer'], [/^drops|drops ore on it$|^stands on/, 'ore'], [/^runs|^fed/, 'belt'], [/^pair/, 'crossing'], [/^powers|power$|^wire/, 'power'], [/^makes/, 'lane'], [/^liquid/, 'liquid'], [/^speeds/, 'beacon']];
const kindOf = t => (KIND.find(k => k[0].test(t)) || [0, 'other'])[1];
function score(e, r, list) {
  if (r.rigid === 'unknown') return { origin: 'unknown' };
  const only = {}, ways = {}, swaps = [], group = r.cell || (r.run && { moves: Object.fromEntries((e.d === 0 || e.d === 8 ? ['E', 'W'] : ['N', 'S']).map(k => [k, r.run.moves[k]])) });
  for (const [k, [dx, dy]] of Object.entries(MOVES)) {
    const tries = [r.moves[k], group && group.moves[k]].filter(Boolean), good = tries.filter(t => !t.lost.length);
    ways[k] = good.some(t => !t.hit.length) ? 'open' : good.length ? 'packed' : 'closed';
    if (ways[k] !== 'open') { const o = swap(e, dx, dy, list); if (o) { swaps.push([k, name(o)]); ways[k] = 'swap'; } }
    if (ways[k] === 'closed') { const ks = new Set(tries.sort((a, b) => a.lost.length - b.lost.length)[0].lost.map(kindOf)); if (ks.size === 1) { const q = [...ks][0]; only[q] = (only[q] || 0) + .25; } }
  }
  const n = w => Object.values(ways).filter(q => q === w).length, hold = n('closed') / 4, pack = n('packed') / 4;
  return { hold, pack, only, ways, swaps, letter: hold === 1 ? 'A' : n('open') || n('swap') ? 'U' : hold >= .5 ? 'E' : 'I', origin: n('open') ? 'chosen' : n('swap') ? 'swappable' : hold === 1 ? 'needed' : 'packed' };
}
function covers(p, o) { const [w, h] = dims(o.n, o.d), R = kindFor(p.n).supply; return Math.abs(o.x - p.x) < R + w / 2 && Math.abs(o.y - p.y) < R + h / 2; }

/* the inserters that serve no other machine than e */
function ownInserters(e, g, list) {
  const about = new Set(); for (const [x, y] of tilesOf(e)) for (const o of near(g, x, y)) if (isIns(o.n) && o.d !== undefined) about.add(o);
  return [...about].filter(o => { const l = links(o, g, list); return l.some(q => q.to === e) && l.every(q => q.to === e || !q.to || !isMachine(q.to.n)); }).sort((a, b) => a.id - b.id);
}
function explain(W, box, minute) {
  const pad = [box[0] - 10, box[1] - 10, box[2] + 10, box[3] + 10], list = at(W, minute).filter(e => inBox(e, pad));
 
  const g = grid(list), out = [];
  for (const e of list) if (inBox(e, box)) {
    const j = judge([e], list), rec = { n: e.n, x: e.x, y: e.y, d: e.d, u: e.u, r: e.r, ore: e.ore, from: +min(e.from).toFixed(1), by: e.by, was: e.was,
      links: [...new Set(j.here.map(l => l.text))], kinds: [...new Set(j.here.map(l => l.kind))], moves: j.moves, rigid: e.d === undefined && DIRNEED(e.n) ? 'unknown' : j.rigid };
    if (isMachine(e.n) || isDrill(e.n)) {
      const mine = ownInserters(e, g, list);
      if (mine.length) { const c = judge([e, ...mine], list); rec.cell = { size: 1 + mine.length, rigid: c.rigid, moves: c.moves }; }
    }
    if (carries(e) && e.d !== undefined) { const run = runOf(e, g); if (run.length > 1) { const c = judge(run, list); rec.run = { size: run.length, rigid: sideways(c, e.d), moves: c.moves }; } }
    rec.reason = reason(rec); rec.score = score(e, rec, list); out.push(rec);
  }
  return out;
}
/* the straight run of one belt line e is in: its tiles, undergrounds and all, one way */
function runOf(e, g) {
  const v = DIRS[e.d], run = [e];
  for (const s of [1, -1]) for (let i = 1, gap = 0; gap < 5; i++) { const o = g.get(tile(e.x + v[0] * i * s) + ',' + tile(e.y + v[1] * i * s)); if (o && carries(o) && !isSplit(o.n) && o.d === e.d) { run.push(o); gap = 0; } else { const last = run[run.length - 1]; if (!isUnder(last.n) || (last.u === 'input') !== (s === 1)) break; gap++; } }
  return run;
}
// a run is moved across its own way: along it a move says nothing
function sideways(c, d) { const M = (d === 0 || d === 8 ? ['E', 'W'] : ['N', 'S']).map(k => c.moves[k]); return M.some(m => !m.lost.length && !m.hit.length) ? 'free' : M.some(m => !m.lost.length) ? 'packed' : 'fixed'; }
const DIRNEED = n => isIns(n) || carries({ n }) || isDrill(n) && !isWell(n) || isDuct(n);
/* The reason classes, hardest first; an object gets every one it meets, the first is the leading one. */
function reason(r) {
  const k = new Set(r.kinds), out = [];
  if (r.ore || isDrill(r.n) || kindFor(r.n).t === 'offshore-pump') out.push('resource');
  if (k.has('takes') || k.has('gives') || k.has('drops') || k.has('ore') || (isMachine(r.n) && (k.has('taken') || k.has('given')))) out.push('transfer');
  if (k.has('pipe') || (isDuct(r.n) && k.has('pair'))) out.push('fluid');
  if (isUnder(r.n)) out.push('crossing'); if (k.has('stop')) out.push('lane');
  if (isBelt(r.n) || isSplit(r.n)) out.push(k.has('taken') && k.has('given') ? 'shared-belt' : k.has('taken') ? 'feed-belt' : k.has('given') || k.has('ore') ? 'collect-belt' : 'link-belt');
  if (isPole(r.n)) out.push('power'); if (k.has('beam')) out.push('beacon');
  if (r.rigid === 'packed' || (r.cell && r.cell.rigid === 'packed') || (r.run && r.run.rigid === 'packed')) out.push('packing');
  if (r.rigid === 'free' || (r.cell && r.cell.rigid === 'free') || (r.run && r.run.rigid === 'free')) out.push('slack');
  return out;
}

/* pastes: ghosts of one tick, near one another; one shape = the same objects at the same offsets */
function pastes(W, box) {
  const by = new Map(); for (const s of W.ghosts) { if (SKIP.has(s.n)) continue; if (!by.has(s.t)) by.set(s.t, []); by.get(s.t).push(s); }
  const shapes = new Map();
  for (const [t, a] of by) { if (a.length < 5) continue; const x0 = Math.min(...a.map(e => e.x)), y0 = Math.min(...a.map(e => e.y)), x1 = Math.max(...a.map(e => e.x)), y1 = Math.max(...a.map(e => e.y));
    if (box && (x1 < box[0] || x0 > box[2] || y1 < box[1] || y0 > box[3])) continue;
    const sig = a.map(e => `${e.n}@${e.x - x0},${e.y - y0}`).sort().join(';'); if (!shapes.has(sig)) shapes.set(sig, []); shapes.get(sig).push({ t, x0, y0, x1, y1, n: a.length, a }); }
  return [...shapes.values()].map(c => ({ copies: c.map(p => ({ minute: +min(p.t).toFixed(1), x: p.x0, y: p.y0 })), size: [c[0].x1 - c[0].x0 + 1, c[0].y1 - c[0].y0 + 1], count: c[0].n, items: tally(c[0].a) }));
}
const tally = a => { const c = {}; a.forEach(e => c[e.n] = (c[e.n] || 0) + 1); return Object.entries(c).sort((p, q) => q[1] - p[1]).map(p => p.join(' ')).join(', '); };
function history(W, box, gap = 1.5) {
  const ev = []; for (const s of W.spans) if (inBox(s, box)) { ev.push({ t: s.from, w: s.was ? `${s.was} -> ${s.n}` : '+ ' + s.n + (s.r && isMachine(s.n) ? `(${(s.recipes[0] || [0, s.r])[1]})` : s.ore ? `(${s.ore})` : ''), by: s.by }); if (s.gone === 'taken') ev.push({ t: s.to, w: '- ' + s.n, by: 'hand' }); s.recipes.slice(1).forEach(([t, r], i) => { if (r !== s.recipes[i][1]) ev.push({ t, w: `recipe ${s.recipes[i][1]} -> ${r}`, by: 'hand' }); }); }
  ev.sort((a, b) => a.t - b.t); const waves = []; for (const e of ev) { const w = waves[waves.length - 1]; if (w && min(e.t - w.t1) <= gap) { w.t1 = e.t; w.ev.push(e); } else waves.push({ t0: e.t, t1: e.t, ev: [e] }); }
  return waves.map(w => { const c = {}; w.ev.forEach(e => c[e.w] = (c[e.w] || 0) + 1); return `${min(w.t0).toFixed(1)}-${min(w.t1).toFixed(1)} [${[...new Set(w.ev.map(e => e.by))]}] ` + Object.entries(c).sort((a, b) => b[1] - a[1]).map(p => p[0] + ' x' + p[1]).join('; '); });
}
/* every link once, both ends known; power and wires apart from the flow */
function linkList(W, box, minute) {
  const pad = [box[0] - 10, box[1] - 10, box[2] + 10, box[3] + 10], list = at(W, minute).filter(e => inBox(e, pad));
  const g = grid(list), out = new Map();
  for (const e of list) for (const l of links(e, g, list)) { if (!l.to || l.to === e || l.kind === 'taken' || l.kind === 'given' || l.kind === 'ore' || l.kind === 'prev' || l.kind === 'stop' || l.kind === 'next' && isUnder(e.n) && e.u === 'input' || l.kind === 'gives' && isIns(l.to.n)) continue;
    const sym = l.kind === 'pipe' || l.kind === 'wire' || l.kind === 'pair', id = l.kind + (sym && e.id > l.to.id ? l.to.id + '-' + e.id : e.id + '-' + l.to.id); out.set(id, { kind: l.kind, a: e, b: l.to }); }
  return [...out.values()];
}
const FLOW = new Set(['takes', 'gives', 'drops', 'next', 'pair', 'pipe', 'beam']);
/* what crosses the edge of a box: its ports */
function ports(W, box, minute) {
  const L = linkList(W, box, minute), cut = [], sum = { inside: 0, cut: 0, power: 0 };
  for (const l of L) { const a = inBox(l.a, box), b = inBox(l.b, box); if (!a && !b) continue; if (a && b) { if (FLOW.has(l.kind)) sum.inside++; continue; }
    if (!FLOW.has(l.kind)) { sum.power++; continue; } sum.cut++;
    const i = a ? l.a : l.b, o = a ? l.b : l.a, way = l.kind === 'pipe' || l.kind === 'pair' && isPipe(l.a.n) || l.kind === 'beam' ? 'both' : (l.kind === 'takes' ? b : l.kind === 'next' && isUnder(l.a.n) && l.a.u === 'input' ? b : a) ? 'out' : 'in';
    cut.push({ kind: l.kind, way, at: [i.x, i.y], own: name(i), other: name(o), to: [o.x, o.y] }); }
  return { sum, cut };
}
/* a line through a machine's centre cuts every link of the machine; how many flow links each line x = c and y = c through the box cuts: a block's edge is where few are */
function profile(W, box, minute) {
  const L = linkList(W, box, minute).filter(l => FLOW.has(l.kind) && (inBox(l.a, box) || inBox(l.b, box))), out = { x: {}, y: {} };
  for (const ax of ['x', 'y']) for (let c = Math.floor(box[ax === 'x' ? 0 : 1]); c <= Math.ceil(box[ax === 'x' ? 2 : 3]); c++) out[ax][c] = L.filter(l => (l.a[ax] - c) * (l.b[ax] - c) <= 0).length;
  return out;
}
/* machines of one recipe (or ore) that stand within gap tiles of one another at a minute, or ever */
function clusters(W, minute, gap = 5) {
  const M = (minute ? at(W, minute) : W.spans.filter(s => !s.was || !isMachine(s.was))).filter(e => (isMachine(e.n) || isDrill(e.n) || isBeacon(e.n) || kindFor(e.n).t === 'generator')), out = [];
  const kind = e => e.r || e.ore || e.n, seen = new Set();
  for (const e of M) { if (seen.has(e)) continue; const q = [e]; seen.add(e); for (let i = 0; i < q.length; i++) for (const o of M) if (!seen.has(o) && kind(o) === kind(e) && Math.abs(o.x - q[i].x) < 3 + gap && Math.abs(o.y - q[i].y) < 3 + gap) { seen.add(o); q.push(o); }
    const f = q.map(o => min(o.from)).sort((a, b) => a - b); out.push({ kind: kind(e), n: q.length, machines: tally(q), box: [Math.min(...q.map(o => o.x)), Math.min(...q.map(o => o.y)), Math.max(...q.map(o => o.x)), Math.max(...q.map(o => o.y))].map(Math.round), from: f[0].toFixed(1), to: f[f.length - 1].toFixed(1), hand: q.filter(o => o.by === 'hand').length }); }
  return out.sort((a, b) => a.from - b.from);
}
/* Where a pasted blueprint came from: the paste laid over all that stood (or lay as ghosts) before it, by every shift, turn and
   mirror that puts one of its rarest objects on one of the same kind; the best cover, and what the player changed in it. */
const TURNS = { same: p => p, 'mirror x': ([x, y]) => [-x, y], 'mirror y': ([x, y]) => [x, -y], 'turn 180': ([x, y]) => [-x, -y], 'mirror diagonal': ([x, y]) => [y, x], 'turn 90': ([x, y]) => [-y, x], 'turn 270': ([x, y]) => [y, -x], 'mirror antidiagonal': ([x, y]) => [-y, -x] };
function lineage(W, least = 15, only) {
  const by = new Map(), out = [], seen = new Set(); for (const g of W.ghosts) { if (SKIP.has(g.n)) continue; if (!by.has(g.t)) by.set(g.t, []); by.get(g.t).push(g); }
  for (const [t, a] of by) {
    if (a.length < least || only !== undefined && t !== only) continue; const x0 = Math.min(...a.map(e => e.x)), y0 = Math.min(...a.map(e => e.y)), sig = a.map(e => e.n + (e.x - x0) + ',' + (e.y - y0)).sort().join(); if (seen.has(sig)) continue; seen.add(sig);
    const pool = [...at(W, min(t) - .001), ...W.ghosts.filter(g => g.t < t)], m = new Map(), tileOf = new Map(); for (const e of pool) { m.set(e.n + '@' + key(e.x, e.y), e); tileOf.set(key(e.x, e.y), e); }
    const count = {}; a.forEach(e => { count[e.n] = (count[e.n] || 0) + 1; }); const rare = Object.entries(count).sort((p, q) => p[1] - q[1])[0][0], anchors = a.filter(e => e.n === rare).slice(0, 3); let best = { hit: -1 };
    for (const [turnName, f] of Object.entries(TURNS)) for (const an of anchors) { const [ax, ay] = f([an.x, an.y]); for (const s of pool) if (s.n === rare) { const dx = s.x - ax, dy = s.y - ay; let hit = 0; for (const e of a) { const [q, r] = f([e.x, e.y]); if (m.has(e.n + '@' + key(q + dx, r + dy))) hit++; } if (hit > best.hit) best = { hit, turnName, f, dx, dy }; } }
    const from = a.map(e => { const [q, r] = best.f([e.x, e.y]); return [q + best.dx, r + best.dy]; }), changed = a.map((e, i) => [e, tileOf.get(key(...from[i])), m.has(e.n + '@' + key(...from[i]))]).filter(q => !q[2]).map(([e, o]) => o ? `${o.n} -> ${e.n}` : '+ ' + e.n);
    const xs = from.map(p => p[0]), ys = from.map(p => p[1]); out.push({ minute: +min(t).toFixed(2), n: a.length, hit: best.hit, turn: best.turnName, at: [x0, y0], from: [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)], changed: tally(changed.map(n => ({ n }))), back: (x, y) => { const [q, r] = best.f([x, y]); return [q + best.dx, r + best.dy]; } });
  }
  return out;
}
/* the scores of a whole box */
function summary(R) { const c = {}; for (const r of R) { const k = r.n; c[k] = c[k] || {}; c[k][r.score.origin] = (c[k][r.score.origin] || 0) + 1; } return c; }
/* the options of a command line and what is left of it */
function options(a) { const o = {}, rest = []; for (let i = 0; i < a.length; i++) if (a[i] === '--base' || a[i] === '--log') o[a[i].slice(2)] = a[++i]; else rest.push(a[i]); return [o, rest]; }
module.exports = { turn, isUnder, oreAt, isDuct, use, kindFor, family, reach, isSplit, isWell, isBeacon, isFurnace, isChest, ELECTRIC, options, broken, ownInserters, swap, covers, dims, key, name, isIns, isPole, isPipe, isDrill, carries, runOf, DIRS, MOVES, summary, lineage, clusters, ports, profile, linkList, judge, links, grid, load, at, inBox, draw, explain, pastes, history, tilesOf, glyph, isMachine, isBelt, LEGEND, min };
if (require.main === module) {
  const [o, args] = options(process.argv.slice(2)), W = load(o), [cmd, b] = args, box = b && b.split(',').map(Number), m = args[2] === undefined || args[2].startsWith('--') ? W.end - .02 : +args[2];
  const f = args.indexOf('--at'), p = f > 0 && args[f + 1].split(',').map(Number);
  if (cmd === 'draw') console.log(draw(at(W, +m).filter(e => inBox(e, box)), box) + '\n' + LEGEND);
  else if (cmd === 'ports') { const p = ports(W, box, +m); console.log(`inside ${p.sum.inside}, cut ${p.sum.cut}, power and wires cut ${p.sum.power}`); for (const c of p.cut) console.log(`${c.way} ${c.kind} ${c.own}@${c.at} <-> ${c.other}@${c.to}`); }
  else if (cmd === 'cuts') { const p = profile(W, box, +m); for (const a of ['x', 'y']) console.log(a + ': ' + Object.entries(p[a]).sort((q, r) => q[0] - r[0]).map(q => q.join(':')).join(' ')); }
  else if (cmd === 'lineage') for (const l of lineage(W)) console.log(`${l.minute} paste @${l.at} ${l.hit}/${l.n} = [${l.from}] ${l.turn}${l.changed ? '; changed: ' + l.changed : ''}`);
  else if (cmd === 'history') console.log(history(W, box).join('\n'));
  else if (cmd === 'clusters') for (const c of clusters(W, b === undefined ? 0 : +b)) console.log(`${c.from}-${c.to} ${c.kind} x${c.n} [${c.box}] hand ${c.hand}: ${c.machines}`);
  else if (cmd === 'pastes') for (const s of pastes(W, box)) console.log(`${s.copies.length} x ${s.size.join('x')} (${s.count}): ${s.items}\n    ${s.copies.slice(0, 12).map(c => `${c.minute}m@${c.x},${c.y}`).join(' ')}${s.copies.length > 12 ? ' ...' : ''}`);
  else if (cmd === 'explain') {
    let R = explain(W, box, +m); if (p) R = R.filter(r => Math.abs(r.x - p[0]) < 1.5 && Math.abs(r.y - p[1]) < 1.5);
    if (process.argv.includes('--sum')) console.log(Object.entries(summary(R)).map(([k, v]) => k + ': ' + Object.entries(v).map(q => q.join(' ')).join(', ')).join('\n'));
    else if (process.argv.includes('--json')) console.log(JSON.stringify(R));
    else { for (const r of R) console.log(`${r.n}${r.r ? '(' + r.r + ')' : ''} @${r.x},${r.y} d${r.d} ${r.by}@${r.from} ${r.rigid}${r.cell ? ' cell:' + r.cell.rigid : ''}${r.run ? ` run${r.run.size}:` + r.run.rigid : ''} ${r.score.letter || '?'}/${r.score.origin}${r.score.hold ? ' hold ' + r.score.hold : ''} [${r.reason}] ${r.links.join('; ')} | ${Object.entries(r.moves).map(([k, v]) => k + ':' + (v.lost.length ? 'lost ' + v.lost.length : v.hit.length ? 'hit ' + v.hit[0] : 'ok')).join(' ')}`); }
  } else console.log(`objects ${W.spans.length}, with a direction ${W.known}, taken from the upgrade ${W.guessed}, gone or turned ${W.spans.filter(s => !s.known).length}`);
}
