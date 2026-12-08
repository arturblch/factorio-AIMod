/*
  The base planner: the ground of one seed, the stages of a plan of blueprints/orders.lua, and where
  each blueprint of each stage stands. Checks a spot as BuildBlueprintTask:canBuildAtPosition does
  (land, the ore a drill mines and no other, nothing of ours under it, a blueprint that mines nothing
  off ore, water in front of a pump), with every placement standing from its stage until a later
  stage's `remove` takes it down. Data: data.js, from build-data.js.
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
const oreAt = (x, y) => inBox(x, y) ? ORES[ore[idx(x, y)] - 1] || null : null;
const waterAt = (x, y) => !inBox(x, y) || water[idx(x, y)] === 1;

// ---------------------------------------------------------------- stages and slots
// A slot is one blueprint of one stage: `build` entries one each, `fill` as many pairs as the plan says.
const STAGES = [];
for (const s of D.sections) for (const st of s.stages) { st.milestone = s.milestone; st.index = STAGES.length; STAGES.push(st); }
const STAGE = Object.fromEntries(STAGES.map(s => [s.id, s]));
const KEY = `aimod-planner:${SEED}:${D.plan}`;
let plan = load() || { fills: {}, at: {} };   // fills: stage -> pairs; at: slot id -> {x, y, v}

plan.patches = plan.patches || {};             // patch key -> {stages: [stage id]}: which stages mine it

// ---------------------------------------------------------------- patches
// Ore tiles of one kind within 2 tiles of each other make a patch. Its size is told in electric drills,
// as speedrunners name patches ("iron 87"): drills in columns either side of a belt, every 7 tiles across
// and 3 down (IronDrills), the best offset; `fit` counts a drill whose centre is on the patch, `strict`
// one whose whole 5x5 area is this ore (what the bot builds: canBuildAtPosition).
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
  return out.filter(s => D.blueprints[s.name]);
}
let SLOTS = [], SLOT = {};
function rebuildSlots() {
  SLOTS = STAGES.flatMap(slotsOf);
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

const bpOf = s => D.blueprints[s.name];
let ghost = null;                   // {s, x, y, v} following the mouse
const vOf = s => ghost && ghost.s === s ? ghost.v || 0 : (plan.at[s.id] && plan.at[s.id].v) || 0;
const shapeOf = s => oriented(bpOf(s), vOf(s), s);

// ---------------------------------------------------------------- orientation of the base
// Speedrunners pick one orientation for the whole run (research.md, section 8, rule 1). Every belt
// blueprint of the library runs south; with another orientation every blueprint is turned the same
// way (its buildings, the areas its drills mine, the water in front of a pump, its belt ends), so the
// lines run that way. `plan.orient`: the way the lines run, S (the library's), W, N or E; `plan.orientAuto`
// (the default of a new plan): the best of the four for the map, picked when everything is placed.
const ORIENTS = ['S', 'W', 'N', 'E'];                 // clockwise quarter turns from the library's
const ORIENT_RU = { S: 'на юг', W: 'на запад', N: 'на север', E: 'на восток' };
const turnsNow = () => Math.max(0, ORIENTS.indexOf(plan.orient || 'S'));
// The way the lines run (v) and the axis across them (u), so that across = x when they run south.
const lineV = () => [[0, 1], [-1, 0], [0, -1], [1, 0]][turnsNow()];
const along = (x, y) => { const [vx, vy] = lineV(); return x * vx + y * vy; };
const across = (x, y) => { const [vx, vy] = lineV(); return x * vy - y * vx; };
// A shape turned clockwise by a quarter: tile x, y of a w x h shape goes to h-1-y, x.
function turn1(sh) {
  const H = sh.h, pt = ([x, y]) => [H - 1 - y, x];
  const parts = sh.parts.map(p => {
    const q = { ...p, x: H - p.y - p.h, y: p.x, w: p.h, h: p.w };
    if (p.d != null) q.d = (p.d + 4) % 16;
    if (p.mine) q.mine = [H - 1 - p.mine[3], p.mine[0], H - 1 - p.mine[1], p.mine[2]];
    if (p.water) q.water = p.water.map(pt);
    return q;
  });
  const port = ([x, y, d]) => [H - 1 - y, x, (d + 4) % 16];
  return { ...sh, w: sh.h, h: sh.w, parts, ports: { in: sh.ports.in.map(port), out: sh.ports.out.map(port) } };
}
// A shape flipped left-right (util/orientation.lua: x -> -x, a direction d -> 16 - d, before the turns).
function mirror1(sh) {
  const W = sh.w, md = d => (16 - d) % 16, pt = ([x, y]) => [W - 1 - x, y];
  const parts = sh.parts.map(p => {
    const q = { ...p, x: W - p.x - p.w };
    if (p.d != null) q.d = md(p.d);
    if (p.mine) q.mine = [W - 1 - p.mine[2], p.mine[1], W - 1 - p.mine[0], p.mine[3]];
    if (p.water) q.water = p.water.map(pt);
    return q;
  });
  const port = ([x, y, d]) => [W - 1 - x, y, md(d)];
  return { ...sh, parts, ports: { in: sh.ports.in.map(port), out: sh.ports.out.map(port) } };
}
const mirrorCache = new Map();
const mirrored = sh => { if (!mirrorCache.has(sh)) mirrorCache.set(sh, mirror1(sh)); return mirrorCache.get(sh); };
// A burner drill drops at an offset that is not symmetric, so a layout with one is no layout flipped
// (the mod's library falls back to the turned one the same way): such a blueprint is never mirrored.
const mirrorable = bp => !bp.variants.some(v => v.parts.some(p => p.n === 'burner-mining-drill'));
// Every blueprint in the base's one orientation, as the mod has it (`-Orient`, `-Mirror`).
const oriented = (bp, v) => turned(bp.variants[Math.min(v, bp.variants.length - 1)], turnsNow(), mirrorable(bp) && !!plan.mirror);
const turnedCache = new Map();
function turned(sh, n = turnsNow(), mir = false) {
  if (mir) sh = mirrored(sh);
  if (!n) return sh;
  if (!turnedCache.has(sh)) turnedCache.set(sh, [sh]);
  const list = turnedCache.get(sh);
  for (let k = list.length; k <= n; k++) list[k] = turn1(list[k - 1]);
  return list[n];
}
const overlaps = (a, b) => a.from < b.until && b.from < a.until;
const standsAt = (s, i) => s.from <= i && i < s.until;

// ---------------------------------------------------------------- what stands where
// tile -> [{s, p}]: the buildings of every placement (a blueprint's shared buildings are another's) and
// the belts laid between them (`s` then the belt: {id, item, o, t, from, until, tiles}).
let occ = new Map();
let BELTS = [], NOWAY = [];        // the belts laid, the pairs with no way (connect_belts: "No way")
// tile -> [{s, item, out}]: the tile ahead of each end and behind each head of what is placed, where its
// line runs or is to run; nothing else is built on it (ConnectBelts.port_tiles, onPortTile)
let PORT_AT = new Map();
const occAdd = (x, y, e) => { const k = x + ',' + y; if (!occ.has(k)) occ.set(k, []); occ.get(k).push(e); };
// Built in the order of the plan: each placement is checked against those before it (what stands
// when it is built: the later one of two that collide is the one at fault), and a partial
// blueprint's drills that find no room take none. The belts between what stands
// are the plan's nets (chip.js: layRoutes), and they take their tiles from what comes later.
function rebuildOcc() {
  occ = new Map(); BELTS = []; NOWAY = []; PORT_AT = new Map();
  for (const s of SLOTS) {
    const a = plan.at[s.id]; if (!a) { s.res = null; continue; }
    s.res = check(s, a.x, a.y, shapeOf(s), false, a.after && a.after.item);
    shapeOf(s).parts.forEach((p, i) => {
      if (p.shared || s.res.skipped.has(i)) return;
      for (let x = p.x; x < p.x + p.w; x++) for (let y = p.y; y < p.y + p.h; y++) occAdd(a.x + x, a.y + y, { s, p });
    });
    const pp = portsOf(shapeOf(s), bpOf(s));
    for (const [kind, ahead] of [['out', 1], ['in', -1]]) for (const [item, p] of Object.entries(pp[kind])) {
      const [dx, dy] = DIRV[p[2]] || [0, 1], k = (a.x + p[0] + dx * ahead) + ',' + (a.y + p[1] + dy * ahead);
      if (!PORT_AT.has(k)) PORT_AT.set(k, []);
      PORT_AT.get(k).push({ s, item, out: kind === 'out' });
    }
  }
  layRoutes();
}
// A spot for slot `s` at x, y: what is wrong with it. Mirrors BuildBlueprintTask:canBuildAtPosition;
// a partial blueprint's drills go where they can (skipped otherwise), at least `partial` of them.
function check(s, X, Y, shape = shapeOf(s), quick = false, inLine = null) {
  const bp = bpOf(s);
  const bad = [], skipped = new Set(), why = new Set();
  let drills = 0, placed = 0;
  const others = (x, y) => (occ.get(x + ',' + y) || []).filter(o => o.s !== s && overlaps(o.s, s));
  shape.parts.forEach((p, i) => {
    if (quick && !bp.partial && bad.length) return;   // (a search: the first fault is enough)
    const isDrill = p.k === 'bdrill' || p.k === 'edrill';
    const mine = [];
    const fail = (x, y, w) => { mine.push([x, y]); why.add(w); };
    if (p.shared) {
      // must stand on the same building of another blueprint (a burner column's furnaces)
      const o = others(X + p.x, Y + p.y).find(o => o.p.n === p.n && o.s.from <= s.from);
      if (!o) fail(X + p.x, Y + p.y, `общие ${p.n === 'stone-furnace' ? 'печи' : 'здания'} должны совпасть с колонной`);
    } else {
      for (let x = X + p.x; x < X + p.x + p.w; x++) for (let y = Y + p.y; y < Y + p.y + p.h; y++) {
        if (!inBox(x, y)) { fail(x, y, 'за краем карты'); continue; }
        if (waterAt(x, y)) fail(x, y, 'на воде');   // (a pump too stands on land, its front over water)
        const here = others(x, y);
        if (here.length) fail(x, y, here.some(o => o.p.laid) ? 'занято лентой' : 'занято');
        else if ((PORT_AT.get(x + ',' + y) || []).some(o => o.s !== s && overlaps(o.s, s) && !(inLine && o.out && o.item === inLine)))
          fail(x, y, 'здесь пойдёт лента от конца или к голове');
        if (!bp.resource && !bp.shared && oreAt(x, y)) fail(x, y, 'на руде (бот ставит такие только вне руды)');
      }
      for (const [x, y] of p.water || []) if (!waterAt(X + x, Y + y)) fail(X + x, Y + y, 'перед насосом нет воды');
      if (p.mine) for (let x = X + p.mine[0]; x <= X + p.mine[2]; x++) for (let y = Y + p.mine[1]; y <= Y + p.mine[3]; y++) {
        const o = oreAt(x, y);
        if (o !== bp.resource) fail(x, y, o ? `бур захватит ${ORE_RU[o] || o}` : 'бур не весь на руде');
      }
      if (p.mine) {
        const cx = X + (p.mine[0] + p.mine[2] >> 1), cy = Y + (p.mine[1] + p.mine[3] >> 1), pt = patchAt(cx, cy);
        if (pt && !patchAllowed(pt, s)) fail(cx, cy, `залежь «${pt.name}» отведена другим этапам`);
      }
    }
    if (isDrill) drills++;
    if (mine.length && isDrill && bp.partial) { skipped.add(i); return; }
    if (isDrill) placed++;
    bad.push(...mine);
  });
  // portsFree: the tile ahead of each open end and behind each head free of anything but what one walks
  // over (a belt too blocks it), unless the head is in line after a sender's end (`inLine`: its item)
  const pp = portsOf(shape, bp);
  for (const [kind, ahead] of [['out', 1], ['in', -1]]) for (const [item, p] of Object.entries(pp[kind])) {
    if (kind === 'in' && item === inLine) continue;
    const [dx, dy] = DIRV[p[2]] || [0, 1], x = X + p[0] + dx * ahead, y = Y + p[1] + dy * ahead;
    if (!inBox(x, y) || waterAt(x, y) || others(x, y).length) { bad.push([x, y]); why.add(kind === 'out' ? 'конец ленты упирается' : 'перед головой ленты занято'); }
  }
  if (bp.partial && placed < bp.partial) why.add(`буров встаёт ${placed}, нужно хотя бы ${bp.partial}`);
  const ok = bad.length === 0 && !(bp.partial && placed < bp.partial);
  return { ok, bad, skipped, drills, placed, problems: ok ? [] : [...why], why: [...why] };
}

// ---------------------------------------------------------------- belts between blueprints
// The belt lines of a shape with what they carry: [{head, end, picks, drops}] (an inserter picks up
// on the side it faces and drops on the other; a drill drops in front of its body).
const DIRV = { 0: [0, -1], 4: [1, 0], 8: [0, 1], 12: [-1, 0] };
const shapeLines = new Map();
function linesOf(sh) {
  if (shapeLines.has(sh)) return shapeLines.get(sh);
  const belt = new Map();
  for (const p of sh.parts) if (p.k === 'belt') for (let x = p.x; x < p.x + p.w; x++) for (let y = p.y; y < p.y + p.h; y++) belt.set(x + ',' + y, p);
  const out = [];
  for (const [x, y] of sh.ports.in) {
    const tiles = new Set(); let cx = x, cy = y, b;
    while ((b = belt.get(cx + ',' + cy)) && !tiles.has(cx + ',' + cy)) {
      tiles.add(cx + ',' + cy);
      const [dx, dy] = DIRV[b.d] || [0, 1];
      // a splitter is two tiles wide: on from whichever of them has a belt ahead (turned, its first
      // tile is not the one its output belt leaves)
      if (b.w * b.h > 1) {
        const side = [[cx, cy], [cx + Math.abs(dy), cy + Math.abs(dx)], [cx - Math.abs(dy), cy - Math.abs(dx)]]
          .find(([tx, ty]) => belt.get(tx + ',' + ty) === b && belt.has((tx + dx) + ',' + (ty + dy)));
        if (side) { tiles.add(side[0] + ',' + side[1]); cx = side[0]; cy = side[1]; }
      }
      cx += dx; cy += dy;
    }
    let picks = false, drops = false;
    for (const p of sh.parts) {
      const v = DIRV[p.d] || [0, -1];
      if (p.k === 'ins') {
        if (tiles.has((p.x + v[0]) + ',' + (p.y + v[1]))) picks = true;
        if (tiles.has((p.x - v[0]) + ',' + (p.y - v[1]))) drops = true;
      } else if (p.k === 'edrill' && tiles.has((p.x + 1 + 2 * v[0]) + ',' + (p.y + 1 + 2 * v[1]))) drops = true;
    }
    const end = sh.ports.out.find(([ex, ey]) => tiles.has(ex + ',' + ey));
    out.push({ head: [x, y], end, picks, drops, tiles });
  }
  shapeLines.set(sh, out);
  return out;
}
// The ports of a blueprint's shape by item, as util/blueprint_string.lua gives them: for each item it
// takes, the first head nothing of it puts anything on whose belt an inserter takes from into a building
// using the item; for each item it sends, an item it takes runs on to the end of that belt (a furnace
// block's ore, an assembler's plates), anything else leaves by the end of a belt its buildings put things
// on (the plates of a furnace block, the ore of a drill column). {in: {item: [x, y, d]}, out: {...}}.
const portCache = new Map();
function portsOf(sh, bp) {
  const key = bp.name;
  if (!portCache.has(sh)) portCache.set(sh, new Map());
  const cache = portCache.get(sh);
  if (cache.has(key)) return cache.get(key);
  const lines = linesOf(sh), at = new Map();
  for (const p of sh.parts) if (!p.shared) for (let x = p.x; x < p.x + p.w; x++) for (let y = p.y; y < p.y + p.h; y++) at.set(x + ',' + y, p);
  const uses = (p, item) => p && (p.k === 'asm' ? !!(p.r && D.recipes[p.r] && D.recipes[p.r].ingredients[item]) : p.k === 'furnace' ? /-ore$/.test(item) : p.k === 'lab' || p.k === 'chest');
  const feeds = (l, item) => sh.parts.some(p => {
    if (p.k !== 'ins') return false;
    const v = DIRV[p.d] || [0, -1];
    return l.tiles.has((p.x + v[0]) + ',' + (p.y + v[1])) && uses(at.get((p.x - v[0]) + ',' + (p.y - v[1])), item);
  });
  const portAt = (list, xy) => xy && list.find(p => p[0] === xy[0] && p[1] === xy[1]);
  const r = { in: {}, out: {} }, taken = new Map(), sentFrom = new Set();
  for (const item of bp.takes) {
    const l = lines.find(l => !l.drops && !taken.has(l) && feeds(l, item));
    if (l) { taken.set(l, item); r.in[item] = portAt(sh.ports.in, l.head); }
  }
  for (const item of bp.sends) {
    const own = [...taken].find(([, i]) => i === item);
    const l = own ? own[0] : lines.find(l => l.drops && l.end && !sentFrom.has(l));
    if (l && l.end) { sentFrom.add(l); r.out[item] = l.end; }
  }
  cache.set(key, r);
  return r;
}
// Where slot `s` takes `item` in (its head) and sends it out (an open end), shape-relative [x, y, d].
const portFor = (s, item, kind, sh = shapeOf(s)) => portsOf(sh, bpOf(s))[kind][item] || null;
const abs = (s, p) => [plan.at[s.id].x + p[0], plan.at[s.id].y + p[1]];
const dirOf = p => DIRV[p[2]] || lineV();

// The heads of what stands at stage i that no belt feeds (whether a pair was tried for them or no sender
// was there to try), and the pairs tried with no way (each logs "No way" in the mod).
function unfed(i) {
  const fed = new Set(BELTS.filter(b => standsAt(b, i)).map(b => b.t.id + '|' + b.item)), out = [];
  for (const s of SLOTS) if (plan.at[s.id] && standsAt(s, i)) for (const item of bpOf(s).takes)
    if (portFor(s, item, 'in') && !fed.has(s.id + '|' + item)) out.push(`${s.id} ${s.name} (${item})`);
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
  }
  return n;
}
const drillsOf = o => o.res ? o.res.placed : shapeOf(o).parts.filter(p => p.k === 'edrill').length;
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
    if (/-ore$/.test(item)) {
      f = inflow(o, item, d);
      if (bp.partial && bp.sends.includes(item)) f += RATE.ed * drillsOf(o);
      f = Math.min(f, RATE.belt);
      if (bp.takes.includes(item)) f -= smelt(o, item, d);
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
  for (const s of SLOTS) if (plan.at[s.id] && s.from <= i) { const c = centre(s); n += Math.hypot(c[0] - at[0], c[1] - at[1]); at = c; }
  return n;
}

// ---------------------------------------------------------------- placing as the bot does
let OFFSETS = null;   // a spiral, nearest first
function spiral() {
  if (OFFSETS) return OFFSETS;
  OFFSETS = [];
  for (let dx = -110; dx <= 110; dx++) for (let dy = -110; dy <= 110; dy++) if (dx * dx + dy * dy <= 110 * 110) OFFSETS.push([dx, dy, dx * dx + dy * dy]);
  OFFSETS.sort((a, b) => a[2] - b[2] || a[1] - b[1] || a[0] - b[0]);
  return OFFSETS;
}
function centre(s) { const a = plan.at[s.id], sh = shapeOf(s); return [a.x + sh.w / 2, a.y + sh.h / 2]; }

// Where the bot would look from: beside our nearest blueprint on the same ore (a power blueprint
// beside any), a taker beside the sender of what it takes, else the base (the landing at first).
function origin(s) {
  const bp = bpOf(s);
  const before = SLOTS.filter(o => o !== s && plan.at[o.id] && o.from <= s.from && standsAt(o, s.from));
  const last = list => list.length ? centre(list[list.length - 1]) : null;
  if (bp.resource && bp.resource !== 'water') return last(before.filter(o => bpOf(o).resource === bp.resource)) || [0, 0];
  if (bp.takes.length) {
    const senders = before.filter(o => bpOf(o).sends.some(i => bp.takes.includes(i)));
    if (senders.length) { const o = senders[senders.length - 1], e = bpOf(o).sends.map(i => portFor(o, i, 'out')).find(Boolean); return e ? abs(o, e) : centre(o); }
  }
  const power = before.filter(o => bpOf(o).resource === 'water');
  return last(power) || last(before) || [0, 0];
}

function autoplace(s) {
  const bp = bpOf(s), nv = bp.variants.length;
  const [ox, oy] = origin(s).map(Math.round);
  const by = (list, anchor) => list.map(([x, y]) => [x - anchor[0], y - anchor[1], (x - ox) ** 2 + (y - oy) ** 2]).sort((a, b) => a[2] - b[2]);
  const at = (x, y, v) => { plan.at[s.id] = { x, y, v }; };
  for (let v = 0; v < nv; v++) {
    const sh = oriented(bp, v);
    let cands;
    if (bp.shared) {
      // the shared buildings on those of a column standing
      const sp = sh.parts.find(p => p.shared);
      cands = [];
      for (const o of SLOTS) if (o !== s && plan.at[o.id] && overlaps(o, s) && o.from <= s.from)
        for (const p of shapeOf(o).parts) if (p.n === sp.n && !p.shared) {
          const a = plan.at[o.id];
          cands.push([a.x + p.x - sp.x, a.y + p.y - sp.y, (a.x + p.x - ox) ** 2 + (a.y + p.y - oy) ** 2]);
        }
      cands.sort((a, b) => a[2] - b[2]);
    } else if (bp.resource === 'water') {
      const pump = sh.parts.find(p => p.water);
      cands = by(tilesOf(MAP.water), pump.water[pump.water.length - 1]).slice(0, 20000);
    } else if (bp.resource) {
      // the anchor: the top left tile any drill mines (the bot's anchor is the first one)
      const anchors = sh.parts.filter(p => p.mine).map(p => [p.mine[0], p.mine[1]]);
      anchors.sort((a, b) => a[1] - b[1] || a[0] - b[0]);
      const list = bp.partial ? anchors : anchors.slice(0, 1);
      cands = [];
      const tiles = (ORE_TILES[bp.resource] || []).filter(([x, y]) => { const pt = patchAt(x, y); return !pt || patchAllowed(pt, s); });
      for (const an of list) cands.push(...by(tiles, an));
      cands.sort((a, b) => a[2] - b[2]);
    } else {
      cands = spiral().map(([dx, dy, d]) => [ox + dx - Math.floor(sh.w / 2), oy + dy - Math.floor(sh.h / 2), d]);
    }
    if (bp.partial) {
      // the spot taking most drills among the nearest that take any (findPartialLocation)
      let best = null, tried = 0;
      const seen = new Set();
      for (const [x, y] of cands) {
        const k = x + ',' + y; if (seen.has(k)) continue; seen.add(k);
        const r = check(s, x, y, sh);
        if (r.ok && (!best || r.placed > best.placed)) best = { x, y, placed: r.placed };
        if (r.ok && ++tried > 400) break;
        if (seen.size > 6000) break;
      }
      if (best) { at(best.x, best.y, v); return true; }
    } else {
      for (const [x, y] of cands) if (check(s, x, y, sh, true).ok) { at(x, y, v); return true; }
    }
  }
  return false;
}

// Burner buildings on ore (util/floorplan.lua, place_burner): on the patch the bot would pick, as near
// the landing as fits, next to the others of their ore.
function placeBurner(s) {
  const bp = bpOf(s), sh = shapeOf(s);
  const [ox, oy] = origin(s);
  const mates = SLOTS.filter(o => o !== s && plan.at[o.id] && bpOf(o).resource === bp.resource && !bpOf(o).partial && overlaps(o, s)).map(centre);
  const patches = PATCHES.filter(p => p.ore === bp.resource && patchAllowed(p, s))
    .sort((p, q) => Math.hypot(p.cx - ox, p.cy - oy) - Math.hypot(q.cx - ox, q.cy - oy));
  for (const p of patches) {
    const [x0, y0, x1, y1] = p.box;
    let best = null;
    for (let X = x0 - sh.w; X <= x1; X++) for (let Y = y0 - sh.h; Y <= y1; Y++) {
      const cx = X + sh.w / 2, cy = Y + sh.h / 2;
      const near = mates.length ? Math.min(...mates.map(([mx, my]) => Math.hypot(cx - mx, cy - my))) : Math.abs(across(cx, cy) - across(p.cx, p.cy));
      const score = Math.hypot(cx, cy) + 0.5 * near;
      if (best && score >= best.score) continue;
      if (check(s, X, Y, sh, true).ok) best = { X, Y, score };
    }
    if (best) { plan.at[s.id] = { x: best.X, y: best.Y, v: vOf(s) }; return true; }
  }
  return false;
}

// ---------------------------------------------------------------- drawing
const cv = $('map'), ctx = cv.getContext('2d');
let view = { s: 4, x: 0, y: 0 };   // px per tile, the tile at the canvas centre
let cur = Math.min(Number(plan.cur) || 0, STAGES.length - 1);
let sel = null;                     // selected slot id
let hover = null;                   // tile under the mouse
const KIND = {
  bdrill: ['#6d4c2f', 'D'], edrill: ['#2f5f8f', 'E'], furnace: ['#8a7f73', 'F'], asm: ['#4f86a8', 'A'], lab: ['#3a9a8f', 'L'],
  boiler: ['#d2691e', 'B'], engine: ['#b8860b', 'S'], pump: ['#1f7fbf', 'W'], belt: ['#e2b100', ''], ubelt: ['#c99a00', 'u'],
  ins: ['#7a8b3a', ''], pole: ['#7a5230', ''], chest: ['#a8742f', ''], pipe: ['#8f9aa3', ''], other: ['#999', '?'],
};
const KIND_RU = { bdrill: 'бур на топливе', edrill: 'электробур', furnace: 'печь', asm: 'сборщик', lab: 'лаборатория', boiler: 'бойлер', engine: 'паровая машина', pump: 'насос', belt: 'лента', ins: 'манипулятор', pole: 'столб', chest: 'сундук' };

let terrain = null;
function paintTerrain() {
  terrain = document.createElement('canvas'); terrain.width = GW; terrain.height = GH;
  const g = terrain.getContext('2d'), img = g.createImageData(GW, GH);
  const rgb = h => [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16));
  const land = rgb('#fbfbf2'), sea = rgb('#bfe3ee'), oc = ORES.map(n => rgb(ORE_COLOR[n] || '#999999'));
  for (let i = 0; i < GW * GH; i++) {
    const c = water[i] ? sea : ore[i] ? oc[ore[i] - 1] : land;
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
        c.dataset.slot = s.id; c.title = `${s.id} ${bpOf(s).variants[0].label}`;
        c.innerHTML = `<i></i>${s.name}${res && bpOf(s).partial ? ` <span class="tm">${res.placed}/${res.drills}</span>` : ''}`;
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
    `<span class="m" title="буров по сетке колонн / из них целиком на руде (как строит бот)">${p.fit}/${p.strict}</span>` +
    `<span class="m">${p.dist} кл.</span><span title="наших буров на ней после этапа">${t.perPatch[p.key] || 0}</span>` +
    `<input type="text" value="${patchStages(p).join(' ')}" placeholder="все этапы" aria-label="Этапы для залежи ${p.name}"></div>`).join('');
}
function renderInfo() {
  const lines = [];
  const s = ghost ? ghost.s : sel && SLOT[sel];
  if (s) {
    const bp = bpOf(s), sh = shapeOf(s), a = ghost || plan.at[s.id], res = ghost ? ghost.res : s.res;
    lines.push(`<b>${s.name}</b> <span class="m">${s.id} · ${sh.w}×${sh.h}${bp.variants.length > 1 ? ` · вариант ${vOf(s) + 1}/${bp.variants.length} (V)` : ''}</span>`);
    lines.push(`<div class="m">${sh.label}</div>`);
    const facts = [];
    if (bp.resource) facts.push(bp.resource === 'water' ? 'у воды' : 'добывает ' + (ORE_RU[bp.resource] || bp.resource));
    if (bp.takes.length) facts.push('берёт ' + bp.takes.join(', '));
    if (bp.sends.length) facts.push('отдаёт ' + bp.sends.join(', '));
    if (bp.partial) facts.push(`частичный, от ${bp.partial} буров`);
    if (s.until !== Infinity) facts.push('снимается в ' + STAGES[s.until].id);
    if (facts.length) lines.push(`<div>${facts.join(' · ')}</div>`);
    if (a && res) {
      lines.push(`<div>x ${a.x}, y ${a.y}${res.drills ? ` · буров на руде ${res.placed} из ${res.drills}` : ''}</div>`);
      lines.push(res.ok ? '<div class="g">Бот здесь построит</div>' : `<div class="p">${res.problems.join('; ')}</div>`);
    } else lines.push('<div class="m">Не поставлен: щёлкните по карте или нажмите A — ближайшее место, как ищет бот.</div>');
  } else {
    lines.push('<b>Расстановка</b><div class="help">Выберите чертёж этапа слева и щёлкните по карте. Поставленный — тащите мышью. ' +
      'Колесо — масштаб, перетаскивание пустого места — сдвиг. A — поставить выбранный, как бот; Del — снять; V — вариант; Esc — отмена; ←/→ — этап.</div>');
  }
  if (hover) {
    const o = oreAt(hover[0], hover[1]);
    const here = (occ.get(hover[0] + ',' + hover[1]) || []).filter(x => standsAt(x.s, cur)).map(x => `${x.s.name} (${x.s.id})`);
    lines.push(`<div class="m" style="margin-top:6px">клетка ${hover[0]}, ${hover[1]} · ${waterAt(hover[0], hover[1]) ? 'вода' : o ? ORE_RU[o] || o : 'земля'}${here.length ? ' · ' + here.join(', ') : ''}</div>`);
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
  plan = { fills: {}, at: {}, patches: plan.patches, orient: o, orientAuto: plan.orientAuto, mirror: m, mirrorAuto: plan.mirrorAuto, cur };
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
if (plan.orientAuto === undefined) plan.orientAuto = !plan.orient;   // (a plan saved before: its own)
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
$('clearAll').onclick = () => { if (confirm('Снять все чертежи со всех этапов?')) { plan = { fills: {}, at: {}, patches: plan.patches, orient: plan.orient, orientAuto: plan.orientAuto, mirror: plan.mirror, mirrorAuto: plan.mirrorAuto, cur }; rebuildSlots(); changed(); } };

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
      plan.at[ghost.s.id] = { x: ghost.x, y: ghost.y, v: ghost.v || 0 };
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
    ghost = { s: drag.slot, x: a.x, y: a.y, v: a.v || 0, dx: drag.dx, dy: drag.dy };
    drag.old = { x: a.x, y: a.y };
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
      plan.at[ghost.s.id] = { x: at.x, y: at.y, v: ghost.v || 0 };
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
  else if ((e.key === 'a' || e.key === 'ф') && s) { ghost = null; delete plan.at[s.id]; rebuildOcc(); if (!autoplace(s)) alert(`${s.name}: места нет`); select(s.id, false); changed(); }
  else if ((e.key === 'v' || e.key === 'м') && s && bpOf(s).variants.length > 1) {
    const v = (vOf(s) + 1) % bpOf(s).variants.length;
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
