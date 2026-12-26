/*
  The base planner: the ground of one seed, the stages of a plan of blueprints/orders.lua, and where
  each blueprint of each stage stands. The blueprints are made of their strings as the mod makes them
  (blueprints.js), the base is planned as the mod plans it (chip.js): "place all" is the game's plan of
  that map (check-maps.js holds the two together). This file draws it, lets a blueprint be moved by hand
  and counts what the layout gives. Data: data.js, from build-data.js.
*/
'use strict';
const D = window.PLANNER_DATA;
if (!D) { document.body.textContent = 'Нет data.js: node tools/planner/build-data.js [record-<seed>.jsonl]'; throw new Error('no data'); }
const $ = id => document.getElementById(id);

// ---------------------------------------------------------------- the ground
// One of the maps of data.js (seeds 1, 4, 42, 950356627): ?seed= in the address, else the last one shown.
// Ore and water come as runs along rows, [y, x0, length].
const SEEDS = Object.keys(D.maps);
const SEED = (() => {
  const asked = typeof location !== 'undefined' && new URLSearchParams(location.search).get('seed');
  const last = typeof localStorage !== 'undefined' && localStorage.getItem('aimod-planner:seed');
  return [asked, last, D.seed].find(s => s && D.maps[s]) || SEEDS[0];
})();
const MAP = D.maps[SEED];
const tilesOf = rows => rows.flatMap(([y, x, l]) => Array.from({ length: l }, (_, k) => [x + k, y]));
const ORE_TILES = Object.fromEntries(Object.entries(MAP.ore).map(([n, rows]) => [n, tilesOf(rows)]));
const [BX0, BY0, BX1, BY1] = MAP.box;
const GW = BX1 - BX0 + 1, GH = BY1 - BY0 + 1;
const ORES = Object.keys(ORE_TILES);
const ORE_COLOR = { 'iron-ore': '#7d9bb8', 'copper-ore': '#d4864a', 'coal': '#3a3a3a', 'stone': '#c2ad84', 'crude-oil': '#8a4fa8', 'uranium-ore': '#7bc043' };
const ORE_RU = { 'iron-ore': 'железо', 'copper-ore': 'медь', 'coal': 'уголь', 'stone': 'камень', 'crude-oil': 'нефть', 'uranium-ore': 'уран' };
const water = new Uint8Array(GW * GH);
const ore = new Uint8Array(GW * GH);   // index into ORES + 1
const inBox = (x, y) => x >= BX0 && x <= BX1 && y >= BY0 && y <= BY1;
const idx = (x, y) => (y - BY0) * GW + (x - BX0);
for (const [y, x, l] of MAP.water) for (let k = 0; k < l; k++) water[idx(x + k, y)] = 1;
ORES.forEach((n, i) => { for (const [x, y] of ORE_TILES[n]) ore[idx(x, y)] = i + 1; });
const BLOCKED_TILES = tilesOf(MAP.blocked || []);   // (cliffs and what stands at the start)
const rock = new Uint8Array(GW * GH);
for (const [x, y] of BLOCKED_TILES) rock[idx(x, y)] = 1;
const WATER_TILES = tilesOf(MAP.water);
const oreAt = (x, y) => inBox(x, y) ? ORES[ore[idx(x, y)] - 1] || null : null;
const waterAt = (x, y) => !inBox(x, y) || water[idx(x, y)] === 1;

// ---------------------------------------------------------------- stages and slots
// A slot is one blueprint of one stage: `build` entries one each, `fill` as many pairs as the plan says.
const STAGES = [];
for (const s of D.sections) for (const st of s.stages) { st.milestone = s.milestone; st.index = STAGES.length; STAGES.push(st); }
const STAGE = Object.fromEntries(STAGES.map(s => [s.id, s]));
// ("mod": a layout saved by the placing before the mod's own plan was ported is not shown as if it were it)
const KEY = `aimod-planner:mod:${SEED}:${D.plan}`;
let plan = load() || { fills: {}, at: {} };   // fills: stage -> pairs; at: slot id -> {x, y, v}

plan.patches = plan.patches || {};             // patch key -> {stages: [stage id]}: which stages mine it

// ---------------------------------------------------------------- patches
// Ore tiles of one kind within 2 tiles of each other make a patch. Its size is told in electric drills,
// as speedrunners name patches ("iron 87"): drills in columns either side of a belt, every 7 tiles across
// and 3 down (IronDrills), the best offset; `fit` counts a drill whose centre is on the patch, `strict`
// one whose whole 5x5 area is this ore (what the mod's plan counts; the bot puts a drill up with any of it).
const patchOf = new Int32Array(GW * GH).fill(-1);
const PATCHES = [];
(function findPatches() {
  for (let i = 0; i < GW * GH; i++) {
    if (!ore[i] || patchOf[i] >= 0) continue;
    const c = ore[i], id = PATCHES.length, tiles = [], stack = [i];
    patchOf[i] = id;
    while (stack.length) {
      const j = stack.pop(); tiles.push(j);
      const x = j % GW, y = (j / GW) | 0;
      for (let dx = -2; dx <= 2; dx++) for (let dy = -2; dy <= 2; dy++) {
        const nx = x + dx, ny = y + dy;
        if (nx < 0 || ny < 0 || nx >= GW || ny >= GH) continue;
        const k = ny * GW + nx;
        if (ore[k] === c && patchOf[k] < 0) { patchOf[k] = id; stack.push(k); }
      }
    }
    let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity, sx = 0, sy = 0;
    for (const j of tiles) {
      const x = j % GW + BX0, y = ((j / GW) | 0) + BY0;
      x0 = Math.min(x0, x); y0 = Math.min(y0, y); x1 = Math.max(x1, x); y1 = Math.max(y1, y); sx += x; sy += y;
    }
    const p = { id, ore: ORES[c - 1], tiles: tiles.length, box: [x0, y0, x1, y1], cx: sx / tiles.length, cy: sy / tiles.length, key: `${ORES[c - 1]}@${x0},${y0}` };
    p.dist = Math.round(Math.hypot(p.cx, p.cy));
    Object.assign(p, p.ore === 'crude-oil' ? { fit: tiles.length, strict: tiles.length } : capacity(p, c));
    p.name = `${ORE_RU[p.ore] || p.ore} ${p.fit}`;
    PATCHES.push(p);
  }
  function capacity(p, c) {
    const [x0, y0, x1, y1] = p.box;
    const mine = (x, y) => inBox(x, y) && patchOf[idx(x, y)] === p.id;
    const clean = (x, y) => { for (let dx = -2; dx <= 2; dx++) for (let dy = -2; dy <= 2; dy++) if (!inBox(x + dx, y + dy) || ore[idx(x + dx, y + dy)] !== c) return false; return true; };
    let fit = 0, strict = 0;
    for (let ox = 0; ox < 7; ox++) for (let oy = 0; oy < 3; oy++) {
      let f = 0, s = 0;
      for (let x = x0 - 3 + ox; x <= x1 + 1; x += 7) for (const col of [0, 4]) for (let y = y0 - 3 + oy; y <= y1 + 1; y += 3) {
        const cx = x + col + 1, cy = y + 1;   // the drill's centre tile
        if (mine(cx, cy)) { f++; if (clean(cx, cy)) s++; }
      }
      fit = Math.max(fit, f); strict = Math.max(strict, s);
    }
    return { fit, strict };
  }
  // the same name twice: a letter after it
  const seen = {};
  for (const p of PATCHES) { seen[p.name] = (seen[p.name] || 0) + 1; if (seen[p.name] > 1) p.name += String.fromCharCode(95 + seen[p.name]); }
})();
const patchAt = (x, y) => { const i = inBox(x, y) ? patchOf[idx(x, y)] : -1; return i >= 0 ? PATCHES[i] : null; };
const patchStages = p => (plan.patches[p.key] && plan.patches[p.key].stages) || [];
// May slot `s` mine patch `p`? When some patch of that ore names the slot's stage, only those; else any
// patch that names no stages, or names this one.
function patchAllowed(p, s) {
  const named = PATCHES.filter(o => o.ore === p.ore && patchStages(o).includes(s.stage.id));
  if (named.length) return named.includes(p);
  const own = patchStages(p);
  return !own.length || own.includes(s.stage.id);
}
// "R01 R04-R06" -> stage ids, in the plan's order
function parseStages(text) {
  const out = new Set();
  for (const part of text.toUpperCase().split(/[\s,;]+/).filter(Boolean)) {
    const [a, b] = part.split('-');
    const i = STAGES.findIndex(s => s.id.toUpperCase() === a), j = b ? STAGES.findIndex(s => s.id.toUpperCase() === b) : i;
    if (i < 0 || j < 0) continue;
    for (let k = Math.min(i, j); k <= Math.max(i, j); k++) out.add(STAGES[k].id);
  }
  return [...out];
}

function load() { try { return JSON.parse(localStorage.getItem(KEY)); } catch (e) { return null; } }
function save() { localStorage.setItem(KEY, JSON.stringify(plan)); }

function slotsOf(st) {
  const out = st.build.map((name, k) => ({ id: `${st.id}#${k + 1}`, stage: st, name }));
  const pairs = plan.fills[st.id] ?? (st.fill.length ? 1 : 0);
  for (let p = 0; p < pairs; p++) st.fill.forEach((name, k) => out.push({ id: `${st.id}#f${p + 1}.${k + 1}`, stage: st, name, fill: true }));
  // (ground kept in the plan for blueprints never built: the labs the route has later, `reserve` of a stage)
  Chip.reserveCells(st, STAGES.map(s => ({ key: s.id }))).forEach((kept, k) => out.push({ id: `${st.id}#r${k + 1}`, stage: st, name: kept.name, reserve: true, serves: kept.serves }));
  return out.filter(s => D.blueprints[s.name]);
}
let SLOTS = [], SLOT = {};
// A stage that builds what an earlier stage keeps ground for it (`serves`) takes those reserved slots (chip.js, claim):
// the reserved slot is gone and the building one stands on its ground, held from the stage that kept it.
function claimReserved(slots) {
  const spare = {}, taken = new Set();
  for (const s of slots) {
    if (s.reserve) { if (s.serves) (((spare[s.serves] = spare[s.serves] || {})[s.name]) = spare[s.serves][s.name] || []).push(s); continue; }
    if (s.fill) continue;
    const r = ((spare[s.stage.id] || {})[s.name] || []).shift();
    if (r) { taken.add(r); s.claimed = r.stage.index; }
  }
  return slots.filter(s => !taken.has(s));
}
function rebuildSlots() {
  SLOTS = claimReserved(STAGES.flatMap(slotsOf));
  SLOT = Object.fromEntries(SLOTS.map(s => [s.id, s]));
  for (const id of Object.keys(plan.at)) if (!SLOT[id]) delete plan.at[id];
  for (const s of SLOTS) {
    // standing from its stage until the first later stage that removes its name
    const rm = STAGES.find(o => o.index > s.stage.index && o.remove.includes(s.name));
    // (or until the drill column that has it taken down is built: chip.js, plan.replaced)
    s.from = s.stage.index; s.until = Math.min(rm ? rm.index : Infinity, (plan.replaced || {})[s.id] ?? Infinity);
  }
}
rebuildSlots();

const LIB = Blueprints.library(D.blueprints, D.recipes);
// (a power row planned to carry on another is its blueprint's tail: chip.js, append)
const nameOf = s => plan.at[s.id] && plan.at[s.id].tail || ghost && ghost.s === s && ghost.tail ? D.blueprints[s.name].tail : s.name;
const bpOf = s => D.blueprints[nameOf(s)];
let ghost = null;                   // {s, x, y, v} following the mouse
const vOf = s => ghost && ghost.s === s ? ghost.v || 0 : (plan.at[s.id] && plan.at[s.id].v) || 0;
// (a power row turned otherwise than the base: plan.at.o = {turns, mirror}, chip.js placeLine)
const orientOf = s => ghost && ghost.s === s ? ghost.o : plan.at[s.id] && plan.at[s.id].o;

// ---------------------------------------------------------------- orientation of the base
// Speedrunners pick one orientation for the whole run (research.md, section 8, rule 1). Every belt
// blueprint of the library runs south; with another orientation every blueprint is turned the same
// way, so the lines run that way (util/orientation.lua). `plan.orient`: the way the lines run, S (the
// library's), W, N or E; `plan.orientAuto` (the default of a new plan): the best of the four for the map,
// picked when everything is placed.
const ORIENTS = ['S', 'W', 'N', 'E'];                 // clockwise quarter turns from the library's
const ORIENT_RU = { S: 'на юг', W: 'на запад', N: 'на север', E: 'на восток' };
const turnsNow = () => Math.max(0, ORIENTS.indexOf(plan.orient || 'S'));
const baseOrient = () => ({ turns: turnsNow(), mirror: !!plan.mirror });
// The way the lines run (v) and the axis across them (u), so that across = x when they run south.
const lineV = () => [[0, 1], [-1, 0], [0, -1], [1, 0]][turnsNow()];
// The blueprint of slot `s` as the mod has it: in its orientation, in its layout.
function modBp(s) {
  const list = LIB.variants(nameOf(s), orientOf(s) || baseOrient());
  return list[Math.min(vOf(s), list.length - 1)];
}

// ---------------------------------------------------------------- shapes
const kindName = n => n === 'burner-mining-drill' ? 'bdrill' : n === 'electric-mining-drill' ? 'edrill' : n === 'pumpjack' ? 'pumpjack'
  : /furnace/.test(n) ? 'furnace' : /^assembling-machine|^oil-refinery$|^chemical-plant$/.test(n) ? 'asm' : n === 'lab' ? 'lab' : n === 'boiler' ? 'boiler'
  : n === 'steam-engine' ? 'engine' : n === 'offshore-pump' ? 'pump' : /underground/.test(n) ? 'ubelt' : /belt|splitter/.test(n) ? 'belt'
  : /inserter/.test(n) ? 'ins' : /pole/.test(n) ? 'pole' : /chest/.test(n) ? 'chest' : n === 'storage-tank' ? 'tank' : 'other';
const views = new WeakMap();
// A blueprint of the mod's as parts to draw and count: {w, h, parts, anchors, ports: {in, out}: [[x, y, d]],
// byItem: {in: {item: [x, y, d]}, out}}, d 0/4/8/12. The buildings come first, in the mod's order (a drill left
// out is told by its place), then those of another blueprint (shared).
function viewOf(bp) {
  let v = views.get(bp);
  if (v) return v;
  const sh = Blueprints.shape(bp, D.recipes);
  const part = (b, extra) => {
    const proto = Blueprints.ENTITY[b.type], t = Blueprints.footprint(proto, [b.x, b.y], b.direction);
    const p = { k: kindName(b.type), n: b.type, x: t.x0, y: t.y0, w: t.x1 - t.x0 + 1, h: t.y1 - t.y0 + 1, d: b.direction || 0, ...extra };
    if (b.recipe) p.r = b.recipe;
    if (proto.type === 'mining-drill') { const m = Blueprints.miningArea(proto, [b.x, b.y]); p.mine = [m.x0, m.y0, m.x1, m.y1]; }
    if (proto.type === 'offshore-pump') p.water = Blueprints.waterTiles(proto, [b.x, b.y], b.direction);
    return p;
  };
  const ports = { in: [], out: [] }, byItem = { in: {}, out: {} };
  for (const kind of ['in', 'out']) for (const [item, p] of Object.entries(sh.ports[kind])) {
    const at = [p.x, p.y, p.d * 4];
    byItem[kind][item] = at;
    if (!ports[kind].some(q => q[0] === at[0] && q[1] === at[1])) ports[kind].push(at);
  }
  v = {
    label: bp.label, w: sh.w, h: sh.h, ports, byItem,
    parts: [...bp.buildings.map(b => part(b)), ...(bp.shared_buildings || []).map(b => part(b, { shared: true }))],
    anchors: (bp.anchors || []).map(b => part(b, { anchor: true })),
  };
  views.set(bp, v);
  return v;
}
const shapeOf = s => viewOf(modBp(s));
const overlaps = (a, b) => a.from < b.until && b.from < a.until;
const standsAt = (s, i) => s.from <= i && i < s.until;

// ---------------------------------------------------------------- what stands where
// tile -> [{s, p}]: the buildings of every placement (a blueprint's shared buildings are another's) and
// the belts laid between them (`s` then the belt: {id, item, o, t, from, until, tiles}).
let occ = new Map();
let BELTS = [], NOWAY = [];        // the belts laid, the pairs with no way (connect_belts: "No way")
let PLAN = null;                   // the mod's plan with what stands in it (chip.js): what a spot is checked by
const occAdd = (x, y, e) => { const k = x + ',' + y; if (!occ.has(k)) occ.set(k, []); occ.get(k).push(e); };
// a mod's plan of the page's stages on this map, nothing placed. `pairs`: as many pairs of a fill stage as the
// page has, if more than the order says
function newPlan(pairs) {
  const map = new Chip.SiteMap(MAP.box, WATER_TILES, ORE_TILES, BLOCKED_TILES);
  const stages = STAGES.map(st => ({
    key: st.id, build: st.build, fill: st.fill, reserve: st.reserve, remove: st.remove, on_top: st.on_top, needs: st.needs, milestone: st.milestone,
    fill_max: pairs ? Math.max(st.fill_max || Chip.C.FILL_MAX, plan.fills[st.id] || 0) : st.fill_max,
  }));
  const kept = Object.keys(plan.patches || {}).length;   // (the one thing the mod has not)
  return new Chip.Plan({
    map, stages, sections: pairs, shape: bp => Blueprints.shape(bp, D.recipes), seed: Number(SEED), turns: turnsNow(), landing: [0, 0],
    library: (name, o) => LIB.get(name, o || baseOrient()), variants: name => LIB.variants(name, baseOrient()),
    allow: kept ? (cell, x, y) => { const pt = patchAt(x, y); return !pt || !SLOT[cell.id] || patchAllowed(pt, SLOT[cell.id]); } : null,
  });
}
// The cell of slot `s` in `p`, with the blueprint the page has it as.
function cellOf(p, s) {
  const c = p.cell[s.id];
  if (c) { c.bp = modBp(s); c.shape = Blueprints.shape(c.bp, D.recipes); c.orient = orientOf(s); c.tail = nameOf(s) !== s.name; }
  return c;
}
// What the mod says of a spot, told for the page.
const WHY = {
  outside: 'за краем карты', water: 'на воде', blocked: 'скала или чужая постройка', building: 'занято', belt: 'занято лентой', wall: 'участок стены печей (зарезервирован)',
  port: 'здесь пойдёт лента от конца или к голове', 'on-ore': 'на руде (бот ставит такие только вне руды)', 'no-water': 'перед насосом нет воды',
  'off-ore': 'бур не весь на руде', far: 'дальняя залежь: до электробуров бот туда не ходит', kept: 'залежь отведена другим этапам',
  'end-blocked': 'конец ленты упирается', 'head-blocked': 'перед головой ленты занято', 'lines-meet': 'здесь пойдёт лента другого предмета',
};
function spot(p, c, X, Y, inLine) {
  const report = { bad: [], why: new Set() };
  const r = p.check(c, X, Y, inLine, report);
  const why = [...report.why].map(w => w === 'few-drills' ? `буров встаёт ${r.placed}, нужно хотя бы ${c.bp.partial.min_drills}`
    : w.startsWith('other-ore:') ? `бур захватит ${ORE_RU[w.slice(10)] || w.slice(10)}` : WHY[w] || w);
  return { ok: r.ok, bad: report.bad, skipped: r.skip, drills: c.shape.electric + c.shape.burners, placed: r.placed, built: r.built, problems: r.ok ? [] : why, why };
}
const itemOf = after => after && (after.item || after);   // (a plan saved before keeps {item})
// A spot for slot `s` at x, y moved by hand, as what stands is checked (fill): every rule against the cells
// before it in the order, and no building on one that comes after it (a blueprint in line stands at the end of
// the one before, which that one alone would call blocked). Not against the belts: every belt is laid anew
// after a hand edit (chipReroute), and one with no way is said so. `after`: the item whose line it carries on,
// if the spot is good only as that.
function check(s, X, Y) {
  const c = cellOf(PLAN, s);
  const later = PLAN.cells.slice(PLAN.cells.indexOf(c) + 1).filter(l => l.at);
  for (const n of PLAN.nets) Chip.take(PLAN.map, n);
  for (const l of later) PLAN.take(l);
  let r = spot(PLAN, c, X, Y);
  if (!r.ok) for (const item of c.shape.takes) {
    const q = spot(PLAN, c, X, Y, item);
    if (q.ok) { r = { ...q, after: item }; break; }
  }
  for (const l of later) PLAN.put(l);
  for (const n of PLAN.nets) Chip.put(PLAN.map, n);
  // (a later column's drill gives way: it is left out)
  const meets = p => later.some(l => Chip.overlaps(l, c) && l.shape.parts.some(q => !(q.drill && l.bp.partial) &&
    !(l.res && l.res.skip.has(q.index)) &&
    X + p.x0 <= l.at.x + q.x1 && X + p.x1 >= l.at.x + q.x0 && Y + p.y0 <= l.at.y + q.y1 && Y + p.y1 >= l.at.y + q.y0));
  if (c.shape.parts.some((p, i) => !r.skipped.has(i) && meets(p))) {
    r = { ...r, ok: false, problems: [...new Set([...r.problems, WHY.building])] };
  }
  return r;
}
// `p` with everything of plan.at put into it, in the order of the cells (as the mod puts a plan back), but `except`.
function fill(p, except) {
  // (what is taken down stays so, whether or not it stands now)
  for (const c of p.cells) if ((plan.replaced || {})[c.id] != null) c.till = Math.min(c.till, plan.replaced[c.id]);
  for (const c of p.cells) {
    const s = SLOT[c.id], a = s && plan.at[c.id];
    if (!a) continue;
    cellOf(p, s);
    if (c.id === except) continue;
    c.at = { x: a.x, y: a.y, after: itemOf(a.after) };
    s.res = spot(p, c, a.x, a.y, c.at.after);
    p.put(c);
  }
}
const netOf = (p, r) => {
  const o = p.cell[r.o], t = p.cell[r.t];
  if (!(o && t && o.at && t.at)) return null;
  const n = p.net(o, t, r.item, r.w);
  if (r.tap) n.tap = r.tap;
  if (r.join) n.join = r.join;
  return n;
};
// A laid belt of plan.routes back into the mod's grid, as it is.
function lay(p, n, tiles) {
  if (!tiles) return;
  const ugAt = new Set(tiles.filter(t => t[3] !== 'b').map(t => p.map.key(t[0], t[1])));
  n.path = { tiles: n.tap ? tiles.slice(1) : tiles, ug: tiles.filter(t => t[3] === 'i').length, ugAt };
  Chip.put(p.map, n);
}
// Everything placed and its belts, for drawing, checking and counting.
function rebuildOcc() {
  occ = new Map(); BELTS = []; NOWAY = [];
  PLAN = newPlan(true);
  for (const s of SLOTS) s.res = null;
  fill(PLAN);
  for (const s of SLOTS) {
    const a = plan.at[s.id]; if (!a || !s.res) continue;
    shapeOf(s).parts.forEach((p, i) => {
      if (p.shared || s.res.skipped.has(i)) return;
      for (let x = p.x; x < p.x + p.w; x++) for (let y = p.y; y < p.y + p.h; y++) occAdd(a.x + x, a.y + y, { s, p });
    });
  }
  for (const r of plan.routes || []) {
    const n = netOf(PLAN, r);
    if (!n) continue;
    PLAN.nets.push(n);
    lay(PLAN, n, r.tiles);
    const o = SLOT[r.o], t = SLOT[r.t], from = Math.max(o.from, t.from), until = Math.min(o.until, t.until);
    if (!r.tiles) {
      const e = Chip.ends(n);
      if (e) NOWAY.push({ o, t, item: r.item, from, until, a: [e.s[0] + 0.5, e.s[1] + 0.5], b: [e.g[0] + 0.5, e.g[1] + 0.5] });
      continue;
    }
    const belt = { id: `belt:${o.id}>${t.id}|${r.item}`, item: r.item, o, t, from, until, tiles: r.tiles, name: 'лента' };
    for (const [x, y] of r.tiles) occAdd(x, y, { s: belt, p: { k: 'belt', n: 'transport-belt', x, y, w: 1, h: 1, laid: true } });
    BELTS.push(belt);
  }
}

// ---------------------------------------------------------------- belts between blueprints
const DIRV = { 0: [0, -1], 4: [1, 0], 8: [0, 1], 12: [-1, 0] };
// The ports of a shape by item, as util/blueprint_string.lua gives them (blueprints.js).
const portsOf = sh => sh.byItem;
// Where slot `s` takes `item` in (its head) and sends it out (an open end), shape-relative [x, y, d].
const portFor = (s, item, kind, sh = shapeOf(s)) => portsOf(sh)[kind][item] || null;

// The heads of what stands at stage i that no belt feeds (whether a pair was tried for them or no sender
// was there to try), and the pairs tried with no way (each logs "No way" in the mod).
// (an item on the other lane of a head some belt feeds is fed by that belt)
function twinFed(s, item, fed) {
  const own = portFor(s, item, 'in');
  return bpOf(s).takes.some(other => other !== item && fed.has(s.id + '|' + other) && (q => q && q[0] === own[0] && q[1] === own[1] && q[2] === own[2])(portFor(s, other, 'in')));
}
function unfed(i) {
  const fed = new Set(BELTS.filter(b => standsAt(b, i)).map(b => b.t.id + '|' + b.item)), out = [];
  for (const s of SLOTS) if (plan.at[s.id] && standsAt(s, i)) for (const item of bpOf(s).takes)
    if (portFor(s, item, 'in') && !fed.has(s.id + '|' + item) && !twinFed(s, item, fed)) out.push(`${s.id} ${s.name} (${item})`);
  return { noway: out.length, nowayList: out, pairs: NOWAY.filter(n => standsAt(n, i)).length };
}
// The belts standing at stage i ({t, o, item, d, tiles}) and the pairs left with no way ({..., failed}).
function links(i) {
  return [...BELTS.filter(b => standsAt(b, i)).map(b => ({ ...b, d: b.tiles.length })),
    ...NOWAY.filter(n => standsAt(n, i)).map(n => ({ ...n, failed: true }))];
}

// ---------------------------------------------------------------- what runs on the belts
// Prototype numbers of 2.1, as util/ratios.lua works them out (tests/unit/ratios_test.lua pins them; research.md, section 2)
const RATE = { bd: 0.25, ed: 0.5, furnace: 0.3125, belt: 15 };
// The furnaces of a shape and where their plates go: an inserter taking from a furnace drops on a belt
// tile of the shape (on the belt) or anything else (a chest).
const furnCache = new Map();
function furnacesOf(sh) {
  if (furnCache.has(sh)) return furnCache.get(sh);
  const at = new Map();
  for (const p of sh.parts) if (!p.shared) for (let x = p.x; x < p.x + p.w; x++) for (let y = p.y; y < p.y + p.h; y++) at.set(x + ',' + y, p);
  const furn = sh.parts.filter(p => p.k === 'furnace' && !p.shared), onBelt = new Set();
  for (const p of sh.parts) if (p.k === 'ins') {
    const v = DIRV[p.d] || [0, -1], from = at.get((p.x + v[0]) + ',' + (p.y + v[1])), to = at.get((p.x - v[0]) + ',' + (p.y - v[1]));
    if (from && from.k === 'furnace' && to && to.k === 'belt') onBelt.add(from);
  }
  const r = { n: furn.length, belt: furn.filter(f => onBelt.has(f)).length };
  furnCache.set(sh, r);
  return r;
}
// What the assemblers of slot `s` take of `item` a second at full work (each machine's own ingredient:
// what another machine of the blueprint hands it is not taken off the belt).
function wants(s, item) {
  let n = 0;
  for (const p of shapeOf(s).parts) {
    const r = p.k === 'asm' && p.r && D.recipes[p.r];
    if (r && r.ingredients[item]) n += r.ingredients[item] * (D.speeds[p.n] || 0.5) / r.energy;
    if (p.k === 'boiler' && item === 'coal') n += 0.45;   // (1.8 MW off 4 MJ of coal)
    if (p.k === 'furnace' && item === 'coal') n += 0.0225;   // (90 kW off 4 MJ of coal)
  }
  return n;
}
// (what digs: the drills the bot puts up, not only those the plan counts)
const drillsOf = o => o.res ? o.res.built : shapeOf(o).parts.filter(p => p.k === 'edrill').length;
// The flows at stage i along the belts laid (links): drill columns put ore on (a belt carries at most
// RATE.belt), furnace blocks smelt what reaches them and put the plates of the furnaces with an output
// inserter on a belt on theirs (the others into chests), the rest of the ore runs on; an assembler takes
// what it wants at full work of what reaches it, the rest runs on. Per slot id: {smelt, belt, chest,
// want: {item}, got: {item}}. Burner buildings smelting by themselves are not in it.
// flowModel(i, ls): the same along the links `ls` ({o, t, item}; the chip planner passes its nets), with
// `out(o, item)`: what slot o sends of item.
function flows(i) { return flowModel(i, links(i)).rec; }
function flowModel(i, ls) {
  const fed = new Map(), memo = new Map(), rec = {};
  for (const l of ls) if (!l.failed) fed.set(l.t.id + '|' + l.item, l.o);
  const R = o => rec[o.id] || (rec[o.id] = { smelt: 0, belt: 0, chest: 0, want: {}, got: {} });
  const inflow = (o, item, d) => { const from = fed.get(o.id + '|' + item); return from ? out(from, item, d + 1) : 0; };
  const smelt = (o, ore, d) => {
    const k = 's|' + o.id; if (memo.has(k)) return memo.get(k);
    memo.set(k, 0);
    const fu = furnacesOf(shapeOf(o)), r = R(o);
    r.smelt = Math.min(Math.min(inflow(o, ore, d), RATE.belt), fu.n * RATE.furnace);
    r.belt = fu.n ? r.smelt * fu.belt / fu.n : 0; r.chest = r.smelt - r.belt;
    memo.set(k, r.smelt);
    return r.smelt;
  };
  function out(o, item, d = 0) {
    const k = o.id + '|' + item; if (memo.has(k)) return memo.get(k);
    if (d > 60) return 0;
    memo.set(k, 0);   // (a loop of belts gives nothing)
    const bp = bpOf(o), ore = bp.takes.find(x => /-ore$/.test(x));
    let f = 0;
    if (/-ore$/.test(item) || item === 'coal') {
      f = inflow(o, item, d);
      if (bp.partial && bp.sends.includes(item)) f += RATE.ed * drillsOf(o);
      f = Math.min(f, RATE.belt);
      if (bp.takes.includes(item)) f -= item === 'coal' ? Math.min(f, wants(o, item)) : smelt(o, item, d);
    } else {
      f = inflow(o, item, d);
      if (ore && bp.sends.includes(item)) { smelt(o, ore, d); f += R(o).belt; }
      if (bp.takes.includes(item)) {
        const r = R(o), want = wants(o, item), got = Math.min(f, want);
        r.want[item] = want; r.got[item] = got; f -= got;
      }
    }
    if (!bp.sends.includes(item)) f = 0;
    memo.set(k, f);
    return f;
  }
  for (const o of SLOTS) if (plan.at[o.id] && standsAt(o, i)) { const bp = bpOf(o); for (const item of new Set([...bp.takes, ...bp.sends])) out(o, item); }
  return { rec, out };
}
// The sums of flows(i): plates smelted from belts by ore, put on belts, into chests; what the plate
// takers want and get by plate.
function flowSums(i) {
  const rec = flows(i), sum = { smelt: {}, belt: 0, chest: 0, want: {}, got: {} };
  for (const [id, r] of Object.entries(rec)) {
    const s = SLOT[id], ore = bpOf(s).takes.find(x => /-ore$/.test(x));
    if (ore && r.smelt) sum.smelt[ore] = (sum.smelt[ore] || 0) + r.smelt;
    sum.belt += r.belt; sum.chest += r.chest;
    for (const [k, v] of Object.entries(r.want)) { sum.want[k] = (sum.want[k] || 0) + v; sum.got[k] = (sum.got[k] || 0) + r.got[k]; }
  }
  return sum;
}
// How far the bot walks between the spots it builds on, in the order of the plan, from the landing
// (centre to centre), up to stage i: what the placement costs in time, which no other metric counts.
function walkTo(i) {
  let at = [0, 0], n = 0;
  for (const s of SLOTS) if (plan.at[s.id] && s.from <= i && !s.reserve) { const c = centre(s); n += Math.hypot(c[0] - at[0], c[1] - at[1]); at = c; }
  return n;
}

// ---------------------------------------------------------------- placing as the mod does (chip.js)
function centre(s) { const a = plan.at[s.id], sh = shapeOf(s); return [a.x + sh.w / 2, a.y + sh.h / 2]; }
// (a tap's belt is drawn from its splitter's other half on)
const routeOf = n => ({ o: n.o.id, t: n.t.id, item: n.item, w: n.w, tap: n.tap, join: n.join,
  tiles: n.path ? (n.tap ? [[n.tap.sx, n.tap.sy, n.tap.d, 'b'], ...n.path.tiles] : n.path.tiles) : null });
const routeKey = r => `${r.o}>${r.t}|${r.item}`;
// The belts of plan.routes after `nets` were laid: those whose ends do not both stand are kept, without tiles,
// for when the blueprint is put back.
function keepRoutes(nets) {
  const laid = nets.map(routeOf), done = new Set(laid.map(routeKey));
  return [...laid, ...(plan.routes || []).filter(r => !done.has(routeKey(r))).map(r => ({ ...r, tiles: null }))];
}
const atOf = c => ({
  x: c.at.x, y: c.at.y, v: c.layout || 0,
  ...(c.at.after ? { after: c.at.after } : {}), ...(c.orient ? { o: c.orient } : {}), ...(c.tail ? { tail: true } : {}),
  ...(c.turned ? { turned: c.turned } : {}),   // (an end's last belt turned aside: Plan.turnEnds)
});
let CHIPSTAT = null;
// The whole order planned at once, as the game does when the bot is set up (Plan:place_all).
function chipPlaceAll() {
  const t0 = Date.now();
  plan.at = {}; plan.replaced = {}; plan.routes = [];
  const p = newPlan(false);
  const trunk = plan.layout === 'trunk' ? Layered.trunk(p, plan.layeredOpt) : null;
  const coal = plan.layout === 'coal' ? Layered.coalSide(p, plan.layeredOpt) : null;
  const stats = p.placeAll();
  if (coal) stats.coal = coal;
  if (trunk) stats.trunk = { docked: trunk.docked.size, mirrored: trunk.mirrored.size, off: [...trunk.off] };
  // (the prototype of layered.js: the mod's plan, its processing blocks placed again in rows)
  if (plan.layout === 'layered') stats.layered = Layered.arrange(p, { recipes: D.recipes, ...plan.layeredOpt });
  plan.fills = { ...p.fills };
  for (const c of p.cells) {
    if (c.at) plan.at[c.id] = atOf(c);
    for (const o of c.over || []) plan.replaced[o.id] = o.till;
  }
  plan.routes = p.nets.map(routeOf);
  CHIPSTAT = { ...stats, ms: Date.now() - t0 };
  rebuildSlots();
  rebuildOcc();
  return CHIPSTAT;
}
// After a hand edit: the nets of plan.routes laid again on what stands (nothing moved).
function chipReroute() {
  const p = newPlan(true);
  fill(p);
  for (const r of plan.routes || []) { const n = netOf(p, r); if (n) p.nets.push(n); }
  p.routeAll();
  plan.routes = keepRoutes(p.nets);
  rebuildOcc();
}
// One slot placed with the others where they are (the A key), as the mod places a cell anew
// (Floorplan.replan, controllers/floorplan.lua): the best of the plan's spots by the length of its belts. A slot
// the plan has no belt of yet is placed as the plan places one (Plan:place). Whether it was; autoplace.why says
// what is wrong when a belt that had a way has none from any spot (the mod does not build it then).
function autoplace(s) {
  autoplace.why = 'места нет';
  const p = newPlan(true);
  delete plan.at[s.id];
  fill(p, s.id);
  const c = p.cell[s.id];
  if (!c) return false;
  const routes = plan.routes || [];
  const touches = r => r.o === s.id || r.t === s.id;
  const mine = [];
  for (const r of routes) {
    const o = p.cell[r.o], t = p.cell[r.t];
    if (!o || !t || !(touches(r) ? (o === c || o.at) && (t === c || t.at) : o.at && t.at)) continue;
    const n = p.net(o, t, r.item, r.w);
    n.had = !!r.tiles;
    if (touches(r)) mine.push(n); else lay(p, n, r.tiles);
    p.nets.push(n);
  }
  const had = p.nets.length;
  if (c.kind === 'attached') {
    if (!p.cells.some(host => host.kind === 'burner' && p.attach(c, host))) return false;
  } else if (!c.kind) {
    if (!p.autoplace(c)) return false;
  } else if (!mine.length) {
    if (!p.place(c)) return false;
  } else {
    let cands;
    if ((!c.shape.takes.length && !c.shape.sends.length) || c.bp.power) {
      const found = (c.kind === 'burner' && p.placeBurner(c)) || p.autoplace(c);
      cands = found ? [{ x: c.at.x, y: c.at.y }] : [];
      c.at = null;
    } else cands = p.candidates(c, mine);
    let best = null, bc = Infinity;
    for (const spotAt of cands.slice(0, Chip.C.TOP * 2)) {
      const v = p.tryAt(c, spotAt, mine), shut = p.lost.find(n => n.had);
      if (shut) { autoplace.why = `нет пути: ${shut.item}, ${shut.o.id} → ${shut.t.id}`; continue; }
      if (v < bc || !best) { best = spotAt; bc = v; }
    }
    if (!best) return false;
    p.settle(c, best, mine);
  }
  plan.at[s.id] = atOf(c);
  const done = [...mine, ...p.nets.slice(had)].map(routeOf), keys = new Set(done.map(routeKey));
  plan.routes = [...routes.filter(r => !keys.has(routeKey(r))), ...done];
  return true;
}

// ---------------------------------------------------------------- drawing
const cv = $('map'), ctx = cv.getContext('2d');
let view = { s: 4, x: 0, y: 0 };   // px per tile, the tile at the canvas centre
let cur = Math.min(Number(plan.cur) || 0, STAGES.length - 1);
let sel = null;                     // selected slot id
let hover = null;                   // tile under the mouse
const KIND = {
  bdrill: ['#6d4c2f', 'D'], edrill: ['#2f5f8f', 'E'], furnace: ['#8a7f73', 'F'], asm: ['#4f86a8', 'A'], lab: ['#3a9a8f', 'L'],
  tank: ['#6d6d6d', 'T'], pumpjack: ['#5b3a78', 'P'], boiler: ['#d2691e', 'B'], engine: ['#b8860b', 'S'], pump: ['#1f7fbf', 'W'], belt: ['#e2b100', ''], ubelt: ['#c99a00', 'u'],
  ins: ['#7a8b3a', ''], pole: ['#7a5230', ''], chest: ['#a8742f', ''], pipe: ['#8f9aa3', ''], other: ['#999', '?'],
};
const KIND_RU = { bdrill: 'бур на топливе', edrill: 'электробур', furnace: 'печь', asm: 'сборщик', lab: 'лаборатория', boiler: 'бойлер', engine: 'паровая машина', pump: 'насос', belt: 'лента', ins: 'манипулятор', pole: 'столб', chest: 'сундук' };

let terrain = null;
function paintTerrain() {
  terrain = document.createElement('canvas'); terrain.width = GW; terrain.height = GH;
  const g = terrain.getContext('2d'), img = g.createImageData(GW, GH);
  const rgb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
  const land = rgb('#fbfbf2'), sea = rgb('#bfe3ee'), cliff = rgb('#8d8a80'), oc = ORES.map(n => rgb(ORE_COLOR[n] || '#999999'));
  for (let i = 0; i < GW * GH; i++) {
    const c = rock[i] ? cliff : water[i] ? sea : ore[i] ? oc[ore[i] - 1] : land;
    img.data.set([c[0], c[1], c[2], 255], i * 4);
  }
  g.putImageData(img, 0, 0);
}

function resize() {
  const r = cv.getBoundingClientRect(), dpr = window.devicePixelRatio || 1;
  cv.width = Math.round(r.width * dpr); cv.height = Math.round(r.height * dpr);
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
  draw();
}
const W = () => cv.clientWidth, H = () => cv.clientHeight;
const sx = x => (x - view.x) * view.s + W() / 2, sy = y => (y - view.y) * view.s + H() / 2;
const tx = px => Math.floor((px - W() / 2) / view.s + view.x), ty = py => Math.floor((py - H() / 2) / view.s + view.y);

function drawShape(sh, X, Y, alpha, res, outlineOnly) {
  const s = view.s;
  ctx.globalAlpha = alpha;
  sh.parts.forEach((p, i) => {
    if (p.shared) return;
    const [col, letter] = KIND[p.k] || KIND.other;
    const x = sx(X + p.x), y = sy(Y + p.y), w = p.w * s, h = p.h * s;
    const skipped = res && res.skipped.has(i);
    if (outlineOnly || skipped) {
      ctx.strokeStyle = col; ctx.lineWidth = 1; ctx.setLineDash(skipped ? [3, 3] : []);
      ctx.strokeRect(x + 1, y + 1, w - 2, h - 2); ctx.setLineDash([]);
      return;
    }
    const inset = (p.k === 'belt' || p.k === 'ins' || p.k === 'pole' || p.k === 'pipe') ? s * 0.18 : Math.max(0.5, s * 0.06);
    ctx.fillStyle = col; ctx.fillRect(x + inset, y + inset, w - 2 * inset, h - 2 * inset);
    if ((p.k === 'belt' || p.k === 'ins' || p.k === 'ubelt') && s >= 7) {
      const d = { 0: [0, -1], 4: [1, 0], 8: [0, 1], 12: [-1, 0] }[p.d] || [0, -1];
      const cx = x + w / 2, cy = y + h / 2, r = s * 0.28;
      ctx.fillStyle = '#13242e'; ctx.beginPath();
      ctx.moveTo(cx + d[0] * r, cy + d[1] * r);
      ctx.lineTo(cx - d[0] * r * 0.6 - d[1] * r * 0.7, cy - d[1] * r * 0.6 + d[0] * r * 0.7);
      ctx.lineTo(cx - d[0] * r * 0.6 + d[1] * r * 0.7, cy - d[1] * r * 0.6 - d[0] * r * 0.7);
      ctx.fill();
    }
    if (letter && s * Math.min(p.w, p.h) >= 14) {
      ctx.fillStyle = '#fff'; ctx.font = `700 ${Math.min(16, s * 0.9)}px Overpass, sans-serif`;
      ctx.textAlign = 'center'; ctx.textBaseline = 'middle'; ctx.fillText(letter, x + w / 2, y + h / 2 + 1);
    }
  });
  ctx.globalAlpha = 1;
}
function drawAreas(sh, X, Y, color) {
  ctx.strokeStyle = color; ctx.lineWidth = 1; ctx.setLineDash([2, 3]);
  for (const p of sh.parts) if (p.mine && !p.shared) ctx.strokeRect(sx(X + p.mine[0]) + 0.5, sy(Y + p.mine[1]) + 0.5, (p.mine[2] - p.mine[0] + 1) * view.s - 1, (p.mine[3] - p.mine[1] + 1) * view.s - 1);
  ctx.setLineDash([]);
}
function frame(sh, X, Y, color, width) {
  ctx.strokeStyle = color; ctx.lineWidth = width;
  ctx.strokeRect(sx(X) - width / 2, sy(Y) - width / 2, sh.w * view.s + width, sh.h * view.s + width);
}

function draw() {
  const w = W(), h = H();
  ctx.fillStyle = '#e9e6d6'; ctx.fillRect(0, 0, w, h);
  ctx.imageSmoothingEnabled = false;
  ctx.drawImage(terrain, sx(BX0), sy(BY0), GW * view.s, GH * view.s);
  if (view.s >= 8) {
    ctx.strokeStyle = 'rgba(19,36,46,.07)'; ctx.lineWidth = 1; ctx.beginPath();
    for (let x = tx(0); x <= tx(w) + 1; x++) { ctx.moveTo(Math.round(sx(x)) + .5, 0); ctx.lineTo(Math.round(sx(x)) + .5, h); }
    for (let y = ty(0); y <= ty(h) + 1; y++) { ctx.moveTo(0, Math.round(sy(y)) + .5); ctx.lineTo(w, Math.round(sy(y)) + .5); }
    ctx.stroke();
  }
  // the landing
  ctx.strokeStyle = '#d6127e'; ctx.lineWidth = 2; ctx.beginPath();
  ctx.arc(sx(0), sy(0), 6, 0, Math.PI * 2); ctx.moveTo(sx(0) - 10, sy(0)); ctx.lineTo(sx(0) + 10, sy(0)); ctx.moveTo(sx(0), sy(0) - 10); ctx.lineTo(sx(0), sy(0) + 10); ctx.stroke();

  const later = $('later').checked, areas = $('areas').checked;
  for (const s of SLOTS) {
    const a = plan.at[s.id]; if (!a || (ghost && ghost.s === s)) continue;
    const sh = shapeOf(s);
    if (standsAt(s, cur)) {
      const res = s.res;
      const mine = s.stage.index === cur;
      drawShape(sh, a.x, a.y, mine ? 1 : 0.55, res);
      if (areas) drawAreas(sh, a.x, a.y, 'rgba(19,36,46,.55)');
      if (mine) frame(sh, a.x, a.y, res && !res.ok ? '#c62828' : '#13242e', 1.5);
      else if (res && !res.ok) frame(sh, a.x, a.y, '#c62828', 1.5);
    } else if (later && s.from > cur) {
      drawShape(sh, a.x, a.y, 0.5, null, true);
    } else if (s.until <= cur && s.from <= cur && later) {
      drawShape(sh, a.x, a.y, 0.25, null, true);
    }
  }
  if ($('lines').checked) {
    // the belts laid between blueprints, tile by tile; a pair with no way: red, dashed, end to head
    const col = item => /copper/.test(item) ? '#c0601e' : /iron/.test(item) ? '#3c6a96' : '#555';
    for (const l of links(cur)) {
      if (l.failed) {
        ctx.strokeStyle = '#c62828'; ctx.lineWidth = 2; ctx.setLineDash([6, 4]);
        ctx.beginPath(); ctx.moveTo(sx(l.a[0]), sy(l.a[1])); ctx.lineTo(sx(l.b[0]), sy(l.b[1])); ctx.stroke(); ctx.setLineDash([]);
        continue;
      }
      ctx.fillStyle = col(l.item); ctx.globalAlpha = l.from === cur ? 0.95 : 0.6;
      for (const [x, y] of l.tiles) ctx.fillRect(sx(x) + view.s * .2, sy(y) + view.s * .2, view.s * .6, view.s * .6);
      ctx.globalAlpha = 1;
    }
  }
  if ($('patches').checked) {
    ctx.font = '700 12px Overpass, sans-serif'; ctx.textAlign = 'center'; ctx.textBaseline = 'middle';
    for (const p of PATCHES) {
      if (p.fit < 4 || p.ore === 'crude-oil') continue;
      const x = sx(p.cx + 0.5), y = sy(p.cy + 0.5);
      if (x < -60 || y < -20 || x > w + 60 || y > h + 20) continue;
      const stages = patchStages(p), text = p.name + (stages.length ? ' · ' + stages.join(' ') : '');
      const tw = ctx.measureText(text).width + 10;
      ctx.fillStyle = 'rgba(255,255,251,.85)'; ctx.fillRect(x - tw / 2, y - 9, tw, 18);
      ctx.strokeStyle = ORE_COLOR[p.ore] || '#999'; ctx.lineWidth = 2; ctx.strokeRect(x - tw / 2, y - 9, tw, 18);
      ctx.fillStyle = '#13242e'; ctx.fillText(text, x, y + 1);
    }
  }
  if (sel && plan.at[sel] && !ghost) { const s = SLOT[sel], a = plan.at[sel]; frame(shapeOf(s), a.x, a.y, '#d6127e', 3); }
  if (ghost) {
    const sh = shapeOf(ghost.s), r = check(ghost.s, ghost.x, ghost.y, sh);
    ghost.res = r;
    drawShape(sh, ghost.x, ghost.y, 0.75, r);
    drawAreas(sh, ghost.x, ghost.y, r.ok ? 'rgba(47,138,62,.9)' : 'rgba(198,40,40,.9)');
    ctx.fillStyle = 'rgba(198,40,40,.45)';
    for (const [x, y] of r.bad) ctx.fillRect(sx(x), sy(y), view.s, view.s);
    frame(sh, ghost.x, ghost.y, r.ok ? '#2f8a3e' : '#c62828', 2.5);
  }
}

// ---------------------------------------------------------------- side panel, counts, info
const recheck = () => plan.routes ? chipReroute() : rebuildOcc();
function renderStages() {
  const box = $('stages'); box.innerHTML = '';
  let ms = null;
  for (const st of STAGES) {
    if (st.milestone !== ms) {
      ms = st.milestone;
      const m = document.createElement('div'); m.className = 'ms'; m.textContent = 'Веха ' + ms; box.append(m);
    }
    const el = document.createElement('div');
    el.className = 'st' + (st.index === cur ? ' cur' : st.index < cur ? ' past' : '');
    el.dataset.stage = st.index;
    const r = st.replay;
    const what = st.research.length ? 'исследование: ' + st.research.join(', ') : r ? r.what : 'свой этап мода';
    el.innerHTML = `<div class="h"><span class="id">${st.id}</span><span class="tm">${r ? r.time : ''}${st.at ? ' · at ' + st.at : ''}</span>` +
      `${st.optional ? '<span class="tag">optional</span>' : ''}${st.fill.length ? '<span class="tag">fill</span>' : ''}</div>` +
      `<div class="what">${what}${st.remove.length ? ' · снимает ' + st.remove.join(', ') : ''}</div>`;
    const slots = SLOTS.filter(s => s.stage === st);
    if (slots.length || st.fill.length) {
      const row = document.createElement('div'); row.className = 'slots';
      for (const s of slots) {
        const c = document.createElement('span');
        const res = s.res;
        c.className = 'slot' + (res ? (res.ok ? ' ok' : ' bad') : '') + (sel === s.id ? ' sel' : '') + (s.until <= cur ? ' rm' : '');
        c.dataset.slot = s.id; c.title = `${s.id} ${bpOf(s).layouts[0].label}`;
        c.innerHTML = `<i></i>${s.name}${res && bpOf(s).partial ? ` <span class="tm">${res.built}/${res.drills}</span>` : ''}`;
        row.append(c);
      }
      if (st.fill.length) {
        const add = document.createElement('button'); add.className = 'small'; add.type = 'button'; add.textContent = '+ пара'; add.dataset.fill = '1';
        const rm = document.createElement('button'); rm.className = 'small'; rm.type = 'button'; rm.textContent = '− пара'; rm.dataset.fill = '-1';
        add.dataset.stageId = rm.dataset.stageId = st.id;
        row.append(add, rm);
      }
      el.append(row);
    }
    box.append(el);
  }
  const c = box.querySelector('.st.cur'); if (c && !renderStages.quiet) c.scrollIntoView({ block: 'nearest' });
}
// What stands after stage i, counted as the metrics need it (a partial blueprint's skipped drills and
// a shared blueprint's borrowed buildings left out).
function tally(i) {
  const t = { bd: {}, ed: {}, furn: {}, stone: 0, burnerFurn: 0, asm: {}, labs: 0, boilers: 0, engines: 0, pumps: 0, ins: 0, perPatch: {} };
  for (const s of SLOTS) {
    if (!plan.at[s.id] || !standsAt(s, i)) continue;
    const bp = bpOf(s), sh = shapeOf(s), a = plan.at[s.id], res = s.res;
    const burner = sh.parts.some(p => p.k === 'bdrill');
    sh.parts.forEach((p, k) => {
      if (p.shared || (res && res.skipped.has(k))) return;
      const add = (o, key) => { o[key] = (o[key] || 0) + 1; };
      if (p.k === 'bdrill' || p.k === 'edrill') {
        add(p.k === 'bdrill' ? t.bd : t.ed, bp.resource);
        const pt = patchAt(a.x + (p.mine[0] + p.mine[2] >> 1), a.y + (p.mine[1] + p.mine[3] >> 1));
        if (pt) add(t.perPatch, pt.key);
      } else if (p.k === 'furnace') {
        const feed = bp.resource && bp.resource !== 'water' ? bp.resource : bp.takes[0];
        if (feed) add(t.furn, feed);
        if (p.n === 'stone-furnace') t.stone++;
        if (burner) t.burnerFurn++;
      } else if (p.k === 'asm') add(t.asm, p.r || '?');
      else if (p.k === 'lab') t.labs++;
      else if (p.k === 'boiler') t.boilers++;
      else if (p.k === 'engine') t.engines++;
      else if (p.k === 'pump') t.pumps++;
      else if (p.k === 'ins' && p.n !== 'burner-inserter') t.ins++;
    });
  }
  return t;
}
const MW = { engine: 0.9, boiler: 1.8, pump: 36, ed: 0.09, asm: 0.075, lab: 0.06, ins: 0.013 };
const COAL_MJ = 4, PACK = { 'automation-science-pack': 5, 'logistic-science-pack': 6 };
const f1 = v => (Math.round(v * 10) / 10).toLocaleString('ru-RU');
const sumv = o => Object.values(o).reduce((a, b) => a + b, 0);
// What the engines can give against what the machines draw at full load, MW.
function powerOf(t) {
  const cap = Math.min(t.engines * MW.engine, t.boilers * MW.boiler, t.pumps * MW.pump);
  return { cap, load: sumv(t.ed) * MW.ed + sumv(t.asm) * MW.asm + t.labs * MW.lab + t.ins * MW.ins };
}

// ---------------------------------------------------------------- fuel by hand
// Who the bot fuels by hand (Refuel: every burner a blueprint gives no fuel): a stop of the refuel
// round gives 20 coal (Refuel.levels.amount).
const HAND_LOAD = 20, KW = { 'burner-mining-drill': 150, 'stone-furnace': 90 };
function handFuel(i) {
  const t = tally(i), { cap, load } = powerOf(t);
  const row = (label, n, perMin) => ({ label, n, coal: n * perMin, stops: n * perMin / HAND_LOAD });
  const c = { drill: 0, furn: 0, block: 0 };
  for (const s of SLOTS) {
    if (!plan.at[s.id] || !standsAt(s, i)) continue;
    const onBelt = bpOf(s).takes.some(x => /-ore$/.test(x)), res = s.res;
    shapeOf(s).parts.forEach((p, k) => {
      if (p.shared || (res && res.skipped.has(k))) return;
      if (p.n === 'burner-mining-drill') c.drill++;
      else if (p.n === 'stone-furnace') { if (onBelt) c.block++; else c.furn++; }
    });
  }
  const min = kw => kw / 1000 / COAL_MJ * 60;   // coal a minute at full burn
  const boil = t.boilers ? Math.min(load, cap) / COAL_MJ * 60 / t.boilers : 0;
  const rows = [row('буры на топливе', c.drill, min(KW['burner-mining-drill'])), row('печи у буров', c.furn, min(KW['stone-furnace'])),
    row('печи на лентах', c.block, min(KW['stone-furnace'])), row('бойлеры', t.boilers, boil)];
  return { rows, stops: rows.reduce((n, r) => n + r.stops, 0) };
}

function renderCounts() {
  const t = tally(cur), st = STAGES[cur];
  const out = [];
  // mining against smelting, per ore: drills give, furnaces take (a column is 15 drills = 24 furnaces)
  const ores = [...new Set([...Object.keys(t.bd), ...Object.keys(t.ed), ...Object.keys(t.furn)])].filter(o => o !== 'water');
  const rows = ores.map(o => {
    const give = (t.bd[o] || 0) * RATE.bd + (t.ed[o] || 0) * RATE.ed, take = (t.furn[o] || 0) * RATE.furnace;
    const drills = [t.bd[o] ? `${t.bd[o]} б` : '', t.ed[o] ? `${t.ed[o]} э` : ''].filter(Boolean).join(' + ');
    const warn = take > 0 && give < take * 0.8 ? ' class="p"' : '';
    return `<tr><td><span class="sw" style="background:${ORE_COLOR[o] || '#999'}"></span>${ORE_RU[o] || o}</td><td>${drills}</td>` +
      `<td title="руды в с (полос)">${f1(give)} <span class="m">(${f1(give / RATE.belt)})</span></td>` +
      `<td${warn} title="печей; сколько руды в с они берут">${t.furn[o] ? `${t.furn[o]} п · ${f1(take)}` : ''}</td></tr>`;
  });
  out.push(`<b>После ${st.id}</b><table class="mt"><tr class="m"><td></td><td>буры</td><td>руда/с</td><td>печи</td></tr>${rows.join('') || '<tr><td class="m" colspan="4">ничего</td></tr>'}</table>`);
  // power: what the engines can give against what the machines draw at full load
  const { cap, load } = powerOf(t);
  out.push(`<div${load > cap ? ' class="p"' : ''}>Энергия: ${f1(cap)} МВт, нагрузка до ${f1(load)} <span class="m">(${t.boilers} бойл., ${t.engines} маш.)</span></div>`);
  // coal: burners, stone furnaces and boilers against the coal drills
  const coalNeed = sumv(t.bd) * 0.15 / COAL_MJ + t.stone * 0.09 / COAL_MJ + Math.min(load, cap) / COAL_MJ;
  const coalGive = (t.bd.coal || 0) * RATE.bd + (t.ed.coal || 0) * RATE.ed;
  out.push(`<div${coalGive < coalNeed ? ' class="p"' : ''}>Уголь: добыча ${f1(coalGive)}/с, расход до ${f1(coalNeed)}/с</div>`);
  // who the bot fuels by hand, and what each way of bringing coal to the furnaces on belts takes off it
  const hf = handFuel(cur);
  const frows = hf.rows.filter(r => r.n).map(r => `<tr><td>${r.label}</td><td>${r.n}</td><td>${f1(r.coal)}</td><td>${f1(r.stops)}</td></tr>`);
  out.push(`<details open><summary>Заправка: ≈${f1(hf.stops)} заходов/мин</summary><table class="mt"><tr class="m"><td></td><td>зданий</td><td>угля/мин</td><td>заходов/мин</td></tr>${frows.join('') || '<tr><td class="m" colspan="4">нечего заправлять</td></tr>'}</table>` +
    `<div class="m">заход — 20 угля (<code>Refuel</code>)</div></details>`);
  // science: the packs the milestone's research stages want, at the rate of the machines standing
  const section = STAGES.filter(s => s.milestone === st.milestone);
  const packs = {};
  for (const s of section) for (const [k, n] of Object.entries((s.replay && s.replay.packs) || {})) packs[k] = (packs[k] || 0) + n;
  const sci = Object.entries(packs).map(([k, n]) => {
    const recipe = k + '-science-pack', machines = t.asm[recipe] || 0, rate = machines * 0.5 / (PACK[recipe] || 5);
    return `${n} ${k === 'automation' ? 'красн.' : k === 'logistic' ? 'зелён.' : k}: ${machines ? `${machines} маш. → ${f1(n / rate / 60)} мин` : 'машин нет'}`;
  });
  out.push(`<div>Наука к ${st.milestone}: ${sci.join('; ') || '—'}; лабораторий ${t.labs}</div>`);
  // against the replay at the milestone (blueprints/milestones.lua: burner drills by ore, their furnaces, ...)
  const ms = D.milestones.find(m => m.tech === st.milestone);
  if (ms) {
    const ours = { iron: t.bd['iron-ore'] || 0, copper: t.bd['copper-ore'] || 0, coal: t.bd.coal || 0, stone: t.bd.stone || 0,
      furnaces: t.burnerFurn, labs: t.labs, red: t.asm['automation-science-pack'] || 0, green: t.asm['logistic-science-pack'] || 0, power: Math.round(cap * 1000) };
    const RU = { iron: 'буры железо', copper: 'буры медь', coal: 'буры уголь', stone: 'буры камень', furnaces: 'печи у буров', labs: 'лаборатории', red: 'красная наука', green: 'зелёная наука', power: 'энергия, кВт' };
    const cmp = Object.keys(RU).filter(k => ms.need[k] != null || ours[k]).map(k =>
      `<tr><td>${RU[k]}</td><td${(ours[k] || 0) < (ms.need[k] || 0) ? ' class="p"' : ''}>${ours[k] || 0}</td><td class="m">${ms.need[k] ?? 0}</td></tr>`);
    out.push(`<details open><summary>План / реплей к ${ms.minute} мин</summary><table class="mt">${cmp.join('')}</table></details>`);
  }
  // the belts connect_belts lays (and the pairs it finds no way for), how far out the base reaches, the walk
  const ls = links(cur), laid = ls.filter(l => !l.failed), noway = ls.filter(l => l.failed);
  let far = 0;
  for (const s of SLOTS) if (plan.at[s.id] && standsAt(s, cur)) { const [x, y] = centre(s); far = Math.max(far, Math.hypot(x, y)); }
  const uf = unfed(cur);
  out.push(`<div${uf.noway ? ' class="p"' : ''} title="ленты, что положил бы connect_belts; голова без ленты — ни от одного конца её предмета нет пути (мод пишет «No way» на каждую пару)">Ленты между чертежами: ${laid.length}, ${laid.reduce((n, l) => n + l.d, 0)} кл.${uf.noway ? `; без ленты ${uf.noway}: ${uf.nowayList.join(', ')}` : ''}</div>`);
  out.push(`<div>База до ${Math.round(far)} кл. от высадки; ходьба между стройками ${Math.round(walkTo(cur))} кл.</div>`);
  // what runs on the belts: plates smelted from them, on belts and into chests, what the takers get
  const fs = flowSums(cur), pl = k => f1(fs.smelt[k] || 0);
  out.push(`<div>Плавят с лент: железо ${pl('iron-ore')}, медь ${pl('copper-ore')} пл/с; на ленту ${f1(fs.belt)}, в сундуки ${f1(fs.chest)}</div>`);
  const takers = Object.keys(fs.want).map(k => `${k === 'iron-plate' ? 'железо' : k === 'copper-plate' ? 'медь' : k} ${f1(fs.got[k])} из ${f1(fs.want[k])}`);
  if (takers.length) out.push(`<div title="сборщики, что берут плиты с ленты: сколько до них доходит против того, что они взяли бы при полной работе">Сборщикам доходит: ${takers.join(', ')} пл/с (из того, что взяли бы при полной работе)</div>`);

  const placed = SLOTS.filter(s => plan.at[s.id]).length, bad = SLOTS.filter(s => s.res && !s.res.ok).length;
  out.push(`<div class="help">Поставлено ${placed} из ${SLOTS.length}${bad ? `, <span style="color:var(--bad)">с ошибкой ${bad}</span>` : ''}</div>`);
  $('counts').innerHTML = out.join('');
  renderPatches(t);
}

// The patch list: name (electric drills that fit; the bot's count after the slash), distance from the
// landing, drills of ours on it now, and the stages it is kept for.
function renderPatches(t) {
  const list = PATCHES.filter(p => p.fit >= 4 && p.ore !== 'crude-oil').sort((a, b) => a.dist - b.dist);
  $('patchList').innerHTML = list.map(p => `<div class="pr" data-key="${p.key}">` +
    `<span class="sw" style="background:${ORE_COLOR[p.ore] || '#999'}"></span><b>${p.name}</b>` +
    `<span class="m" title="буров по сетке колонн / из них целиком на руде (только такие считает план мода; бот ставит и с краю)">${p.fit}/${p.strict}</span>` +
    `<span class="m">${p.dist} кл.</span><span title="наших буров на ней после этапа">${t.perPatch[p.key] || 0}</span>` +
    `<input type="text" value="${patchStages(p).join(' ')}" placeholder="все этапы" aria-label="Этапы для залежи ${p.name}"></div>`).join('');
}
function renderInfo() {
  const lines = [];
  const s = ghost ? ghost.s : sel && SLOT[sel];
  if (s) {
    const bp = bpOf(s), sh = shapeOf(s), a = ghost || plan.at[s.id], res = ghost ? ghost.res : s.res;
    lines.push(`<b>${s.name}</b> <span class="m">${s.id} · ${sh.w}×${sh.h}${bp.layouts.length > 1 ? ` · вариант ${vOf(s) + 1}/${bp.layouts.length} (V)` : ''}</span>`);
    lines.push(`<div class="m">${sh.label}</div>`);
    const facts = [];
    if (bp.resource) facts.push(bp.resource === 'water' ? 'у воды' : 'добывает ' + (ORE_RU[bp.resource] || bp.resource));
    if (bp.takes.length) facts.push('берёт ' + bp.takes.join(', '));
    if (bp.sends.length) facts.push('отдаёт ' + bp.sends.join(', '));
    if (bp.partial) facts.push(`частичный, от ${bp.partial} буров`);
    if (s.until !== Infinity) facts.push('снимается в ' + STAGES[s.until].id);
    if (facts.length) lines.push(`<div>${facts.join(' · ')}</div>`);
    if (a && res) {
      lines.push(`<div>x ${a.x}, y ${a.y}${res.drills ? ` · бот поставит буров: ${res.built} из ${res.drills} (план считает только целиком на руде: ${res.placed})` : ''}</div>`);
      lines.push(res.ok ? '<div class="g">Бот здесь построит</div>' : `<div class="p">${res.problems.join('; ')}</div>`);
    } else lines.push('<div class="m">Не поставлен: щёлкните по карте или нажмите A — ближайшее место, как ищет бот.</div>');
  } else {
    lines.push('<b>Расстановка</b><div class="help">Выберите чертёж этапа слева и щёлкните по карте. Поставленный — тащите мышью. ' +
      'Колесо — масштаб, перетаскивание пустого места — сдвиг. A — поставить выбранный, как бот; Del — снять; V — вариант; Esc — отмена; ←/→ — этап.</div>');
  }
  if (hover) {
    const o = oreAt(hover[0], hover[1]);
    const here = (occ.get(hover[0] + ',' + hover[1]) || []).filter(x => standsAt(x.s, cur)).map(x => `${x.s.name} (${x.s.id})`);
    lines.push(`<div class="m" style="margin-top:6px">клетка ${hover[0]}, ${hover[1]} · ${waterAt(hover[0], hover[1]) ? 'вода' : inBox(hover[0], hover[1]) && rock[idx(hover[0], hover[1])] ? 'скала' : o ? ORE_RU[o] || o : 'земля'}${here.length ? ' · ' + here.join(', ') : ''}</div>`);
  }
  $('info').innerHTML = lines.join('');
}
function render() {
  $('stage').value = cur;
  const st = STAGES[cur];
  $('clock').textContent = `${st.id} · ${st.index + 1}/${STAGES.length}`;
  renderStages(); renderCounts(); renderInfo(); draw();
}
function changed() { save(); recheck(); render(); }

// ---------------------------------------------------------------- input
function setStage(i) { cur = Math.max(0, Math.min(STAGES.length - 1, i)); plan.cur = cur; save(); render(); }
function select(id, pick) {
  sel = id; ghost = null;
  const s = SLOT[id];
  if (s.stage.index !== cur) { cur = s.stage.index; plan.cur = cur; }
  const a = plan.at[id];
  if (a) { const sh = shapeOf(s); view.x = a.x + sh.w / 2; view.y = a.y + sh.h / 2; if (view.s < 6) view.s = 6; }
  else if (pick !== false) ghost = { s, x: hover ? hover[0] : Math.round(view.x), y: hover ? hover[1] : Math.round(view.y) };
  render();
}
$('stages').addEventListener('click', e => {
  const b = e.target.closest('button[data-fill]');
  if (b) {
    const st = STAGE[b.dataset.stageId];
    plan.fills[st.id] = Math.max(0, (plan.fills[st.id] ?? 1) + Number(b.dataset.fill));
    rebuildSlots(); changed(); return;
  }
  const c = e.target.closest('.slot');
  if (c) { select(c.dataset.slot); return; }
  const st = e.target.closest('.st');
  if (st) { sel = null; ghost = null; setStage(Number(st.dataset.stage)); }
});
$('stage').max = STAGES.length - 1;
$('stage').addEventListener('input', e => setStage(Number(e.target.value)));
$('prev').onclick = () => setStage(cur - 1);
$('next').onclick = () => setStage(cur + 1);
for (const id of ['later', 'lines', 'areas', 'patches']) $(id).onchange = draw;
$('patchList').addEventListener('change', e => {
  const row = e.target.closest('.pr'); if (!row) return;
  const stages = parseStages(e.target.value);
  if (stages.length) plan.patches[row.dataset.key] = { stages }; else delete plan.patches[row.dataset.key];
  changed();
});
$('patchList').addEventListener('click', e => {
  const row = e.target.closest('.pr'); if (!row || e.target.tagName === 'INPUT') return;
  const p = PATCHES.find(o => o.key === row.dataset.key);
  view.x = p.cx; view.y = p.cy; view.s = Math.max(view.s, 4); draw();
});
$('fit').onclick = fit;
$('seed').innerHTML = SEEDS.map(k => `<option value="${k}">${k}</option>`).join('');
$('seed').value = SEED;
$('seed').onchange = () => { localStorage.setItem('aimod-planner:seed', $('seed').value); location.search = '?seed=' + $('seed').value; };
const tellFailed = () => {
  const failed = SLOTS.filter(s => !plan.at[s.id]).map(s => s.id);
  if (failed.length) $('info').insertAdjacentHTML('beforeend', `<div class="p">Нет места: ${failed.join(', ')}</div>`);
};
$('autoAll').onclick = () => {
  // nothing placed yet and the orientation left to the map: picked on the way
  if ((plan.orientAuto || plan.mirrorAuto) && !SLOTS.some(s => plan.at[s.id])) return pickBest();
  chipPlaceAll();
  changed();
  tellFailed();
};
// Everything taken down and placed anew with the lines running `o`: how it went.
function placeAllIn(o, m = !!plan.mirror) {
  plan = { fills: {}, at: {}, patches: plan.patches, orient: o, orientAuto: plan.orientAuto, mirror: m, mirrorAuto: plan.mirrorAuto, cur,
    layout: plan.layout, layeredOpt: plan.layeredOpt };
  rebuildSlots(); rebuildOcc();
  chipPlaceAll();
  return report(o, m);
}
function report(o, m) {
  const last = STAGES.length - 1, ls = links(last), ed = tally(last).ed, fs = flowSums(last);
  const placed = SLOTS.filter(s => plan.at[s.id]).length, laid = ls.filter(l => !l.failed);
  const pair = k => `${f1(fs.got[k] || 0)}/${f1(fs.want[k] || 0)}`;
  const fm = flowModel(last, laid);
  const wl = laid.reduce((a, l) => a + fm.out(l.o, l.item) * l.d, 0), ug = laid.reduce((a, l) => a + l.tiles.filter(t => t[3] === 'i').length, 0);
  return { o, m, placed, total: SLOTS.length, missing: SLOTS.length - placed, bad: SLOTS.filter(s => s.res && !s.res.ok).length,
    hand: handFuel(last).stops, links: laid.length, belts: laid.reduce((n, l) => n + l.d, 0), wl: Math.round(wl), ug,
    ...unfed(last),
    drills: ['iron-ore', 'copper-ore', 'coal'].map(o => ed[o] || 0).join(' / '),
    smelt: sumv(fs.smelt), plates: ['iron-ore', 'copper-ore'].map(o => f1(fs.smelt[o] || 0)).join(' / '),
    onBelt: fs.belt, chest: fs.chest, takers: `${pair('iron-plate')} · ${pair('copper-plate')}`,
    walk: Math.round(walkTo(last)) };
}
// ---------------------------------------------------------------- the verdict: does the whole base stand on this map
// One yes or no for the map as placed now (everything of every stage at once, as the game's Plan:place_all does),
// with the rules that failed. Every rule is a count that must be 0; nothing is weighed against anything else.
//   blueprints  every name of the order is a blueprint of the library and parses (a name that does not is dropped
//               from SLOTS without a word)
//   placed      every building of a stage that is not `optional` has a spot: a blueprint the plan places ahead (a
//               net, a column, power) in the plan; one the bot puts where it can when it is built (labs, tanks:
//               `kind` null) has a spot among all that stands; a fill stage keeps its first pair
//   faults      no spot fails the mod's own check against everything that stands with it
//   overlap     (counted again here from the tiles, not by the plan's check) no tile holds two buildings or belts
//               standing at the same time
//   terrain     (the same, from the ground) no building on water, rock or outside the map, no belt on them, no
//               building but a mining one on ore
//   belts       every pair of blueprints that exchange an item has a belt between them
//   heads       every head that takes an item by belt has a belt feeding it

// (asked by verdict.js beside verdict(), its rule `joins`) The belts of the finished plan, a blueprint's or a laid one, that hand on to a belt of another one which is not
// meant to carry an item that comes: [{at, items, from, to, into}]. An end counts whether it is declared (`sends`) or not.
// What a belt is meant to carry is told by its own blueprint (`carries` of blueprints.js) or its own line, never by
// what the join would put on it: a line from an end that sends two items (`lanes`) carries both, and a copy stacked on
// the one before takes that one's products on the belt it puts its own on (Floorplan.carry_tiles).
function joins() {
  const all = [], tiles = new Map(), out = [];
  const lay = (who, s, x, y, d, kind, items, leads) => {
    const b = { who, s, x, y, d, kind, items, leads };
    all.push(b);
    const k = x + ',' + y;
    if (!tiles.has(k)) tiles.set(k, []);
    tiles.get(k).push(b);
  };
  for (const s of SLOTS) {
    const a = plan.at[s.id], bp = a && modBp(s);
    // (ground kept for nobody is never built)
    if (!bp || s.reserve) continue;
    bp.buildings.forEach((b, i) => {
      const proto = Blueprints.ENTITY[b.type];
      if (!bp.carries[i]) return;
      const turned = (a.turned || []).find(e => e.index === i);
      const t = Blueprints.footprint(proto, [b.x, b.y], b.direction);
      const kind = proto.type === 'splitter' ? 's' : proto.type === 'underground-belt' ? (b.belt_end === 'input' ? 'i' : 'o') : 'b';
      for (let x = t.x0; x <= t.x1; x++) for (let y = t.y0; y <= t.y1; y++) lay(s.id, s, a.x + x, a.y + y, turned ? turned.d * 4 : b.direction || 0, kind, bp.carries[i], bp.leads[i]);
    });
  }
  // (a tap's first tile is the other half of its splitter: it stands in the line it leaves)
  for (const b of BELTS) {
    const outs = b.o.id && plan.at[b.o.id] ? Object.entries(portsOf(shapeOf(b.o)).out) : [], own = (outs.find(([item]) => item === b.item) || [])[1];
    const items = own ? outs.filter(([, p]) => p[0] === own[0] && p[1] === own[1]).map(([item]) => item) : [b.item];
    for (const [x, y, d, kind] of b.tiles) lay(b.id, b, x, y, d * 4, kind, items);
  }
  for (const b of all) {
    if (b.kind === 'i') continue;   // (it hands on to its own exit)
    const x = b.x + DIRV[b.d][0], y = b.y + DIRV[b.d][1];
    for (const to of tiles.get(x + ',' + y) || []) {
      if (to.who === b.who || !overlaps(b.s, to.s)) continue;
      // (from the front nothing goes on, a splitter takes from behind only, an exit from its sides only)
      const turn = (to.d - b.d + 16) % 16;
      if (turn === 8 || (to.kind === 's' && turn !== 0) || (to.kind === 'o' && turn === 0)) continue;
      const copy = turn === 0 && b.s.name && b.s.name === to.s.name && to.leads && b.leads ? to.leads : [];
      const items = b.items.filter(item => !to.items.includes(item) && !copy.includes(item));
      if (items.length) out.push({ at: [b.x, b.y], items, from: b.who, to: to.who, into: to.items });
    }
  }
  return out;
}
function verdict() {
  const last = STAGES.length - 1, fails = [], fail = (rule, what) => fails.push({ rule, what });
  // blueprints
  // (the library holds more than the order names, and a layout with a burner drill has no mirrored form: only what
  // the order names, in the orientation placed)
  const named = new Set();
  for (const st of STAGES) for (const name of [...st.build, ...(st.fill || [])]) {
    if (named.has(name)) continue;
    named.add(name);
    if (!D.blueprints[name]) fail('blueprints', `${st.id}: ${name} is not in the library`);
    else if (!LIB.get(name, baseOrient())) fail('blueprints', `${name}: ${LIB.problems.filter(p => p.startsWith(name + ' ')).join('; ') || 'not made'}`);
  }
  // placed (what the mod places ahead is in the plan; the rest is tried on a plan of all that stands)
  const cellKind = id => PLAN.cell[id] && PLAN.cell[id].kind;
  const lateOnes = [];
  for (const s of SLOTS) {
    if (plan.at[s.id] || s.stage.optional) continue;
    if (cellKind(s.id)) fail('placed', `${s.id} ${s.name}: no spot`);
    else lateOnes.push(s);
  }
  for (const st of STAGES) if (st.fill.length && !st.optional && !(plan.fills[st.id] >= 1)) fail('placed', `${st.id}: not one pair of ${st.fill.join(' + ')} found a spot`);
  if (lateOnes.length) {
    const p = newPlan(true);
    fill(p);
    for (const s of lateOnes) {
      const c = cellOf(p, s);
      if (c && p.autoplace(c)) { p.put(c); }
      else fail('placed', `${s.id} ${s.name}: no spot among what stands`);
    }
  }
  // faults
  for (const s of SLOTS) if (s.res && !s.res.ok) fail('faults', `${s.id} ${s.name}: ${s.res.problems.join('; ')}`);
  // overlap, terrain: from the tiles of occ
  const map = PLAN.map, seen = new Set();
  for (const [k, list] of occ) {
    const [x, y] = k.split(',').map(Number);
    for (let i = 0; i < list.length; i++) for (let j = i + 1; j < list.length; j++) {
      const a = list[i], b = list[j];
      if (a.s === b.s || !overlaps(a.s, b.s)) continue;
      const bothBelts = a.p.laid && b.p.laid;   // (belts of different nets meet where one joins or taps another)
      if (bothBelts) continue;
      const id = [a.s.id, b.s.id].sort().join(' x ');
      if (!seen.has(id)) { seen.add(id); fail('overlap', `${a.s.id} ${a.s.name || ''} and ${b.s.id} ${b.s.name || ''} on ${x},${y}`); }
    }
    for (const e of list) {
      const name = e.s.name || e.s.id;
      if (!map.inside(x, y)) fail('terrain', `${e.s.id} ${name} outside the map at ${x},${y}`);
      else {
        const kk = map.key(x, y);
        if (map.water[kk]) fail('terrain', `${e.s.id} ${name} on water at ${x},${y}`);
        else if (map.blocked[kk]) fail('terrain', `${e.s.id} ${name} on rock at ${x},${y}`);
        else if (!e.p.laid && map.ore[kk] && (modBp(e.s).power || !modBp(e.s).resource) && !modBp(e.s).shared) fail('terrain', `${e.s.id} ${name} on ore at ${x},${y}`);
      }
    }
  }
  // belts, heads
  const un = unfed(last);
  for (const n of NOWAY.filter(n => standsAt(n, last))) fail('belts', `${n.o.id} ${n.o.name} > ${n.t.id} ${n.t.name} (${n.item}): no way`);
  for (const h of un.nowayList) fail('heads', `${h}: no belt`);
  const by = {};
  for (const f of fails) by[f.rule] = (by[f.rule] || 0) + 1;
  return { ok: fails.length === 0, fails, by };
}
plan.orientAuto = !!plan.orientAuto;   // (the mod builds with the lines running south unless told otherwise)
const showOrient = () => {
  $('orient').value = plan.orientAuto ? 'auto' : plan.orient || 'S';
  $('mirror').value = plan.mirrorAuto ? 'auto' : plan.mirror ? 'yes' : 'no';
  const chosen = plan.orient ? `выбрано ${ORIENT_RU[plan.orient]}${plan.mirror ? ', зеркально' : ''}` : '';
  $('orientNote').textContent = plan.orientAuto || plan.mirrorAuto ? (plan.orient ? `(${chosen})` : '(при расстановке)') : '';
};
showOrient();
$('orient').onchange = () => {
  const v = $('orient').value;
  plan.orientAuto = v === 'auto';
  if (!plan.orientAuto) plan.orient = v;
  if (plan.orientAuto || plan.mirrorAuto) return pickBest();
  placeAllIn(v); changed(); showOrient(); tellFailed();
};
$('layout').value = plan.layout || 'mod';
$('layout').onchange = () => {
  plan.layout = $('layout').value;
  placeAllIn(plan.orient || 'S'); changed(); showOrient(); tellFailed();
};
$('mirror').onchange = () => {
  const v = $('mirror').value;
  plan.mirrorAuto = v === 'auto';
  if (plan.mirrorAuto || plan.orientAuto) return pickBest(v === 'yes');
  placeAllIn(plan.orient || 'S', v === 'yes'); changed(); showOrient(); tellFailed();
};
// Each orientation tried with everything placed; the best kept: fewest
// blueprints with no place (a fill stage's last pair that finds none is taken back, not missing), then
// most placed (more fill pairs), fewest at fault, most plates smelted from belts (whole plates a
// second), fewest belt tiles between blueprints at the end.
function pickBest(mirrorNow = !!plan.mirror) {
  // the ways run: the four, or the one fixed; mirrored: both, or the one fixed
  const ways = plan.orientAuto ? ORIENTS : [plan.orient || 'S'], flips = plan.mirrorAuto ? [false, true] : [mirrorNow];
  const tried = [];
  for (const o of ways) for (const m of flips) tried.push(placeAllIn(o, m));
  const best = [...tried].sort((a, b) => a.missing - b.missing || a.noway - b.noway || b.placed - a.placed || a.bad - b.bad || Math.floor(b.onBelt) - Math.floor(a.onBelt) || a.belts - b.belts)[0];
  placeAllIn(best.o, best.m);
  changed();
  showOrient();
  const rows = tried.map(r => `<tr${r === best ? ' style="font-weight:700"' : ''}><td>${ORIENT_RU[r.o]}${r.m ? ', зеркало' : ''}</td><td>${r.placed}/${r.total}</td><td>${r.missing}</td><td>${r.bad}</td><td>${r.links} · ${r.belts}</td><td>${r.noway}</td><td>${r.plates}</td><td>${f1(r.onBelt)} / ${f1(r.chest)}</td><td>${r.takers}</td><td>${r.walk}</td><td>${f1(r.hand)}</td></tr>`);
  $('info').insertAdjacentHTML('beforeend', `<div>Направления для карты (последний этап), выбрано ${ORIENT_RU[best.o]}${best.m ? ', зеркально' : ''}:</div><table class="mt"><tr><td></td><td>встало</td><td>нет места</td><td>с ошибкой</td><td>лент · кл.</td><td>нет пути</td><td>плавят ж / м</td><td>на ленту / в сундук</td><td>сборщикам ж · м</td><td>ходьба, кл.</td><td>заходов/мин</td></tr>${rows.join('')}</table>`);
  tellFailed();
}
$('clearStage').onclick = () => { for (const s of SLOTS) if (s.stage.index === cur) delete plan.at[s.id]; delete plan.fills[STAGES[cur].id]; rebuildSlots(); changed(); };
$('clearAll').onclick = () => { if (confirm('Снять все чертежи со всех этапов?')) { plan = { fills: {}, at: {}, patches: plan.patches, orient: plan.orient, orientAuto: plan.orientAuto, mirror: plan.mirror, mirrorAuto: plan.mirrorAuto, cur, layout: plan.layout }; rebuildSlots(); changed(); } };

let drag = null;
function hitTest(x, y) {
  // the topmost placement standing at the current stage with a building on this tile
  const list = (occ.get(x + ',' + y) || []).filter(o => standsAt(o.s, cur));
  return list.length ? list[list.length - 1].s : null;
}
cv.addEventListener('pointerdown', e => {
  cv.setPointerCapture(e.pointerId);
  const x = tx(e.offsetX), y = ty(e.offsetY);
  if (e.button === 2) return;
  if (ghost) {
    if (ghost.res && ghost.res.ok || e.shiftKey) {
      plan.at[ghost.s.id] = { x: ghost.x, y: ghost.y, v: ghost.v || 0, o: ghost.o, tail: ghost.tail, after: ghost.res && ghost.res.after };
      sel = ghost.s.id; ghost = null; changed();
    }
    return;
  }
  const hit = hitTest(x, y);
  if (hit) {
    const a = plan.at[hit.id];
    sel = hit.id;
    drag = { slot: hit, dx: x - a.x, dy: y - a.y, moved: false, px: e.offsetX, py: e.offsetY };
  } else drag = { pan: true, px: e.offsetX, py: e.offsetY, vx: view.x, vy: view.y, moved: false };
});
cv.addEventListener('pointermove', e => {
  const x = tx(e.offsetX), y = ty(e.offsetY);
  hover = [x, y];
  if (drag && drag.pan) {
    view.x = drag.vx - (e.offsetX - drag.px) / view.s; view.y = drag.vy - (e.offsetY - drag.py) / view.s;
    drag.moved = true; draw(); return;
  }
  if (drag && drag.slot && !drag.moved && Math.hypot(e.offsetX - drag.px, e.offsetY - drag.py) > 4) {
    drag.moved = true;
    const a = plan.at[drag.slot.id];
    ghost = { s: drag.slot, x: a.x, y: a.y, v: a.v || 0, o: a.o, tail: a.tail, dx: drag.dx, dy: drag.dy };
    drag.old = { x: a.x, y: a.y, after: a.after };
  }
  if (ghost) {
    const sh = shapeOf(ghost.s);
    ghost.x = x - (ghost.dx ?? Math.floor(sh.w / 2)); ghost.y = y - (ghost.dy ?? Math.floor(sh.h / 2));
  }
  renderInfo(); draw();
});
cv.addEventListener('pointerup', e => {
  if (drag && drag.slot) {
    if (drag.moved && ghost) {
      // drop where it is if it fits (Shift: anyway), else back where it was
      const ok = ghost.res && ghost.res.ok || e.shiftKey;
      const at = ok ? ghost : drag.old;
      const after = ok ? ghost.res && ghost.res.after : drag.old.after;
      plan.at[ghost.s.id] = { x: at.x, y: at.y, v: ghost.v || 0, o: ghost.o, tail: ghost.tail, after };
      ghost = null; changed();
    } else render();
  }
  drag = null;
});
cv.addEventListener('contextmenu', e => { e.preventDefault(); if (ghost) { ghost = null; draw(); renderInfo(); } });
cv.addEventListener('pointerleave', () => { hover = null; renderInfo(); });
cv.addEventListener('wheel', e => {
  e.preventDefault();
  const wx = (e.offsetX - W() / 2) / view.s + view.x, wy = (e.offsetY - H() / 2) / view.s + view.y;
  view.s = Math.max(0.8, Math.min(48, view.s * Math.pow(1.0015, -e.deltaY)));
  view.x = wx - (e.offsetX - W() / 2) / view.s; view.y = wy - (e.offsetY - H() / 2) / view.s;
  draw();
}, { passive: false });
window.addEventListener('keydown', e => {
  if (e.target.closest('textarea,input[type=text]') || $('dlg').open) return;
  const s = sel && SLOT[sel];
  if (e.key === 'Escape') { ghost = null; sel = null; render(); }
  else if (e.key === 'ArrowRight') setStage(cur + 1);
  else if (e.key === 'ArrowLeft') setStage(cur - 1);
  else if ((e.key === 'Delete' || e.key === 'Backspace') && s) { delete plan.at[s.id]; ghost = null; changed(); }
  else if ((e.key === 'a' || e.key === 'ф') && s) { ghost = null; delete plan.at[s.id]; rebuildOcc(); if (!autoplace(s)) alert(`${s.name}: ${autoplace.why}`); select(s.id, false); changed(); }
  else if ((e.key === 'v' || e.key === 'м') && s && bpOf(s).layouts.length > 1) {
    const v = (vOf(s) + 1) % bpOf(s).layouts.length;
    if (ghost && ghost.s === s) ghost.v = v; else if (plan.at[s.id]) plan.at[s.id].v = v;
    changed();
  } else return;
  e.preventDefault();
});

function fit() {
  const placed = SLOTS.filter(s => plan.at[s.id] && standsAt(s, cur));
  let x0 = -30, y0 = -30, x1 = 30, y1 = 30;
  for (const s of placed) { const a = plan.at[s.id], sh = shapeOf(s); x0 = Math.min(x0, a.x); y0 = Math.min(y0, a.y); x1 = Math.max(x1, a.x + sh.w); y1 = Math.max(y1, a.y + sh.h); }
  view.x = (x0 + x1) / 2; view.y = (y0 + y1) / 2;
  view.s = Math.max(0.8, Math.min(24, Math.min(W() / (x1 - x0 + 20), (H() - 60) / (y1 - y0 + 20))));
  draw();
}

// ---------------------------------------------------------------- export, import
const asJson = () => JSON.stringify({ seed: SEED, plan: D.plan, fills: plan.fills, at: plan.at, patches: plan.patches, orient: plan.orient || 'S', orientAuto: !!plan.orientAuto, mirror: !!plan.mirror, mirrorAuto: !!plan.mirrorAuto }, null, 1);
function showText() { $('text').value = asJson(); }
$('export').onclick = () => { showText(); $('dlg').showModal(); };
$('close').onclick = () => $('dlg').close();
$('copy').onclick = () => navigator.clipboard.writeText($('text').value);
$('save').onclick = () => {
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([$('text').value], { type: 'text/plain' }));
  a.download = `layout-${SEED}.json`; a.click();
};
$('load').onclick = () => {
  try {
    const o = JSON.parse($('text').value);
    plan = { fills: o.fills || {}, at: o.at || {}, patches: o.patches || {}, orient: o.orient || 'S', orientAuto: !!o.orientAuto, mirror: !!o.mirror, mirrorAuto: !!o.mirrorAuto, cur };
    showOrient();
    rebuildSlots(); changed(); $('dlg').close();
  } catch (err) { alert('Не JSON: ' + err.message); }
};

// ---------------------------------------------------------------- start
$('src').textContent = `план ${D.plan} · карты из ${D.source} · ${D.made}`;
paintTerrain();
recheck();
window.addEventListener('resize', resize);
resize();
fit();
render();
