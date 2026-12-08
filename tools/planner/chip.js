/*
  Placing and routing as chips are laid out (the only way of placing here); the mod does
  the same in util/floorplan.lua and util/router.lua: keep the three in step.

  A blueprint is a cell, a belt between two of them a net weighted by its flow (items a second). The whole
  plan is placed at once, stage by stage:
  - nets: a taker's head is fed by the standing sender of its item with most flow left (an ore end with
    under CHAIN_MIN left is spent), each open end feeds one head (connect_belts lays one line an end);
  - a cell with nets goes where the sum of flow x estimated belt length to the cells standing is least
    (its head about its sender's end, ten tiles off a drill column); of the best TOP spots the one whose
    belts the router really lays shortest; a drill column looks ahead to the taker after it; cells with no
    belt go apart: burners by the landing, power on the shore, the red science beside its column, labs
    where the bot would put them;
  - routing: A* over (tile, direction) with a turn cost, ore tiles dearer, underground pairs (up to 4
    tiles under anything) once logistics is researched (stages from the one waiting for R22), then
    negotiated congestion (PathFinder): nets sharing a tile are torn up and laid again, the tile dearer
    each round, until no tile carries two;
  - improvement: the cells whose belts run furthest over their estimate are moved to their best spots in
    turn (simulated annealing with a fixed seed, so a map always gives the same plan).
  Differs from the mod in two things: labs (no belt, no ore or water) are placed here after everything
  else, the mod leaves them to the bot's search; a pump's spot is
  looked for over all water here, over the water within two tiles of land in the mod.
  Uses planner.js's ground, slots, shapes, ports and check(); loaded before it.
*/
// ore a second left on a line for another block; belt tiles at least between a drill column's end and its
// furnaces (Floorplan.C.CHAIN_MIN, ORE_GAP)
const CHAIN_MIN = 1.0, ORE_GAP = 10;

const CHIP = {
  TURN: 1.5,        // a turn costs as many tiles
  ORE: 3,           // a belt tile on ore: drills want it later (1.25 left R44 no room on seed 4)
  UG_PEN: 4,        // an underground pair costs its tiles and this much more
  UG_MAX: 5,        // the exit at most 5 tiles on (4 under): the yellow underground's reach
  MARGIN: 40,       // how far beyond its two ends a belt may go
  ITERS: 8,         // rounds of negotiation
  TOP: 4,           // spots routed before one is taken
  LOOK: 6,          // spots of a drill column tried with its taker
  CANDS: 60,        // legal spots gathered for a cell
  ROUNDS: 3, WORST: 5, T0: 20,   // improvement: rounds, cells moved a round, starting temperature
  PULL: 0.05,       // a cell's pull to the landing per tile (the bot walks there and back)
  GAP_FAULT: 1000,  // an ore belt shorter than ORE_GAP
  FAIL: 150,        // a net with no way costs as many tiles
  // an electric drill column with fewer than TIGHT of its drills on free ground may have the burner drills of
  // its ore taken down (with what stands against them), for GAIN_MIN drills more and more ore than they dug
  TIGHT: 2 / 3, GAIN_MIN: 3,
};
const electricOf = s => shapeOf(s).parts.filter(p => p.k === 'edrill').length;
const burnersOf = s => shapeOf(s).parts.filter(p => p.k === 'bdrill').length;
const tight = (electric, free) => electric > 0 && free < Math.ceil(CHIP.TIGHT * electric);
const worth = (placed, free, burners) => placed - free >= CHIP.GAIN_MIN && (placed - free) * 2 > burners;
// The slots drill column s may have taken down: the burner buildings of its ore built before it, and what
// stands against them (Plan:replaceable).
const replaceable = s => SLOTS.filter(o => plan.at[o.id] && o.from < s.from && overlaps(o, s)
  && (bpOf(o).shared === bpOf(s).resource || (bpOf(o).resource === bpOf(s).resource && burnersOf(o) > 0 && !bpOf(o).partial)));
const cut = (slots, from) => slots.map(o => { const was = o.until; o.until = Math.min(o.until, from); return was; });
const restore = (slots, was) => slots.forEach((o, i) => { o.until = was[i]; });
function replace(s, slots) { s.over = slots; s.overWas = cut(slots, s.from); for (const o of slots) plan.replaced[o.id] = o.until; }
function unreplace(s) {
  if (!s.over) return;
  restore(s.over, s.overWas);
  for (const o of s.over) delete plan.replaced[o.id];
  s.over = s.overWas = null;
}
// Of the slots of `set` those under column s at X, Y or beside its end. A burner column and what stands
// against it go together: the latter never alone.
function under(s, X, Y, sh, skipped, set) {
  const hit = new Set();
  const at = (x, y) => { for (const e of occ.get(x + ',' + y) || []) if (set.has(e.s)) hit.add(e.s); };
  sh.parts.forEach((p, i) => { if (!skipped.has(i)) for (let x = p.x; x < p.x + p.w; x++) for (let y = p.y; y < p.y + p.h; y++) at(X + x, Y + y); });
  const pp = portsOf(sh, bpOf(s));
  for (const [kind, ahead] of [['out', 1], ['in', -1]]) for (const p of Object.values(pp[kind])) {
    const [dx, dy] = DIRV[p[2]] || [0, 1]; at(X + p[0] + dx * ahead, Y + p[1] + dy * ahead);
  }
  for (const o of [...hit]) if (o.host && set.has(o.host)) hit.add(o.host);
  for (const o of set) if (o.host && hit.has(o.host)) hit.add(o);
  return [...hit];
}
let NETS = [], BLD = null, PRT = null, USE = null, HIST = null, CHIPSTAT = null;
const DXY = [[0, -1], [1, 0], [0, 1], [-1, 0]];             // north, east, south, west
const dIndex = v => v[1] < 0 ? 0 : v[0] > 0 ? 1 : v[1] > 0 ? 2 : 3;

// ---------------------------------------------------------------- the grid: buildings, ports, belts
function chipReset() {
  occ = new Map(); PORT_AT = new Map(); BELTS = []; NOWAY = []; NETS = [];
  BLD = new Array(GW * GH).fill(null); PRT = new Array(GW * GH).fill(null);
  USE = new Array(GW * GH).fill(null); HIST = new Float32Array(GW * GH);
}
const push = (arr, i, e) => { (arr[i] || (arr[i] = [])).push(e); };
const pull = (arr, i, f) => { if (arr[i]) { arr[i] = arr[i].filter(e => !f(e)); if (!arr[i].length) arr[i] = null; } };
// Slot s at plan.at into occ, PORT_AT (as rebuildOcc does) and the router's grid.
function occPut(s) {
  const a = plan.at[s.id], sh = shapeOf(s);
  s.res = check(s, a.x, a.y, sh, false, a.after && a.after.item);
  s.own = [];
  sh.parts.forEach((p, i) => {
    if (p.shared || s.res.skipped.has(i)) return;
    for (let x = p.x; x < p.x + p.w; x++) for (let y = p.y; y < p.y + p.h; y++) {
      occAdd(a.x + x, a.y + y, { s, p });
      s.own.push([a.x + x, a.y + y]);
      if (inBox(a.x + x, a.y + y)) push(BLD, idx(a.x + x, a.y + y), s);
    }
  });
  const pp = portsOf(sh, bpOf(s));
  for (const [kind, ahead] of [['out', 1], ['in', -1]]) for (const [item, p] of Object.entries(pp[kind])) {
    const [dx, dy] = DIRV[p[2]] || [0, 1], x = a.x + p[0] + dx * ahead, y = a.y + p[1] + dy * ahead, k = x + ',' + y;
    if (!PORT_AT.has(k)) PORT_AT.set(k, []);
    PORT_AT.get(k).push({ s, item, out: kind === 'out' });
    s.own.push([x, y]);
    if (inBox(x, y)) push(PRT, idx(x, y), s);
  }
}
function occTake(s) {
  for (const [x, y] of s.own || []) {
    const k = x + ',' + y;
    for (const m of [occ, PORT_AT]) if (m.has(k)) { const l = m.get(k).filter(e => e.s !== s); if (l.length) m.set(k, l); else m.delete(k); }
    if (inBox(x, y)) { pull(BLD, idx(x, y), e => e === s); pull(PRT, idx(x, y), e => e === s); }
  }
  s.own = [];
}
// A net's belt on its tiles: in occ (no building goes there) and in USE (the router's congestion).
function netPut(n) {
  if (!n.path) return;
  for (const [x, y] of n.path.tiles) { occAdd(x, y, { s: n, p: { k: 'belt', laid: true } }); push(USE, idx(x, y), n); }
}
function netTake(n) {
  if (!n.path) return;
  for (const [x, y] of n.path.tiles) {
    const k = x + ',' + y, l = (occ.get(k) || []).filter(e => e.s !== n);
    if (l.length) occ.set(k, l); else occ.delete(k);
    pull(USE, idx(x, y), e => e === n);
  }
}

// ---------------------------------------------------------------- nets
function newNet(o, t, item, w) {
  const n = { id: `${o.id}>${t.id}|${item}`, o, t, item, w, path: null, gap: /-ore$/.test(item) && !!bpOf(o).partial };
  n.from = Math.max(o.from, t.from); n.until = Math.min(o.until, t.until);
  n.ug = n.from >= UG_FROM();
  return n;
}
let ugFrom = null;
function UG_FROM() {
  if (ugFrom === null) { const st = STAGES.find(s => s.needs && s.needs.stages && s.needs.stages.includes('R22')); ugFrom = st ? st.index : Infinity; }
  return ugFrom;
}
// The ends of net n with its cells where plan.at has them: start (the tile ahead of the end), its
// direction, goal (the tile behind the head), the head's direction; `direct` when the end runs into the head.
function ends(n, at = plan.at) {
  const e = portFor(n.o, n.item, 'out'), hd = portFor(n.t, n.item, 'in');
  if (!e || !hd || !at[n.o.id] || !at[n.t.id]) return null;
  const sv = dirOf(e), gv = dirOf(hd), ao = at[n.o.id], atl = at[n.t.id];
  const start = [ao.x + e[0] + sv[0], ao.y + e[1] + sv[1]], head = [atl.x + hd[0], atl.y + hd[1]];
  return { s: start, sd: dIndex(sv), g: [head[0] - gv[0], head[1] - gv[1]], gd: dIndex(gv), direct: start[0] === head[0] && start[1] === head[1] };
}
function estimate(n) {
  const e = ends(n); if (!e) return 0;
  if (e.direct) return n.gap ? n.w * CHIP.GAP_FAULT : 0;
  const len = Math.abs(e.g[0] - e.s[0]) + Math.abs(e.g[1] - e.s[1]) + 1 + (e.sd !== e.gd ? CHIP.TURN : 0);
  return n.w * (len + (n.gap && len < ORE_GAP ? CHIP.GAP_FAULT : 0));
}
const routed = n => n.path ? n.w * (n.path.tiles.length + CHIP.UG_PEN * n.path.ug) : n.w * CHIP.FAIL;
// The flows along the nets so far (flowModel along them): what slot o sends of item at stage i.
const sends = (o, item, i) => flowModel(i, NETS).out(o, item);
// The sender for slot s's head of item: a placed slot standing with s (one built by s's stage first, else
// one built after it: the belt is laid once both stand) with an open end of it no net takes yet, one that passes the item on only
// once its own head is fed; the most flow left, ore at least CHAIN_MIN. Plates go on along a chain
// whatever the flow model leaves (it counts assemblers at full work; in the game one with its output full
// stops taking and the plates run on).
function pickSender(s, item) {
  let best = null;
  for (const o of SLOTS) {
    if (o === s || !plan.at[o.id] || !overlaps(o, s) || !portFor(o, item, 'out')) continue;
    if (bpOf(s).fed_by && o.name !== bpOf(s).fed_by) continue;   // (fed by a blueprint of its own only)
    if (NETS.some(n => n.o === o && n.item === item)) continue;
    if (bpOf(o).takes.includes(item) && !NETS.some(n => n.t === o && n.item === item)) continue;
    const f = sends(o, item, Math.max(o.from, s.from));
    if (/-ore$/.test(item) && f < CHAIN_MIN) continue;
    const late = o.from > s.from ? 1 : 0;
    if (!best || late < best.late || (late === best.late && (f > best.f || (f === best.f && o.from < best.o.from)))) best = { o, f, late };
  }
  return best;
}

// ---------------------------------------------------------------- the router
// Whether tile (x, y) is closed to net n: off the map, water, a building of another slot standing with it,
// the tile ahead of another slot's end or behind its head.
function closed(n, x, y) {
  if (!inBox(x, y)) return true;
  const i = idx(x, y);
  if (water[i]) return true;
  if (BLD[i] && BLD[i].some(o => overlaps(o, n))) return true;
  if (PRT[i] && PRT[i].some(o => o !== n.o && o !== n.t && overlaps(o, n))) return true;
  return false;
}
// Other nets on tile i standing with n.
const others = (n, i) => { let c = 0; if (USE[i]) for (const m of USE[i]) if (m !== n && overlaps(m, n)) c++; return c; };
const ugEnd = (n, i) => USE[i] && USE[i].some(m => m !== n && overlaps(m, n) && m.path.ugAt && m.path.ugAt.has(i));
// A* from n's start to its goal: {tiles: [[x, y, dir, kind]], ug} (kind 'b' belt, 'i'/'o' the entrance
// and exit of an underground pair; dir 0..3 north, east, south, west) or null. `pres`: the cost of a tile
// another net takes (Infinity: closed).
function route(n, pres) {
  const e = ends(n); if (!e) return null;
  if (e.direct) return { tiles: [], ug: 0 };
  if (closed(n, e.s[0], e.s[1]) || closed(n, e.g[0], e.g[1])) return null;
  const x0 = Math.max(BX0, Math.min(e.s[0], e.g[0]) - CHIP.MARGIN), x1 = Math.min(BX1, Math.max(e.s[0], e.g[0]) + CHIP.MARGIN);
  const y0 = Math.max(BY0, Math.min(e.s[1], e.g[1]) - CHIP.MARGIN), y1 = Math.min(BY1, Math.max(e.s[1], e.g[1]) + CHIP.MARGIN);
  const W2 = x1 - x0 + 1, N = W2 * (y1 - y0 + 1) * 4;
  const g = new Float64Array(N).fill(Infinity), came = new Int32Array(N).fill(-1), jump = new Uint8Array(N), done = new Uint8Array(N);
  const sid = (x, y, d) => ((y - y0) * W2 + (x - x0)) * 4 + d;
  const cost = (x, y) => {
    const i = idx(x, y), c = others(n, i);
    if (c && pres === Infinity) return Infinity;
    return ((oreAt(x, y) ? CHIP.ORE : 1) + HIST[i]) * (c ? 1 + pres * c : 1);   // (Infinity x 0 is no number)
  };
  const h = (x, y) => Math.abs(x - e.g[0]) + Math.abs(y - e.g[1]);
  const heap = [], f = [];
  const pushH = (k, v) => { heap.push(k); f.push(v); let j = heap.length - 1; while (j > 0) { const p = (j - 1) >> 1; if (f[p] <= f[j]) break; [heap[p], heap[j]] = [heap[j], heap[p]]; [f[p], f[j]] = [f[j], f[p]]; j = p; } };
  const popH = () => {
    const k = heap[0], last = heap.pop(), lf = f.pop();
    if (heap.length) { heap[0] = last; f[0] = lf; let j = 0; for (;;) { const l = 2 * j + 1, r = l + 1; let m = j; if (l < heap.length && f[l] < f[m]) m = l; if (r < heap.length && f[r] < f[m]) m = r; if (m === j) break; [heap[m], heap[j]] = [heap[j], heap[m]]; [f[m], f[j]] = [f[j], f[m]]; j = m; } }
    return k;
  };
  const relax = (k, x, y, nd, c, jumped, from) => {
    const ns = sid(x, y, nd), ng = g[from] + c + (x === e.g[0] && y === e.g[1] && nd !== e.gd ? CHIP.TURN : 0);
    if (ng < g[ns]) { g[ns] = ng; came[ns] = from; jump[ns] = jumped; pushH(ns, ng + h(x, y)); }
  };
  const s0 = sid(e.s[0], e.s[1], e.sd);
  g[s0] = cost(e.s[0], e.s[1]); if (g[s0] === Infinity) return null;
  pushH(s0, g[s0] + h(e.s[0], e.s[1]));
  let goal = -1, visits = 0;
  while (heap.length && visits < 200000) {
    const k = popH(); if (done[k]) continue; done[k] = 1; visits++;
    const d = k & 3, t = k >> 2, x = t % W2 + x0, y = ((t / W2) | 0) + y0;
    if (x === e.g[0] && y === e.g[1]) { goal = k; break; }
    for (let nd = 0; nd < 4; nd++) {
      if (nd === (d + 2) % 4 || (jump[k] && nd !== d)) continue;   // (an exit sends straight on)
      const nx = x + DXY[nd][0], ny = y + DXY[nd][1];
      if (nx < x0 || nx > x1 || ny < y0 || ny > y1 || closed(n, nx, ny)) continue;
      const c = cost(nx, ny); if (c === Infinity) continue;
      relax(k, nx, ny, nd, c + (nd !== d ? CHIP.TURN : 0), 0, k);
    }
    if (n.ug && !jump[k]) {
      for (let j = 2; j <= CHIP.UG_MAX; j++) {
        const bx = x + DXY[d][0] * j, by = y + DXY[d][1] * j;
        if (bx < x0 || bx > x1 || by < y0 || by > y1) break;
        if (ugEnd(n, idx(x + DXY[d][0] * (j - 1), y + DXY[d][1] * (j - 1)))) break;   // (another pair's end between)
        if (closed(n, bx, by) || (bx === e.g[0] && by === e.g[1] && d !== e.gd)) continue;
        const c = cost(bx, by); if (c === Infinity) continue;
        relax(k, bx, by, d, c + j - 1 + CHIP.UG_PEN, 1, k);
      }
    }
  }
  if (goal < 0) return null;
  const states = [];
  for (let k = goal; k >= 0; k = came[k]) states.push(k);
  states.reverse();
  const tiles = [], ugAt = new Set();
  let ug = 0;
  states.forEach((k, j) => {
    const t = k >> 2, x = t % W2 + x0, y = ((t / W2) | 0) + y0, next = states[j + 1];
    const dir = next !== undefined ? next & 3 : e.gd;
    const kind = next !== undefined && jump[next] ? 'i' : jump[k] ? 'o' : 'b';
    if (kind === 'i') { ug++; ugAt.add(idx(x, y)); }
    if (kind === 'o') ugAt.add(idx(x, y));
    tiles.push([x, y, kind === 'o' ? k & 3 : dir, kind]);
  });
  return { tiles, ug, ugAt };
}
// Every net laid, negotiating the tiles they share (PathFinder): heaviest first, then each round the nets
// on a tile two take are torn up and laid again with the tile dearer (its history) and sharing dearer;
// what still shares after ITERS rounds is laid with the others closed, the lighter net first to give way.
function routeAll(nets = NETS) {
  for (const n of nets) netTake(n);
  HIST.fill(0);
  const order = [...nets].sort((a, b) => b.w - a.w || (a.id < b.id ? -1 : 1));
  let pres = 0.5, rounds = 0;
  for (const n of order) { n.path = route(n, pres); netPut(n); }
  const shared = () => {
    const over = new Set();
    for (const n of order) if (n.path) for (const [x, y] of n.path.tiles) { const i = idx(x, y); if (others(n, i)) over.add(i); }
    return over;
  };
  for (; rounds < CHIP.ITERS; rounds++) {
    const over = shared(); if (!over.size) break;
    for (const i of over) HIST[i] += 1;
    pres *= 2;
    const torn = order.filter(n => n.path && n.path.tiles.some(([x, y]) => over.has(idx(x, y))));
    for (const n of torn) netTake(n);
    for (const n of torn) { n.path = route(n, pres); netPut(n); }
  }
  const over = shared();
  if (over.size) {
    const torn = order.filter(n => n.path && n.path.tiles.some(([x, y]) => over.has(idx(x, y)))).reverse();
    for (const n of torn) netTake(n);
    for (const n of torn.reverse()) { n.path = route(n, Infinity); netPut(n); }
  }
  return rounds;
}

// ---------------------------------------------------------------- placing
// Legal spots for slot s ({x, y, v, score}), best first: a drill column on its ore (most drills, near the
// landing), anything else about where its in-nets want its head. With `mayReplace` a column short of room
// gets the spots where taking burners down is worth it, if any (`over`).
function candidates(s, ins, mayReplace = false, replacing = null) {
  const bp = bpOf(s), out = [], seen = new Set();
  const take = (x, y, v, sh, inLine) => {
    const k = x + ',' + y + ',' + v; if (seen.has(k)) return null; seen.add(k);
    plan.at[s.id] = { x, y, v };
    const r = check(s, x, y, sh, !bp.partial, inLine);
    if (!r.ok) return null;
    // (a drill column: none of its drills left out for something standing there. The plan is not placed in
    // the order of building, and a drill left out by an earlier column would stand once that one is built first)
    if (bp.partial && r.why.some(w => /^занято|^здесь пойдёт/.test(w))) return null;
    let over = null, burners = 0;
    if (replacing) {
      over = under(s, x, y, sh, r.skipped, replacing.set);
      burners = over.reduce((a, o) => a + burnersOf(o), 0);
      if (!worth(r.placed, replacing.free, burners)) return null;
    }
    const c = centre(s);
    let est = 0;
    for (const n of ins) est += estimate(n);
    const at = { x, y, v, est, score: est + CHIP.PULL * Math.hypot(c[0], c[1]) + (bp.partial ? -3 * r.placed : 0) + 1.5 * burners, placed: r.placed, over };
    if (inLine) at.after = { item: inLine };
    out.push(at);
    return at;
  };
  const was = plan.at[s.id];
  for (let v = 0; v < bp.variants.length && out.length < CHIP.CANDS; v++) {
    const sh = oriented(bp, v);
    if (bp.resource && bp.resource !== 'water') {
      const anchors = sh.parts.filter(p => p.mine).map(p => [p.mine[0], p.mine[1]]).sort((a, b) => a[1] - b[1] || a[0] - b[0]);
      const [ox, oy] = origin(s).map(Math.round);
      const tiles = (ORE_TILES[bp.resource] || []).filter(([x, y]) => { const pt = patchAt(x, y); return !pt || patchAllowed(pt, s); })
        .map(([x, y]) => [x, y, (x - ox) ** 2 + (y - oy) ** 2]).sort((a, b) => a[2] - b[2]);
      // (every ore tile as the first drill's, then as the others', nearest first, to 20000 spots)
      let tried = 0;
      for (const an of (bp.partial ? anchors : anchors.slice(0, 1))) {
        for (const [x, y] of tiles) {
          take(x - an[0], y - an[1], v, sh, null);
          if (out.length >= CHIP.CANDS * 3 || ++tried > 20000) break;
        }
        if (out.length >= CHIP.CANDS * 3 || tried > 20000) break;
      }
    } else {
      // the head's goal tile about the ideal point: each in-net's start (ten tiles on after a drill column)
      let wx = 0, wy = 0, ws = 0;
      plan.at[s.id] = { x: 0, y: 0, v };
      for (const n of ins) {
        const e = ends(n); if (!e) continue;
        const gap = n.gap ? ORE_GAP : 1;
        wx += n.w * (e.s[0] + DXY[e.sd][0] * gap); wy += n.w * (e.s[1] + DXY[e.sd][1] * gap); ws += n.w;
      }
      const hd = ins.length ? portFor(s, ins[0].item, 'in', sh) : null;
      const [hx, hy] = hd ? [hd[0] - dirOf(hd)[0], hd[1] - dirOf(hd)[1]] : [Math.floor(sh.w / 2), Math.floor(sh.h / 2)];
      const [cx, cy] = ws ? [Math.round(wx / ws), Math.round(wy / ws)] : origin(s).map(Math.round);
      let tried = 0;
      for (const [dx, dy] of spiral()) {
        const X = cx + dx - hx, Y = cy + dy - hy;
        let inLine = null, early = false;
        plan.at[s.id] = { x: X, y: Y, v };
        for (const n of ins) { const e = ends(n); if (e && e.direct) { inLine = n.item; early = early || n.o.from > s.from; } }
        // (no head right at the end of a sender built after it: that end would have no room then)
        if (!early) take(X, Y, v, sh, inLine);
        if (out.length >= CHIP.CANDS || ++tried > 8000) break;
      }
    }
  }
  if (was) plan.at[s.id] = was; else delete plan.at[s.id];
  out.sort((a, b) => a.score - b.score);
  if (mayReplace && bp.partial) {
    const free = out.reduce((a, c) => Math.max(a, c.placed), 0);
    const old = tight(electricOf(s), free) ? replaceable(s) : [];
    if (old.length) {
      const till = cut(old, s.from);   // (as if they were gone)
      const over = candidates(s, ins, false, { set: new Set(old), free });
      restore(old, till);
      if (over.length) return over;
    }
  }
  return out;
}
// The routed cost of slot s's nets with s at spot c (others closed to them), s left out again.
function tryAt(s, c, nets) {
  plan.at[s.id] = { x: c.x, y: c.y, v: c.v, ...(c.after ? { after: c.after } : {}) };
  if (c.over) replace(s, c.over);
  occPut(s);
  let sum = 0;
  for (const n of nets) { n.path = route(n, Infinity); netPut(n); sum += routed(n); }
  for (const n of nets) { netTake(n); n.path = null; }
  occTake(s);
  if (c.over) unreplace(s);
  delete plan.at[s.id];
  return sum;
}
function settle(s, c, nets) {
  plan.at[s.id] = { x: c.x, y: c.y, v: c.v, ...(c.after ? { after: c.after } : {}) };
  if (c.over) replace(s, c.over);
  occPut(s);
  for (const n of nets) { n.path = route(n, Infinity); netPut(n); }
}
// The next slot of s's stage, not placed, taking what s sends.
const nextTaker = s => SLOTS.find(t => t.stage === s.stage && !plan.at[t.id] && SLOTS.indexOf(t) > SLOTS.indexOf(s) && bpOf(t).takes.some(i => bpOf(s).sends.includes(i)));
function chipPlace(s) {
  const bp = bpOf(s);
  if (!(bp.takes.length || bp.sends.length) || bp.shared || bp.resource === 'water') {
    // burner buildings near the landing, next to the others of their ore (Plan:place_burner)
    const burner = bp.resource && shapeOf(s).parts.some(p => p.k === 'bdrill');
    if (!((burner && placeBurner(s)) || autoplace(s))) return false;
    occPut(s); return true;
  }
  const ins = [];
  for (const item of bp.takes) {
    const p = pickSender(s, item);
    if (p) ins.push(newNet(p.o, s, item, Math.max(0.5, Math.min(RATE.belt, p.f))));
  }
  if (bp.fed_by && !ins.length) return false;   // (no use without the one that feeds it)
  let cands = candidates(s, ins, true);
  if (!cands.length) {
    // nowhere about its senders: where the bot would put it, its nets kept
    if (!autoplace(s)) return false;
    const a = plan.at[s.id]; delete plan.at[s.id];
    cands = [{ x: a.x, y: a.y, v: a.v || 0, score: 0 }];
  }
  let top = cands.slice(0, Math.max(CHIP.TOP, CHIP.LOOK));
  const t = bp.partial && nextTaker(s);
  if (t) {
    // a drill column with its taker after it: the taker's best spot counts too
    const item = bpOf(t).takes.find(i => bp.sends.includes(i));
    top = top.slice(0, CHIP.LOOK).map(c => {
      plan.at[s.id] = { x: c.x, y: c.y, v: c.v }; if (c.over) replace(s, c.over); occPut(s);
      const n = newNet(s, t, item, Math.min(RATE.belt, RATE.ed * c.placed));
      const tc = candidates(t, [n]);
      occTake(s); if (c.over) unreplace(s); delete plan.at[s.id];
      return { ...c, score: c.score + (tc.length ? tc[0].score : CHIP.FAIL * 10) };
    }).sort((a, b) => a.score - b.score);
  }
  top = top.slice(0, CHIP.TOP);
  let best = top[0];
  if (ins.length && top.length > 1) {
    let bc = Infinity;
    for (const c of top) { const v = tryAt(s, c, ins) + c.score - c.est; if (v < bc) { bc = v; best = c; } }
  }
  settle(s, best, ins);
  NETS.push(...ins);
  return true;
}
// A random number of a fixed seed (the map's), so a map always gives the same plan.
// (Park and Miller's: exact in doubles, so util/floorplan.lua draws the same numbers)
let rngState = 1;
const rng = () => { rngState = rngState * 16807 % 2147483647; return rngState / 2147483647; };
// The cells whose belts run furthest over their estimate are moved to their best spots in turn; a worse
// move is taken with the chance of simulated annealing; the best plan seen is kept.
function improve() {
  const total = () => NETS.reduce((a, n) => a + routed(n), 0);
  let bestCost = total(), bestAt = JSON.stringify(plan.at), moves = 0;
  for (let r = 0; r < CHIP.ROUNDS; r++) {
    const T = CHIP.T0 * (1 - r / CHIP.ROUNDS);
    const cost = new Map();
    for (const n of NETS) {
      const d = routed(n) - estimate(n);
      for (const c of [n.o, n.t]) cost.set(c, (cost.get(c) || 0) + d);
    }
    // (a column that had burners taken down stays: its ground is what they stood on)
    const worst = [...cost].filter(([c, d]) => d > 1 && plan.at[c.id] && !c.over).sort((a, b) => b[1] - a[1]).slice(0, CHIP.WORST).map(([c]) => c);
    for (const s of worst) {
      const mine = NETS.filter(n => n.o === s || n.t === s), now = mine.reduce((a, n) => a + routed(n), 0);
      const here = { ...plan.at[s.id] };
      for (const n of mine) netTake(n);
      occTake(s); delete plan.at[s.id];
      const cands = candidates(s, mine).slice(0, CHIP.TOP);
      let best = { ...here, score: 0 }, bc = Infinity;
      for (const c of cands) { const v = tryAt(s, c, mine); if (v < bc) { bc = v; best = c; } }
      if (!(bc < now || (bc < Infinity && rng() < Math.exp(-(bc - now) / Math.max(T, 1e-6))))) best = here;
      else if (best !== here) moves++;
      settle(s, best, mine);
    }
    routeAll();
    const t = total();
    if (t < bestCost) { bestCost = t; bestAt = JSON.stringify(plan.at); }
  }
  return { moves, bestAt, bestCost };
}
// The placements of plan.at into the grid again, every net laid anew.
function relay() {
  const nets = NETS;
  chipReset(); NETS = nets;
  for (const s of SLOTS) if (plan.at[s.id]) occPut(s);
  for (const n of NETS) n.path = null;
  return routeAll();
}
// Slot s taken out with its nets (and the nets of what it fed).
function unplace(s) {
  for (const n of NETS.filter(n => n.o === s || n.t === s)) netTake(n);
  NETS = NETS.filter(n => n.o !== s && n.t !== s);
  occTake(s); unreplace(s); delete plan.at[s.id];
}
// Everything placed and routed anew; plan.routes keeps the nets ({o, t, item, w, tiles}). As a chip's
// floorplan, the big blocks first: the burner buildings on ore (near the landing, as the game
// starts with them), the drill columns (on their ore, before anything else splits a patch), then the
// power (on the shore), then the rest in the plan's order. A fill stage keeps the pairs
// that found a place, up to the first that did not.
function chipPlaceAll() {
  const t0 = Date.now();
  rngState = (Number(SEED) % 2147483647) || 1;
  plan.at = {};
  plan.replaced = {};
  for (const st of STAGES) if (st.fill.length) plan.fills[st.id] = st.fill_max || 4;
  rebuildSlots();
  chipReset();
  const column = s => bpOf(s).partial && bpOf(s).resource && bpOf(s).resource !== 'water';
  const power = s => bpOf(s).resource === 'water';
  const burner = s => !column(s) && bpOf(s).resource && bpOf(s).resource !== 'water' && !bpOf(s).shared;
  // (no belt and no ore or water: labs; the mod leaves them to the bot's search when they are built,
  // round what the plan holds: here after everything else. The red science at a column goes beside
  // its column as soon as that is placed (Plan:attach), so the next column leaves it room; one with
  // no room, last)
  const loose = s => !column(s) && !power(s) && !burner(s) && (bpOf(s).shared || !(bpOf(s).takes.length || bpOf(s).sends.length));
  const order = [...SLOTS.filter(burner), ...SLOTS.filter(column), ...SLOTS.filter(power), ...SLOTS.filter(s => !column(s) && !power(s) && !burner(s) && !loose(s))];
  // a taker with nothing placed yet to feed it waits for the rest (its sender comes in a later stage)
  const later = [];
  for (const s of order) {
    const bp = bpOf(s);
    if (plan.at[s.id]) { /* placed with the column that feeds it */ }
    else if (bp.takes.length && !bp.shared && !bp.takes.some(item => pickSender(s, item))) later.push(s);
    else chipPlace(s);
    // what a column alone feeds (fed_by) is placed with it
    if (column(s) && plan.at[s.id]) {
      const t = nextTaker(s);
      if (t && bpOf(t).fed_by === s.name) chipPlace(t);
    }
    if (burner(s) && plan.at[s.id]) {
      const att = SLOTS.find(o => bpOf(o).shared === bp.resource && !plan.at[o.id]);
      if (att && chipPlace(att)) att.host = s;
    }
  }
  for (const s of later) if (!plan.at[s.id]) chipPlace(s);
  for (const s of SLOTS.filter(loose)) chipPlace(s);
  for (const st of STAGES) {
    if (!st.fill.length) continue;
    let pairs = 0;
    for (let p = 1; p <= plan.fills[st.id]; p++) {
      const pair = SLOTS.filter(o => o.stage === st && o.fill && o.id.startsWith(`${st.id}#f${p}.`));
      if (pairs === p - 1 && pair.every(o => plan.at[o.id])) { pairs = p; continue; }
      for (const o of pair) if (plan.at[o.id]) unplace(o);
    }
    plan.fills[st.id] = pairs;
  }
  const rounds = routeAll();
  const imp = improve();
  if (NETS.reduce((a, n) => a + routed(n), 0) > imp.bestCost) { plan.at = JSON.parse(imp.bestAt); relay(); }
  plan.routes = NETS.map(n => ({ o: n.o.id, t: n.t.id, item: n.item, w: n.w, tiles: n.path ? n.path.tiles : null }));
  CHIPSTAT = { ms: Date.now() - t0, rounds, moves: imp.moves, nets: NETS.length };
  rebuildSlots();
  rebuildOcc();
  return CHIPSTAT;
}
// After a hand edit in chip mode: the nets of plan.routes laid again on what stands (nothing moved).
function chipReroute() {
  chipReset();
  for (const s of SLOTS) if (plan.at[s.id]) occPut(s);
  for (const r of plan.routes || []) {
    const o = SLOT[r.o], t = SLOT[r.t];
    if (o && t && plan.at[o.id] && plan.at[t.id]) NETS.push(newNet(o, t, r.item, r.w));
  }
  routeAll();
  plan.routes = NETS.map(n => ({ o: n.o.id, t: n.t.id, item: n.item, w: n.w, tiles: n.path ? n.path.tiles : null }));
  rebuildOcc();
}

// rebuildOcc in chip mode: the nets of plan.routes as the belts laid (BELTS) or with no way (NOWAY).
function layRoutes() {
  for (const r of plan.routes || []) {
    const o = SLOT[r.o], t = SLOT[r.t];
    if (!o || !t || !plan.at[o.id] || !plan.at[t.id]) continue;
    const from = Math.max(o.from, t.from), until = Math.min(o.until, t.until);
    if (!r.tiles) {
      const n = newNet(o, t, r.item, r.w), e = ends(n);
      NOWAY.push({ o, t, item: r.item, from, until, a: [e.s[0] + 0.5, e.s[1] + 0.5], b: [e.g[0] + 0.5, e.g[1] + 0.5] });
      continue;
    }
    const belt = { id: `belt:${o.id}>${t.id}|${r.item}`, item: r.item, o, t, from, until, tiles: r.tiles, name: 'лента' };
    for (const [x, y] of r.tiles) occAdd(x, y, { s: belt, p: { k: 'belt', n: 'transport-belt', x, y, w: 1, h: 1, laid: true } });
    BELTS.push(belt);
  }
}
