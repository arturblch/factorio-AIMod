/*
  The plan of the base as the mod makes it: util/site_map.lua, util/router.lua and util/floorplan.lua, function
  for function (snake_case there, camelCase here). Keep in step: a change on one side goes to the other, and
  check-maps.js says whether they still place every blueprint of the four maps on the same spot.

  No page here and nothing of planner.js: the blueprints and their shapes come from blueprints.js, the map and
  the stages from whoever makes the plan. The one thing the mod has not: `allow` (the page's stages a patch is
  kept for).
*/
'use strict';
const Chip = (() => {
  // Floorplan.C
  const C = {
    TOP: 4, LOOK: 6, CANDS: 60, ROUNDS: 3, WORST: 5, T0: 20, PULL: 0.05, GAP_FAULT: 1000, FAIL: 150, FAIL_W: 7.5, NO_WAY: 1e6,
    ORE_GAP: 10, CHAIN_MIN: 1.0, COAL_W: 0.5, ROW: true, BUS: true, ROW_REACH: 64, BUS_TRIES: 12, SPIRAL: 110, COLUMN_TRIES: 20000, SPOT_TRIES: 8000, FILL_MAX: 4,
    FAR_KEEP: 1, FAR_MARGIN: 3, FAR_UNTIL: 'electric-mining-drill', TIGHT: 2 / 3, GAIN_MIN: 3, ROW_BOILERS: 24,
    STACK: true, WALL: true, WALL_GAP: 1, WALL_GAPS: 4, WALL_MORE: 150,
    // the ground held for the furnace wall, a free rectangle found first (util/floorplan.lua Plan:wall_rect)
    HOLD: true, HOLD_LINES: 11, HOLD_MIN: 6, HOLD_LINE_W: 12, HOLD_ORE: 10, HOLD_WATER: 8,
    // the furnace blocks stand in the held ground in one order, laid out before the first is placed (Plan:wallSlots; user,
    // 2026-12-18, "St Cu Cu Fe Fe Fe" from tools/planner/slots.js): a block takes the free slot of its kind whose head is
    // nearest the end of its drill pair. SLOT_GAP tiles between two blocks, SLOT_GAP_STEEL beside the steel smelter (its
    // coal goes round the head row: one tile failed the plan's check). SLOTS false: every spot of the row, as before.
    SLOTS: true, SLOT_ORDER: ['steel', 'copper', 'copper', 'iron', 'iron', 'iron'], SLOT_GAP: 2, SLOT_GAP_STEEL: 4,
    // the plate head of a consumer in the line of its furnace column's output (within LINE_TOL tiles across) is worth
    // LINE_BONUS tiles of belt a unit of flow; 0: off
    LINE_BONUS: 40, LINE_TOL: 2,
    // a furnace block whose plate output makes a pair with another plate's column (see pairHit) is worth PAIR_BONUS tiles
    PAIR_BONUS: 0, PAIR_GAP: 6, PAIR_TOL: 1, PAIR_PICK: 1,
    // the labs of a stage stand in columns of LAB_COLUMN rows (3 labs each)
    LAB: 1, LAB_COLUMN: 7,
    // a spot with a head straight on its sender's end is offered and worth DIRECT_BONUS tiles of belt a head so joined
    DIRECT_BONUS: 10,
    // the first of blocks a stage builds one on the end of the other is worth CHAIN_BONUS tiles of belt for each of those
    // that fits straight on the one before at a spot (chainLinks)
    CHAIN_BONUS: 100,
  };
  // util/ratios.lua: electric drill on ore, stone furnace on plates, yellow belt, items a second
  const RATE = { ed: 0.5, furnace: 0.3125, belt: 15 };
  const R = { TURN: 1.5, ORE: 3, UG_PEN: 4, UG_MAX: 5, MARGIN: 40, ITERS: 8, VISITS: 200000, LOOP: 12, WIDE: 2, FAR: 3 };
  const DXY = [[0, -1], [1, 0], [0, 1], [-1, 0]];   // north, east, south, west
  const LINE = [[0, 1], [-1, 0], [0, -1], [1, 0]];  // the way the lines run (Orientation)

  const overlaps = (a, b) => a.from < b.till && b.from < a.till;
  const round = v => Math.floor(v + 0.5);
  const isOre = item => item.endsWith('-ore');
  const has = (list, x) => !!list && list.includes(x);
  // a furnace block on ore: those stand level, their heads on the line the coal comes along
  const smelts = c => c.kind === 'net' && c.shape.furnaces > 0 && c.shape.takes.some(isOre);
  // (`after` of a cell: the item of its head in line, or ALL of them: a section of a stack, see stackStep)
  const ALL = '*';
  // (a cell's `before` while the plan is made: the items of its ends a taker's heads stand straight on, "a|b")
  const inLineWith = (after, item) => !!after && (after === ALL || after === item || ('|' + after + '|').includes('|' + item + '|'));
  // Copies of one blueprint built one after another in a stage stand as one block: each on the end of the one
  // before, all its heads straight at that one's ends. The step from a copy to the next, or null when the ends
  // do not meet the heads. (Coal goes by its bus: nothing that takes it is stacked.)
  // The cells a stage's `reserve` keeps, in order: {name, serves (the stage it is kept for, or undefined)}. An entry is a bare
  // name (kept for nobody, never built) or {name, serves: {[stage key]: rows}}: that many cells for each stage, in the order of
  // `stages` (a stage not in the order yet: by its number, after those that are).
  function reserveCells(st, stages) {
    const index = new Map(stages.map((s, i) => [s.key, i]));
    const num = k => Number((/\d+/.exec(k) || [0])[0]);
    const before = (a, b) => {
      const ia = index.has(a) ? index.get(a) : Infinity, ib = index.has(b) ? index.get(b) : Infinity;
      return ia !== ib ? (ia < ib ? -1 : 1) : num(a) !== num(b) ? num(a) - num(b) : a < b ? -1 : a > b ? 1 : 0;
    };
    const out = [];
    for (const r of st.reserve || []) {
      if (typeof r === 'string') { out.push({ name: r }); continue; }
      for (const key of Object.keys(r.serves || {}).sort(before)) for (let n = 0; n < r.serves[key]; n++) out.push({ name: r.name, serves: key });
    }
    return out;
  }
  function stackStep(sh) {
    let step = null;
    for (const item of sh.takes) {
      const i = sh.ports.in[item], o = sh.ports.out[item];
      if (!i || !o || i.d !== o.d || item === 'coal') return null;
      const x = o.x + DXY[o.d][0] - i.x, y = o.y + DXY[o.d][1] - i.y;
      if (step && (step[0] !== x || step[1] !== y)) return null;
      step = [x, y];
    }
    return step && (Math.abs(step[0]) >= sh.w || Math.abs(step[1]) >= sh.h) ? step : null;
  }
  // The shape of `n` copies of `sh`, `step` apart: the heads of the first, the ends of the last. Its corner is the
  // first copy's, so with the lines running north or west the others lie at negative tiles.
  function stackShape(sh, step, n) {
    const out = { ...sh, parts: [], ports: { in: sh.ports.in, out: {} }, wants: {}, w: sh.w + Math.abs(step[0]) * (n - 1), h: sh.h + Math.abs(step[1]) * (n - 1) };
    for (let k = 0; k < n; k++) for (const p of sh.parts) {
      out.parts.push({ ...p, index: out.parts.length, x0: p.x0 + step[0] * k, x1: p.x1 + step[0] * k, y0: p.y0 + step[1] * k, y1: p.y1 + step[1] * k });
    }
    for (const [item, p] of Object.entries(sh.ports.out)) out.ports.out[item] = { ...p, x: p.x + step[0] * (n - 1), y: p.y + step[1] * (n - 1) };
    for (const [item, v] of Object.entries(sh.wants)) out.wants[item] = v * n;
    for (const k of ['furnaces', 'on_belt', 'electric', 'burners']) out[k] = sh[k] * n;
    return out;
  }
  const tight = (electric, free) => electric > 0 && free < Math.ceil(C.TIGHT * electric);
  const worth = (placed, free, burners) => placed - free >= C.GAIN_MIN && (placed - free) * 2 > burners;

  // ---------------------------------------------------------------- the ground (util/site_map.lua)
  // `box` [x0, y0, x1, y1]; water, blocked as [x, y] lists, ore as {name: [x, y] list}.
  class SiteMap {
    constructor(box, water, ore, blocked) {
      [this.x0, this.y0, this.x1, this.y1] = box;
      this.w = this.x1 - this.x0 + 1;
      this.h = this.y1 - this.y0 + 1;
      const n = this.w * this.h;
      this.water = new Uint8Array(n);
      this.blocked = new Uint8Array(n);
      this.ore = new Array(n).fill(null);
      for (const [x, y] of water) if (this.inside(x, y)) this.water[this.key(x, y)] = 1;
      for (const [x, y] of blocked) if (this.inside(x, y)) this.blocked[this.key(x, y)] = 1;
      for (const [name, tiles] of Object.entries(ore)) for (const [x, y] of tiles) if (this.inside(x, y)) this.ore[this.key(x, y)] = name;
      this.hold = new Uint8Array(n);   // (ground held for the furnace wall: not cleared with the buildings)
      this.clear();
    }
    clear() {
      const n = this.w * this.h;
      this.bld = new Array(n).fill(null);
      this.prt = new Array(n).fill(null);
      this.use = new Array(n).fill(null);
      this.hist = new Float64Array(n);
    }
    key(x, y) { return (y - this.y0) * this.w + (x - this.x0); }
    inside(x, y) { return x >= this.x0 && x <= this.x1 && y >= this.y0 && y <= this.y1; }
    waterAt(x, y) { return !this.inside(x, y) || this.water[this.key(x, y)] === 1; }
    oreAt(x, y) { return this.inside(x, y) ? this.ore[this.key(x, y)] : null; }
    add(layer, x, y, e) {
      if (!this.inside(x, y)) return;
      const k = this.key(x, y);
      (layer[k] || (layer[k] = [])).push(e);
    }
    remove(layer, x, y, test) {
      if (!this.inside(x, y)) return;
      const k = this.key(x, y), list = layer[k];
      if (!list) return;
      const kept = list.filter(e => !test(e));
      layer[k] = kept.length ? kept : null;
    }
    closed(n, x, y) {
      if (!this.inside(x, y)) return true;
      const k = this.key(x, y);
      if (this.water[k] || this.blocked[k]) return true;
      if (this.hold[k] && !n.wall) return true;
      if (n.shut && n.shut.has(k)) return true;   // (Plan.keepHeads)
      const bld = this.bld[k];
      if (bld) for (const o of bld) if (overlaps(o, n)) return true;
      const prt = this.prt[k];
      if (prt) for (const p of prt) if (p.cell !== n.o && p.cell !== n.t && overlaps(p.cell, n)) return true;
      return false;
    }
    others(n, k) {
      let c = 0;
      const use = this.use[k];
      if (use) for (const m of use) if (m !== n && overlaps(m, n)) c++;
      return c;
    }
    ugEnd(n, x, y) {
      const k = this.key(x, y), use = this.use[k];
      if (use) for (const m of use) if (m !== n && overlaps(m, n) && m.path && m.path.ugAt.has(k)) return true;
      return false;
    }
  }

  // ---------------------------------------------------------------- the router (util/router.lua)
  function routeWindow(map, { s: [sx, sy], g: [gx, gy] }, wide) {
    const M = R.MARGIN * (wide || 1);
    return [Math.max(map.x0, Math.min(sx, gx) - M), Math.max(map.y0, Math.min(sy, gy) - M), Math.min(map.x1, Math.max(sx, gx) + M), Math.min(map.y1, Math.max(sy, gy) + M)];
  }
  // Where a belt of net n could get to from its start within the window at all, what others take closed: a function of x, y
  function reach(map, n, e, [x0, y0, x1, y1]) {
    const W = x1 - x0 + 1, got = new Uint8Array(W * (y1 - y0 + 1)), seen = new Uint8Array(got.length * 4), shut = new Uint8Array(got.length), states = [];
    const open = (x, y) => {
      if (x < x0 || x > x1 || y < y0 || y > y1) return false;
      const t = (y - y0) * W + x - x0;
      if (!shut[t]) shut[t] = map.closed(n, x, y) || map.others(n, map.key(x, y)) > 0 ? 2 : 1;
      return shut[t] === 1;
    };
    const add = (x, y, d) => {
      if (!open(x, y)) return;
      const t = (y - y0) * W + x - x0;
      if (seen[t * 4 + d]) return;
      got[t] = seen[t * 4 + d] = 1;
      states.push([x, y, d]);
    };
    add(e.s[0], e.s[1], e.sd);
    for (let i = 0; i < states.length; i++) {
      const [x, y, d] = states[i], [dx, dy] = DXY[d];
      for (let nd = 0; nd < 4; nd++) if (nd !== (d + 2) % 4) add(x + DXY[nd][0], y + DXY[nd][1], nd);
      for (let j = 2; n.ug && j <= R.UG_MAX; j++) {
        const u = x + dx * j, v = y + dy * j;
        if (!map.inside(u - dx, v - dy) || map.ugEnd(n, u - dx, v - dy)) break;
        if (open(u, v)) { got[(v - y0) * W + u - x0] = 1; add(u + dx, v + dy, d); }   // (an exit sends straight on)
      }
    }
    return (x, y) => x >= x0 && x <= x1 && y >= y0 && y <= y1 && got[(y - y0) * W + x - x0] === 1;
  }
  function route(map, n, e, pres, wide) {
    if (!e) return null;
    if (e.direct) return { tiles: [], ug: 0, ugAt: new Set() };
    const [sx, sy] = e.s, [gx, gy] = e.g, gd = e.gd;
    if (map.closed(n, sx, sy) || map.closed(n, gx, gy)) return null;
    const [x0, y0, x1, y1] = routeWindow(map, e, wide);
    const W2 = x1 - x0 + 1, T = W2 * (y1 - y0 + 1), N = T * 4;
    const g = new Float64Array(N).fill(Infinity), came = new Int32Array(N).fill(-1), jump = new Uint8Array(N), done = new Uint8Array(N);
    const sid = (x, y, d) => ((y - y0) * W2 + (x - x0)) * 4 + d;
    const tileCost = new Float64Array(T).fill(NaN);
    const cost = (x, y) => {
      const t = (y - y0) * W2 + (x - x0);
      let v = tileCost[t];
      if (v === v) return v;
      if (map.closed(n, x, y)) v = Infinity;
      else {
        const k = map.key(x, y), c = map.others(n, k);
        if (c > 0 && pres === Infinity) v = Infinity;
        else {
          const base = (map.ore[k] ? R.ORE : 1) + map.hist[k];
          v = c > 0 ? base * (1 + pres * c) : base;
        }
      }
      tileCost[t] = v;
      return v;
    };
    const h = (x, y) => Math.abs(x - gx) + Math.abs(y - gy);
    const heap = [], f = [];
    const push = (s, v) => {
      let j = heap.length;
      heap.push(s); f.push(v);
      while (j > 0) {
        const p = (j - 1) >> 1;
        if (f[p] <= f[j]) break;
        const hp = heap[p], fp = f[p];
        heap[p] = heap[j]; f[p] = f[j]; heap[j] = hp; f[j] = fp;
        j = p;
      }
    };
    const pop = () => {
      const s = heap[0], last = heap.pop(), lf = f.pop(), len = heap.length;
      if (len) {
        heap[0] = last; f[0] = lf;
        let j = 0;
        for (;;) {
          const l = 2 * j + 1, r = l + 1;
          let m = j;
          if (l < len && f[l] < f[m]) m = l;
          if (r < len && f[r] < f[m]) m = r;
          if (m === j) break;
          const hm = heap[m], fm = f[m];
          heap[m] = heap[j]; f[m] = f[j]; heap[j] = hm; f[j] = fm;
          j = m;
        }
      }
      return s;
    };
    const crosses = (x, y, from) => {
      const t = (y - y0) * W2 + (x - x0);
      let k = from;
      for (let i = 0; i < R.LOOP; i++) {
        if (k < 0) return false;
        if (k >> 2 === t) return true;
        k = came[k];
      }
      return false;
    };
    const relax = (x, y, nd, c, jumped, from) => {
      const s = sid(x, y, nd);
      const ng = g[from] + c + ((x === gx && y === gy && nd !== gd) ? R.TURN : 0);
      if (ng < g[s] && !crosses(x, y, from)) {
        g[s] = ng; came[s] = from; jump[s] = jumped;
        push(s, ng + h(x, y));
      }
    };
    const s0 = sid(sx, sy, e.sd);
    g[s0] = cost(sx, sy);
    // (the tile at the goal may be another belt's: then there is no need to go anywhere)
    if (g[s0] === Infinity || cost(gx, gy) === Infinity) return null;
    push(s0, g[s0] + h(sx, sy));
    let goal = -1, visits = 0;
    while (heap.length > 0 && visits < R.VISITS) {
      const k = pop();
      if (done[k]) continue;
      done[k] = 1;
      visits++;
      const d = k & 3, t = k >> 2, x = t % W2 + x0, y = Math.floor(t / W2) + y0;
      if (x === gx && y === gy) { goal = k; break; }
      for (let nd = 0; nd < 4; nd++) {
        if (nd === (d + 2) % 4 || (jump[k] && nd !== d)) continue;   // (an exit sends straight on)
        const nx = x + DXY[nd][0], ny = y + DXY[nd][1];
        if (nx < x0 || nx > x1 || ny < y0 || ny > y1) continue;
        const c = cost(nx, ny);
        if (c < Infinity) relax(nx, ny, nd, c + (nd !== d ? R.TURN : 0), 0, k);
      }
      if (n.ug && !jump[k]) {
        const [dx, dy] = DXY[d];
        for (let j = 2; j <= R.UG_MAX; j++) {
          const bx = x + dx * j, by = y + dy * j;
          if (bx < x0 || bx > x1 || by < y0 || by > y1) break;
          if (map.ugEnd(n, x + dx * (j - 1), y + dy * (j - 1))) break;   // (another pair's end between)
          if (!(bx === gx && by === gy && d !== gd)) {
            const c = cost(bx, by);
            if (c < Infinity) relax(bx, by, d, c + j - 1 + R.UG_PEN, 1, k);
          }
        }
      }
    }
    if (goal < 0) return null;
    const states = [];
    for (let k = goal; k >= 0; k = came[k]) states.push(k);
    states.reverse();
    const tiles = [], ugAt = new Set();
    let ug = 0;
    states.forEach((s, j) => {
      const d = s & 3, t = s >> 2, x = t % W2 + x0, y = Math.floor(t / W2) + y0, nxt = states[j + 1];
      let dir = nxt !== undefined ? nxt & 3 : gd;
      const kind = nxt !== undefined && jump[nxt] ? 'i' : jump[s] ? 'o' : 'b';
      if (kind === 'i') { ug++; ugAt.add(map.key(x, y)); }
      if (kind === 'o') { ugAt.add(map.key(x, y)); dir = d; }
      tiles.push([x, y, dir, kind]);
    });
    return { tiles, ug, ugAt };
  }
  function put(map, n) {
    if (!n.path) return;
    for (const [x, y] of n.path.tiles) map.add(map.use, x, y, n);
    if (n.tap) map.add(map.use, n.tap.sx, n.tap.sy, n);
  }
  function take(map, n) {
    if (!n.path) return;
    for (const [x, y] of n.path.tiles) map.remove(map.use, x, y, m => m === n);
    if (n.tap) map.remove(map.use, n.tap.sx, n.tap.sy, m => m === n);
  }
  const heaviestFirst = (a, b) => a.w !== b.w ? b.w - a.w : a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
  function shared(map, order) {
    const over = new Set();
    for (const n of order) if (n.path) for (const [x, y] of n.path.tiles) {
      const k = map.key(x, y);
      if (map.others(n, k) > 0) over.add(k);
    }
    return over;
  }
  const touching = (map, order, over) => order.filter(n => n.path && n.path.tiles.some(([x, y]) => over.has(map.key(x, y))));
  function routeAll(map, nets, endsOf) {
    for (const n of nets) take(map, n);
    map.hist.fill(0);
    const order = [...nets].sort(heaviestFirst);
    let pres = 0.5, rounds = 0;
    for (const n of order) { n.path = route(map, n, endsOf(n), pres); put(map, n); }
    while (rounds < R.ITERS) {
      const over = shared(map, order);
      if (!over.size) break;
      for (const k of over) map.hist[k] += 1;
      pres *= 2;
      const torn = touching(map, order, over);
      for (const n of torn) take(map, n);
      for (const n of torn) { n.path = route(map, n, endsOf(n), pres); put(map, n); }
      rounds++;
    }
    const over = shared(map, order);
    if (over.size) {
      const torn = touching(map, order, over);
      for (const n of torn) take(map, n);
      for (const n of torn) { n.path = route(map, n, endsOf(n), Infinity); put(map, n); }
    }
    return rounds;
  }

  // ---------------------------------------------------------------- the plan (util/floorplan.lua)
  const centre = c => [c.at.x + c.shape.w / 2, c.at.y + c.shape.h / 2];
  function ends(n) {
    const { o, t, tap, join } = n;
    const e = tap || o.shape.ports.out[n.item], hd = join || t.shape.ports.in[n.item];
    if (!(e && hd && o.at && t.at)) return null;
    const sv = DXY[e.d], gv = DXY[hd.d];
    // (a tap leaves the other half of its splitter, a join ends in the side of the tile at join.x, join.y)
    const sx = (tap ? tap.sx : o.at.x + e.x) + sv[0], sy = (tap ? tap.sy : o.at.y + e.y) + sv[1];
    const hx = join ? join.x : t.at.x + hd.x, hy = join ? join.y : t.at.y + hd.y;
    return { s: [sx, sy], sd: e.d, g: [hx - gv[0], hy - gv[1]], gd: hd.d, direct: !join && sx === hx && sy === hy };
  }
  const routed = n => n.path ? n.w * (n.path.tiles.length + R.UG_PEN * n.path.ug) : Math.max(n.w, C.FAIL_W) * C.FAIL;
  const samePort = (shape, kind, a, b) => {
    const p = shape.ports[kind][a], q = shape.ports[kind][b];
    return !!p && !!q && p.x === q.x && p.y === q.y && p.d === q.d;
  };
  // (floorplan.lua: fills_head) whether a sender sends, from its one end of `item`, every other item riding a lane of
  // that head: a head two items share takes both from one sender
  const fillsHead = (o, t, item) => (t.takes || []).every(other => other === item || !samePort(t, 'in', item, other) || samePort(o, 'out', item, other));
  const kindOf = bp => bp.shared ? null : bp.power ? 'power' : bp.resource && bp.partial ? 'column' : bp.resource ? 'burner'
    : bp.lab && C.LAB ? 'lab' : bp.takes.length || bp.sends.length ? 'net' : null;   // (labs: where the bot would put them, when they are built)
  const byDistance = (list, ox, oy, ax, ay) => list.map(t => [t[0] - ax, t[1] - ay, (t[0] - ox) ** 2 + (t[1] - oy) ** 2]);
  const nearestFirst = (a, b) => a[2] - b[2] || a[1] - b[1] || a[0] - b[0];
  const anchorsOf = sh => sh.parts.filter(p => p.mines).map(p => [p.mines.x0, p.mines.y0]).sort((a, b) => a[1] - b[1] || a[0] - b[0]);
  const waterPart = sh => { let pump; for (const p of sh.parts) if (p.water) pump = p; return pump; };

  let SPIRAL = null;
  function spiral() {
    if (SPIRAL) return SPIRAL;
    SPIRAL = [];
    const r = C.SPIRAL;
    for (let dx = -r; dx <= r; dx++) for (let dy = -r; dy <= r; dy++) if (dx * dx + dy * dy <= r * r) SPIRAL.push([dx, dy, dx * dx + dy * dy]);
    SPIRAL.sort(nearestFirst);
    return SPIRAL;
  }

  // The tail's step along its row and how many boilers it adds.
  function tailStep(tail) {
    const anchor = tail.anchors[0];
    let back = null, own = 0;
    for (const b of tail.buildings) {
      if (b.type !== anchor.type) continue;
      own++;
      const dx = anchor.x - b.x, dy = anchor.y - b.y;
      if (!back || dx * dx + dy * dy < back[0] * back[0] + back[1] * back[1]) back = [dx, dy];
    }
    return [back, own];
  }

  // Whether tail c with its corner at X, Y carries on the power row of cell o, and tile x, y is the one that row keeps
  // past its coal belt (`reserve`): there the tail's first belt goes, and nothing else.
  function carriesOn(c, X, Y, o, x, y) {
    if (!(o.at && o.bp && o.bp.power && o.bp.reserved)) return false;
    if (!o.shape.parts.some(p => p.kept && x === o.at.x + p.x0 && y === o.at.y + p.y0)) return false;
    const a = c.bp.anchors[0];
    return o.bp.buildings.some(b => b.type === a.type && o.at.x + b.x === X + a.x && o.at.y + b.y === Y + a.y);
  }

  class Plan {
    /* o: map (a SiteMap), stages ([{key, build, fill, fill_max, remove, needs, milestone}]), library(name, orient)
       the parsed blueprint or null, variants(name), shape(bp), seed, turns (the base's), landing, replace,
       allow(cell, x, y) (optional: a drill may mine at x, y). */
    constructor(o) {
      this.map = o.map; this.stages = o.stages; this.cells = []; this.cell = {}; this.nets = []; this.fills = {};
      this.turns = (((o.turns || 0) % 4) + 4) % 4; this.landing = o.landing || [0, 0];
      this.library = o.library; this.shapeOf = o.shape; this.replacing = o.replace !== false; this.allow = o.allow || null; this.rowY = null;
      this.o = o;
      this.rng = (o.seed == null ? 1 : o.seed) % 2147483647;
      if (this.rng === 0) this.rng = 1;
      // the last stage closed to the far ore (-1: none)
      this.farUpto = -1;
      o.stages.forEach((st, i) => { if (st.milestone === C.FAR_UNTIL) this.farUpto = i; });
      // underground belts from the first stage that waits for logistics
      this.ugFrom = Infinity;
      o.stages.forEach((st, i) => { for (const tech of (st.needs && st.needs.researched) || []) if (tech === 'logistics') this.ugFrom = Math.min(this.ugFrom, i); });
      const add = (st, i, id, name, pair, kept) => {
        const bp = o.library(name);
        if (!bp) return [null, 0];
        let till = Infinity;
        for (let j = i + 1; j < o.stages.length; j++) for (const removed of o.stages[j].remove || []) if (removed === name && till === Infinity) till = j;
        // (the next copy of a stack: no cell of its own until the plan is made, Plan.unstack)
        const prev = this.cells[this.cells.length - 1];
        // (ground kept and ground built on do not make one stack)
        if (C.STACK && !o.sections && !pair && prev && prev.key === st.key && prev.name === name && prev.kind === 'net' && !!prev.kept === !!kept && stackStep(prev.shape)) {
          (prev.ids || (prev.ids = [prev.id])).push(id);
          return [prev, prev.ids.length];
        }
        const c = { id, name, bp, shape: this.shapeOf(bp), key: st.key, from: i, till, pair, kind: kindOf(bp), n: this.cells.length + 1, at: null, kept: !!kept };
        if (bp.shared) {
          const layouts = o.variants ? o.variants(name) : [];
          c.kind = 'attached';
          c.layouts = layouts.length ? layouts : [bp];
        }
        if (bp.tail) { c.tailName = bp.tail; this.tailName = bp.tail; }
        this.cells.push(c);
        this.cell[id] = c;
        return [c, 1];
      };
      // Ground kept for what is built later (a stage's `reserve`): spare[stage key][name] -> the cells kept for that stage,
      // in order. The stage that builds that name takes them, as many as `serves` says: the cell stays where it is planned,
      // held from the stage that kept it, and is now that stage's own slot. A cell kept for no stage is nobody's.
      const spare = {};
      const claim = (id, stageKey, name) => {
        const list = (spare[stageKey] || {})[name];
        if (!list || !list.length) return false;
        const e = list.shift(), c = e.cell;
        // (copies kept one after another are a stack: taken copy by copy, Plan.unstack)
        if (c.ids) { (c.claimed || (c.claimed = {}))[e.copy] = id; return true; }
        delete this.cell[c.id];
        c.id = id; c.reserve = false;
        this.cell[id] = c;
        return true;
      };
      o.stages.forEach((st, i) => {
        (st.build || []).forEach((name, k) => { if (!claim(`${st.key}#${k + 1}`, st.key, name)) add(st, i, `${st.key}#${k + 1}`, name); });
        reserveCells(st, o.stages).forEach((kept, k) => {
          const [c, copy] = add(st, i, `${st.key}#r${k + 1}`, kept.name, undefined, true);
          if (c) {
            c.reserve = true; c.serves = kept.serves;
            if (kept.serves) (((spare[kept.serves] = spare[kept.serves] || {})[kept.name]) = spare[kept.serves][kept.name] || []).push({ cell: c, copy });
          }
        });
        if (st.fill && st.fill.length) {
          this.fills[st.key] = st.fill_max || C.FILL_MAX;
          for (let p = 1; p <= this.fills[st.key]; p++) st.fill.forEach((name, k) => add(st, i, `${st.key}#f${p}.${k + 1}`, name, p));
        }
      });
      for (const c of this.cells) if (c.ids) {
        c.single = c.shape; c.step = stackStep(c.shape); c.shape = stackShape(c.shape, c.step, c.ids.length);
      }
    }

    // The stacks as single cells again: the copies on their spots (or on none), joined end to head.
    unstack(only) {
      const cells = [];
      for (const c of this.cells) {
        if (!c.ids || (only && c !== only)) { cells.push(c); continue; }
        const { ids, single, step, claimed, parts: was, ...rest } = c;
        if (c.at) this.take(c);
        const parts = ids.map((id, k) => ({ ...rest, id: (claimed || {})[k + 1] || id, shape: single, own: null, res: null,
          reserve: !!c.reserve && !(claimed || {})[k + 1],
          at: c.at ? { x: c.at.x + step[0] * k, y: c.at.y + step[1] * k, after: k ? ALL : c.at.after } : null }));
        c.parts = parts;
        for (const p of parts) if (p.at) this.put(p);
        for (const n of this.nets) {
          if (n.t === c) n.t = parts[0];
          if (n.o === c) n.o = parts[parts.length - 1];
          n.id = `${n.o.id}>${n.t.id}|${n.item}`;
        }
        for (let k = 1; c.at && k < parts.length; k++) {
          const joined = [];
          for (const item of single.takes) {
            if (joined.some(i => samePort(single, 'out', i, item) && samePort(single, 'in', i, item))) continue;
            joined.push(item);
            const n = this.net(parts[k - 1], parts[k], item, Math.max(0.5, Math.min(RATE.belt, single.wants[item] || 0)));
            n.path = route(this.map, n, ends(n), Infinity);
            put(this.map, n);
            this.nets.push(n);
          }
        }
        cells.push(...parts);
      }
      this.cells = cells;
      cells.forEach((c, i) => { c.n = i + 1; this.cell[c.id] = c; });
    }

    random() {
      this.rng = this.rng * 16807 % 2147483647;
      return this.rng / 2147483647;
    }
    across(x, y) { const v = LINE[this.turns]; return x * v[1] - y * v[0]; }

    // The ore tiles by resource (x first, then y, as the mod sorts its keys), and the patches.
    ores() {
      if (this.oreTiles) return [this.oreTiles, this.patches];
      const tiles = {}, patches = [], map = this.map, seen = new Uint8Array(map.w * map.h);
      for (let x = map.x0; x <= map.x1; x++) for (let y = map.y0; y <= map.y1; y++) {
        const k = map.key(x, y), name = map.ore[k];
        if (!name) continue;
        (tiles[name] || (tiles[name] = [])).push([x, y]);
        if (seen[k]) continue;
        const p = { ore: name, x0: x, y0: y, x1: x, y1: y, sx: 0, sy: 0, n: 0 };
        const stack = [[x, y]];
        seen[k] = 1;
        while (stack.length) {
          const [tx, ty] = stack.pop();
          p.x0 = Math.min(p.x0, tx); p.y0 = Math.min(p.y0, ty); p.x1 = Math.max(p.x1, tx); p.y1 = Math.max(p.y1, ty);
          p.sx += tx; p.sy += ty; p.n++;
          for (let dx = -2; dx <= 2; dx++) for (let dy = -2; dy <= 2; dy++) {
            if (!map.inside(tx + dx, ty + dy)) continue;
            const m = map.key(tx + dx, ty + dy);
            if (!seen[m] && map.ore[m] === name) { seen[m] = 1; stack.push([tx + dx, ty + dy]); }
          }
        }
        p.cx = p.sx / p.n; p.cy = p.sy / p.n;
        patches.push(p);
      }
      this.oreTiles = tiles;
      this.patches = patches;
      return [tiles, patches];
    }

    farRects() {
      const byOre = {};
      for (const p of this.ores()[1]) (byOre[p.ore] || (byOre[p.ore] = [])).push(p);
      const rects = [];
      for (const ore of Object.keys(byOre).sort()) {
        const dist = p => Math.sqrt((p.cx - this.landing[0]) ** 2 + (p.cy - this.landing[1]) ** 2);
        const list = byOre[ore].sort((a, b) => dist(a) - dist(b) || (a.x0 * 100000 + a.y0) - (b.x0 * 100000 + b.y0));
        for (const p of list.slice(C.FAR_KEEP)) rects.push({ ore, x0: p.x0 - C.FAR_MARGIN, y0: p.y0 - C.FAR_MARGIN, x1: p.x1 + C.FAR_MARGIN, y1: p.y1 + C.FAR_MARGIN });
      }
      return rects;
    }
    farSet() {
      if (this.farTiles !== undefined) return this.farTiles;
      this.farTiles = null;
      if (this.farUpto >= 0) {
        const set = new Set();
        for (const r of this.farRects()) for (let x = r.x0; x <= r.x1; x++) for (let y = r.y0; y <= r.y1; y++) if (this.map.inside(x, y)) set.add(this.map.key(x, y));
        if (set.size) this.farTiles = set;
      }
      return this.farTiles;
    }

    shore() {
      if (this.shoreTiles) return this.shoreTiles;
      const list = [], map = this.map;
      for (let x = map.x0; x <= map.x1; x++) for (let y = map.y0; y <= map.y1; y++) {
        if (!map.water[map.key(x, y)]) continue;
        let land = false;
        for (let dx = -2; dx <= 2 && !land; dx++) for (let dy = -2; dy <= 2 && !land; dy++) {
          land = map.inside(x + dx, y + dy) && !map.water[map.key(x + dx, y + dy)];
        }
        if (land) list.push([x, y]);
      }
      this.shoreTiles = list;
      return list;
    }

    // Cell c at corner X, Y (`inLine`: the item of a head straight at a sender's end). `report` (the page's, the
    // mod has no such thing): {bad: [[x, y]], why: Set} filled with every fault; nothing is left unchecked then.
    check(c, X, Y, inLine, report, before) {
      // (a bay stands on the ground its host keeps)
      if (c.bp.bay_of) return { ok: true, skip: new Set(), placed: 0, built: 0, blocked: false };
      const map = this.map, sh = c.shape, bp = c.bp, partial = bp.partial;
      const skip = new Set();
      // (placed: drills the plan counts, the whole mining area on their ore; built: drills the bot puts up there,
      // any of their ore under them and no other, as BuildBlueprintTask has it)
      let placed = 0, built = 0, blocked = false, ok = true;
      const far = c.from <= this.farUpto ? this.farSet() : null;
      const fault = (x, y, why) => { if (report) { report.bad.push([x, y]); report.why.add(why); } };
      const held = !smelts(c);
      const taken = (k, x, y) => {   // (x, y: given for a tail's first belt)
        if (map.blocked[k]) return 'blocked';
        if (held && map.hold[k]) return 'wall';
        const bld = map.bld[k];
        if (bld) for (const o of bld) if (o !== c && overlaps(o, c) && !(x !== undefined && carriesOn(c, X, Y, o, x, y))) return 'building';
        const use = map.use[k];
        if (use) for (const n of use) if (overlaps(n, c)) return 'belt';
        return null;
      };
      const portAt = k => {
        const prt = map.prt[k];
        if (prt) for (const p of prt) if (p.cell !== c && overlaps(p.cell, c) && !(p.out && inLineWith(inLine, p.item))
          && !(!p.out && inLineWith(before, p.item))) return true;
        return false;
      };
      for (const p of sh.parts) {
        let bad = false, why = false;
        const marks = report ? [] : null;
        const fail = (x, y, w) => { bad = true; if (marks) marks.push([x, y, w]); };
        for (let x = X + p.x0; x <= X + p.x1; x++) {
          for (let y = Y + p.y0; y <= Y + p.y1; y++) {
            if (!map.inside(x, y)) { fail(x, y, 'outside'); continue; }
            const k = map.key(x, y);
            if (far && far.has(k)) fail(x, y, 'far');   // (the far ore is not gone to yet)
            if (map.water[k]) fail(x, y, 'water');      // (a pump too stands on land, its front over water)
            const t = p.joint ? taken(k, x, y) : taken(k), q = portAt(k);
            if (t || q) { fail(x, y, t || 'port'); why = true; }
            if ((bp.power || !bp.resource) && !bp.shared && map.ore[k]) fail(x, y, 'on-ore');
          }
        }
        for (const [wx, wy] of p.water || []) if (!map.waterAt(X + wx, Y + wy)) fail(X + wx, Y + wy, 'no-water');
        if (p.mines) {
          const free = !bad;
          let own = 0, other = 0;
          for (let x = X + p.mines.x0; x <= X + p.mines.x1; x++) {
            for (let y = Y + p.mines.y0; y <= Y + p.mines.y1; y++) {
              const o = map.oreAt(x, y);
              if (o !== bp.resource) fail(x, y, o ? 'other-ore:' + o : 'off-ore');
              if (o === bp.resource) own++; else if (o) other++;
            }
          }
          if (p.drill && free && own && !other) built++;
          if (this.allow) {
            const cx = X + (p.mines.x0 + p.mines.x1 >> 1), cy = Y + (p.mines.y0 + p.mines.y1 >> 1);
            if (!this.allow(c, cx, cy)) fail(cx, cy, 'kept');
          }
        }
        if (bad && p.drill && partial) {
          skip.add(p.index);
          blocked = blocked || why;
        } else {
          if (p.drill) placed++;
          if (bad) {
            ok = false;
            if (marks) for (const [x, y, w] of marks) fault(x, y, w);
            if (!partial && !report) return { ok: false, skip, placed };
          }
        }
      }
      for (const [kind, ahead] of [['out', 1], ['in', -1]]) {
        for (const [item, p] of Object.entries(sh.ports[kind])) {
          if (kind === 'in' && inLineWith(inLine, item)) continue;
          if (kind === 'out' && inLineWith(before, item)) continue;
          const x = X + p.x + DXY[p.d][0] * ahead, y = Y + p.y + DXY[p.d][1] * ahead;
          const end = kind === 'out' ? 'end-blocked' : 'head-blocked';
          if (!map.inside(x, y) || map.water[map.key(x, y)] || taken(map.key(x, y))) { ok = false; fault(x, y, end); }
          // another cell's port tile here serves another item, or is of the same kind: two lines would meet
          const prt = map.inside(x, y) ? map.prt[map.key(x, y)] : null;
          if (prt) for (const q of prt) if (q.cell !== c && !(q.item === item && q.out !== (kind === 'out'))) { ok = false; fault(x, y, 'lines-meet'); }
        }
      }
      if (partial && placed < Math.max(partial.min_drills || 1, 1)) { ok = false; if (report) report.why.add('few-drills'); }
      return { ok, skip, placed, built, blocked };
    }

    put(c) {
      const map = this.map, sh = c.shape;
      // (a bay stands on the ground its host keeps: nothing of its own to hold, and it goes where the host goes)
      if (c.bp.bay_of) { c.res = { ok: true, skip: new Set(), placed: 0, built: 0 }; c.own = []; c.bldKeys = []; c.prtKeys = []; return; }
      c.res = this.check(c, c.at.x, c.at.y, c.at.after, undefined, c.at.before);
      c.own = []; c.bldKeys = []; c.prtKeys = [];
      for (const p of sh.parts) {
        if (c.res.skip.has(p.index)) continue;
        for (let x = c.at.x + p.x0; x <= c.at.x + p.x1; x++) {
          for (let y = c.at.y + p.y0; y <= c.at.y + p.y1; y++) {
            map.add(map.bld, x, y, c);
            c.own.push([x, y]);
            if (!p.joint) c.bldKeys.push([x, y]);   // (that one is the row's ground)
          }
        }
      }
      for (const [kind, ahead] of [['out', 1], ['in', -1]]) {
        for (const [item, p] of Object.entries(sh.ports[kind])) {
          const x = c.at.x + p.x + DXY[p.d][0] * ahead, y = c.at.y + p.y + DXY[p.d][1] * ahead;
          map.add(map.prt, x, y, { cell: c, item, out: kind === 'out' });
          c.own.push([x, y]);
          // (behind a head in line is its sender's end: the sender's ground)
          // (ahead of an end in line is its taker's head: the taker's ground)
          if (!(kind === 'in' && inLineWith(c.at.after, item)) && !(kind === 'out' && inLineWith(c.at.before, item))) c.prtKeys.push([x, y]);
        }
      }
      const bay = this.bayOf(c);
      if (bay) { bay.at = { x: c.at.x, y: c.at.y }; bay.host = c; }
    }
    // The cell of the bay beside host c (the n-th such host's is the n-th bay), or null.
    bayOf(c) {
      if (!c.bp.reserved) return null;
      const rank = this.cells.filter(o => o.name === c.name).indexOf(c);
      return this.cells.filter(o => o.bp.bay_of === c.name)[rank] || null;
    }
    take(c) {
      const map = this.map;
      const bay = this.bayOf(c);
      if (bay) { bay.at = null; bay.host = null; }
      for (const [x, y] of c.own || []) {
        map.remove(map.bld, x, y, e => e === c);
        map.remove(map.prt, x, y, e => e.cell === c);
      }
      c.own = [];
    }

    // -------------------------------------------------------------- nets
    net(o, t, item, w) {
      const n = { id: `${o.id}>${t.id}|${item}`, o, t, item, w, gap: isOre(item) && !!o.bp.partial, from: Math.max(o.from, t.from), till: Math.min(o.till, t.till), path: null, wall: smelts(o) || smelts(t) };
      n.ug = n.from >= this.ugFrom;
      return n;
    }
    estimate(n) {
      const e = ends(n);
      if (!e) return 0;
      if (e.direct) return n.gap ? n.w * C.GAP_FAULT : 0;
      const len = Math.abs(e.g[0] - e.s[0]) + Math.abs(e.g[1] - e.s[1]) + 1 + (e.sd !== e.gd ? R.TURN : 0);
      return n.w * (len + ((n.gap && len < C.ORE_GAP) ? C.GAP_FAULT : 0));
    }

    // What cell o sends of `item` a second along the nets so far.
    sends(o, item) {
      const fed = new Map(), memo = new Map(), smelted = new Map();
      for (const n of this.nets) fed.set(n.t.id + '|' + n.item, n.o);
      const inflow = (c, it, d) => { const from = fed.get(c.id + '|' + it); return from ? out(from, it, d + 1) : 0; };
      const smelt = (c, ore, d) => {
        const k = c.id;
        if (smelted.has(k)) return smelted.get(k);
        smelted.set(k, { smelt: 0, belt: 0 });
        const sh = c.shape;
        const s = Math.min(Math.min(inflow(c, ore, d), RATE.belt), sh.furnaces * RATE.furnace);
        smelted.set(k, { smelt: s, belt: sh.furnaces > 0 ? s * sh.on_belt / sh.furnaces : 0 });
        return smelted.get(k);
      };
      const out = (c, it, d) => {
        const k = c.id + '|' + it;
        if (memo.has(k)) return memo.get(k);
        if (d > 60) return 0;
        memo.set(k, 0);   // (a loop of belts gives nothing)
        const takes = new Set(c.shape.takes), sends = new Set(c.shape.sends);
        const ore = c.shape.takes.find(isOre);
        let f = 0;
        if (isOre(it) || it === 'coal') {
          f = inflow(c, it, d);
          if (c.bp.partial && sends.has(it)) f = f + RATE.ed * (c.res ? c.res.placed : c.shape.electric);
          f = Math.min(f, RATE.belt);
          if (takes.has(it)) {
            if (it === 'coal') f = f - Math.min(f, c.shape.wants.coal || 0); else f = f - smelt(c, it, d).smelt;
          }
        } else {
          f = inflow(c, it, d);
          if (ore && sends.has(it)) f = f + smelt(c, ore, d).belt;
          if (takes.has(it)) f = f - Math.min(f, c.shape.wants[it] || 0);
        }
        if (!sends.has(it)) f = 0;
        memo.set(k, f);
        return f;
      };
      return out(o, item, 0);
    }

    // (want: the across position of the column a plate line should come from, to make a pair with the other plate's)
    // (but: cells passed over, otherSenders)
    pickSender(s, item, want, but) {
      let best = null;
      for (const o of this.cells) {
        if (!(o !== s && o.at && !(but && but.has(o)) && overlaps(o, s) && o.shape.ports.out[item] && fillsHead(o.shape, s.shape, item) && (!s.bp.fed_by || o.name === s.bp.fed_by))) continue;
        if (s.bp.takes_from && s.bp.takes_from[item] && o.name !== s.bp.takes_from[item]) continue;
        // (the ends a blueprint keeps feed only copies of it)
        if (o.name !== s.name && has(o.bp.keeps, item)) continue;
        let free = true;
        for (const n of this.nets) if (n.o === o && (n.item === item || samePort(o.shape, 'out', n.item, item))) free = false;
        if (free && has(o.shape.takes, item)) {
          free = false;
          for (const n of this.nets) if (n.t === o && (n.item === item || samePort(o.shape, 'in', n.item, item))) free = true;
        }
        if (!free) continue;
        const f = this.sends(o, item);
        if (isOre(item) && f < C.CHAIN_MIN) continue;
        // (Plan:reseat only: the maker before one that passes the item on, both may show no flow, sends counts no assembler's product)
        const made = this.reseating && !has(o.shape.takes, item) ? 1 : 0;
        const late = o.from > s.from ? 1 : 0;
        let off = 0;
        if (want !== undefined && want !== null) { const r = this.rootAcross(o, item); off = r !== null && Math.abs(r - want) <= C.PAIR_TOL ? 0 : 1; }
        if (!best || late < best.late || (late === best.late && (off < best.off || (off === best.off && (f > best.f || (f === best.f && (made > best.made || (made === best.made && o.from < best.o.from))))))))
          best = { o, f, late, off, made };
      }
      return best;
    }

    // -------------------------------------------------------------- placing
    origin(s) {
      const bp = s.bp;
      // (a column that sends to a head standing, the coal of a power row: the nearest ore to that head)
      if (bp.resource && !bp.power) {
        for (const item of s.shape.sends) {
          const t = this.headWaiting(s, item);
          if (t) { const head = t.shape.ports.in[item]; return [t.at.x + head.x, t.at.y + head.y]; }
        }
      }
      const before = this.cells.filter(o => o !== s && o.at && o.from <= s.from && s.from < o.till);
      const last = test => { for (let i = before.length - 1; i >= 0; i--) if (test(before[i])) return centre(before[i]); return null; };
      if (bp.resource && !bp.power) return last(o => o.bp.resource === bp.resource) || [this.landing[0], this.landing[1]];
      // (labs: among the buildings that hold some of the latest stage that has any, where the packs are; the next row of a
      // stage's own labs is put by placeLab, beside the one before)
      if (s.kind === 'lab') {
        const holders = before.filter(o => o.kind !== 'lab' && o.shape.parts.some(p => p.name === 'lab'));
        const latest = holders.reduce((v, o) => Math.max(v, o.from), -1);
        const mine = holders.filter(o => o.from === latest).map(centre);
        if (mine.length) return [mine.reduce((a, c) => a + c[0], 0) / mine.length, mine.reduce((a, c) => a + c[1], 0) / mine.length];
        const near = last(o => o.kind === 'lab');
        if (near) return near;
      }
      // (a power row takes its coal by a line: it stands where its water is, not by its sender)
      if (s.shape.takes.length > 0 && !bp.power) {
        for (let i = before.length - 1; i >= 0; i--) {
          const o = before[i];
          for (const item of o.shape.sends) {
            if (!has(s.shape.takes, item)) continue;
            for (const sent of o.shape.sends) {
              const e = o.shape.ports.out[sent];
              if (e) return [o.at.x + e.x, o.at.y + e.y];
            }
            return centre(o);
          }
        }
      }
      return last(o => o.bp.power && o.bp.generates !== false) || last(() => true) || [this.landing[0], this.landing[1]];
    }

    // Where the bot's search would put cell s.
    // The rows of labs of one stage, as a field: a column of LAB_COLUMN rows one after another along the lines, then the
    // next column across, beside the first row of the one before.
    placeLab(s) {
      const sh = s.shape, v = LINE[this.turns];
      const mine = this.cells.filter(o => o !== s && o.kind === 'lab' && o.at && o.key === s.key && overlaps(o, s));
      if (!mine.length) return false;
      const along = o => o.at.x * v[0] + o.at.y * v[1], prev = mine[mine.length - 1];
      const stepV = [v[0] * (sh.w + 1), v[1] * (sh.h + 1)], stepU = [Math.abs(v[1]) * (sh.w + 1), Math.abs(v[0]) * (sh.h + 1)];
      const col = mine.filter(o => this.across(o.at.x, o.at.y) === this.across(prev.at.x, prev.at.y));
      const first = col.reduce((a, o) => along(o) < along(a) ? o : a), end = col.reduce((a, o) => along(o) > along(a) ? o : a);
      const spots = [];
      if (col.length < C.LAB_COLUMN) spots.push([end.at.x + stepV[0], end.at.y + stepV[1]]);
      spots.push([first.at.x + stepU[0], first.at.y + stepU[1]], [first.at.x - stepU[0], first.at.y - stepU[1]]);
      if (col.length >= C.LAB_COLUMN) spots.push([end.at.x + stepV[0], end.at.y + stepV[1]]);
      for (const [x, y] of spots) if (this.check(s, x, y).ok) { s.at = { x, y }; return true; }
      return false;
    }

    autoplace(s) {
      if (s.kind === 'lab' && this.placeLab(s)) return true;
      if (s.bp.carried && this.tailName && this.placeLine(s)) return true;
      const bp = s.bp, sh = s.shape, o = this.origin(s);
      const ox = round(o[0]), oy = round(o[1]);
      let cands;
      if (bp.power) {
        const pump = waterPart(sh), [wx, wy] = pump.water[pump.water.length - 1];
        cands = byDistance(this.shore(), ox, oy, wx, wy).sort(nearestFirst);
      } else if (bp.resource) {
        const tiles = this.ores()[0][bp.resource] || [], anchors = anchorsOf(sh);
        cands = [];
        for (const an of bp.partial ? anchors : anchors.slice(0, 1)) for (const c of byDistance(tiles, ox, oy, an[0], an[1])) cands.push(c);
        cands.sort(nearestFirst);
      } else cands = spiral().map(d => [ox + d[0] - Math.floor(sh.w / 2), oy + d[1] - Math.floor(sh.h / 2)]);
      if (bp.partial) {
        let best = null, tried = 0, count = 0;
        const seen = new Set();
        for (const c of cands) {
          const k = c[0] + ',' + c[1];
          if (seen.has(k)) continue;
          seen.add(k);
          count++;
          const r = this.check(s, c[0], c[1]);
          if (r.ok && (!best || r.placed > best.placed)) best = { x: c[0], y: c[1], placed: r.placed };
          if (r.ok) { tried++; if (tried > 400) break; }
          if (count > 6000) break;
        }
        if (best) { s.at = { x: best.x, y: best.y }; return true; }
        return false;
      }
      for (let i = 0; i < cands.length && i < 20000; i++) {
        const c = cands[i];
        if (this.check(s, c[0], c[1]).ok) { s.at = { x: c[0], y: c[1] }; return true; }
      }
      return false;
    }

    // Burner buildings on ore: on the patch nearest the origin, as near the landing as fits, next to the others.
    placeBurner(s) {
      const bp = s.bp, sh = s.shape, o = this.origin(s);
      const mates = this.cells.filter(m => m !== s && m.at && m.bp.resource === bp.resource && !m.bp.partial && overlaps(m, s)).map(centre);
      const dist = p => Math.sqrt((p.cx - o[0]) ** 2 + (p.cy - o[1]) ** 2);
      const list = this.ores()[1].filter(p => p.ore === bp.resource)
        .sort((a, b) => dist(a) - dist(b) || (a.x0 * 100000 + a.y0) - (b.x0 * 100000 + b.y0));
      for (const p of list) {
        let best = null;
        for (let X = p.x0 - sh.w; X <= p.x1; X++) {
          for (let Y = p.y0 - sh.h; Y <= p.y1; Y++) {
            const cx = X + sh.w / 2, cy = Y + sh.h / 2;
            let near;
            if (mates.length) {
              near = Infinity;
              for (const m of mates) near = Math.min(near, Math.sqrt((cx - m[0]) ** 2 + (cy - m[1]) ** 2));
            } else near = Math.abs(this.across(cx, cy) - this.across(p.cx, p.cy));
            const score = Math.sqrt((cx - this.landing[0]) ** 2 + (cy - this.landing[1]) ** 2) + 0.5 * near;
            if (!(best && score >= best.score) && this.check(s, X, Y).ok) best = { x: X, y: Y, score };
          }
        }
        if (best) { s.at = { x: best.x, y: best.y }; return true; }
      }
      return false;
    }

    // -------------------------------------------------------------- taking burners down
    replaceable(s) {
      return this.cells.filter(c => c.at && c.from < s.from && overlaps(c, s)
        && ((c.kind === 'burner' && c.bp.resource === s.bp.resource) || (c.kind === 'attached' && c.bp.shared === s.bp.resource)));
    }
    replace(s, cells) {
      s.over = cells;
      s.overWas = cut(cells, s.from);
    }
    unreplace(s) {
      if (!s.over) return;
      restore(s.over, s.overWas);
      s.over = s.overWas = null;
    }
    under(s, X, Y, skip, set) {
      const hit = [], seen = new Set();
      let burners = 0;
      const add = c => {
        if (!set.has(c) || seen.has(c)) return;
        seen.add(c);
        hit.push(c);
        burners += c.shape.burners;
        if (c.host) add(c.host);
      };
      const at = (x, y) => { const list = this.map.inside(x, y) && this.map.bld[this.map.key(x, y)]; if (list) for (const c of list) add(c); };
      for (const p of s.shape.parts) {
        if (skip.has(p.index)) continue;
        for (let x = X + p.x0; x <= X + p.x1; x++) for (let y = Y + p.y0; y <= Y + p.y1; y++) at(x, y);
      }
      for (const [kind, ahead] of [['out', 1], ['in', -1]]) for (const p of Object.values(s.shape.ports[kind])) at(X + p.x + DXY[p.d][0] * ahead, Y + p.y + DXY[p.d][1] * ahead);
      for (const c of this.cells) if (c.host && seen.has(c.host)) add(c);
      return [hit, burners];
    }

    // The across position of the furnace column a plate line comes from (through the assemblers that pass it on), or
    // that of the line's own start.
    lineRoot(n) { return this.rootAcross(n.o, n.item); }
    rootAcross(o, item) {
      let c = o;
      for (let hops = 0; c && hops < 40; hops++) {
        if (smelts(c)) { const e = c.shape.ports.out[item]; return e && c.at ? this.across(c.at.x + e.x, c.at.y + e.y) : null; }
        const m = this.nets.find(q => q.t === c && q.item === item);
        c = m && m.o;
      }
      return null;
    }
    // Belt weight of the plate heads of s (set at the spot being tried) that stand in the line of their furnace
    // column: within LINE_TOL tiles across. Zero when the rule is off.
    lineHit(s, ins) {
      if (!C.LINE_BONUS) return 0;
      let w = 0;
      for (const n of ins) {
        if (!/-plate$/.test(n.item)) continue;
        const hd = s.shape.ports.in[n.item], root = this.lineRoot(n);
        if (!hd || root === null) continue;
        if (Math.abs(this.across(s.at.x + hd.x, s.at.y + hd.y) - root) <= C.LINE_TOL) w += n.w;
      }
      return w;
    }

    // An iron column and a copper column stand as a pair when the copper plate's output is PAIR_GAP (+- PAIR_TOL)
    // tiles across on from the iron plate's: the heads of a consumer of both are that far apart. 1 when the furnace
    // block s (set at the spot being tried) makes such a pair with one that stands, else 0.
    pairHit(s) {
      if (!C.PAIR_BONUS || !smelts(s)) return 0;
      const mine = ['iron-plate', 'copper-plate'].find(i => s.shape.ports.out[i]);
      if (!mine) return 0;
      const other = mine === 'iron-plate' ? 'copper-plate' : 'iron-plate';
      const port = (c, item) => { const e = c.shape.ports.out[item]; return this.across(c.at.x + e.x, c.at.y + e.y); };
      for (const m of this.cells) {
        if (m === s || !m.at || !smelts(m) || !overlaps(m, s) || !m.shape.ports.out[other]) continue;
        const iron = mine === 'iron-plate' ? port(s, mine) : port(m, other), copper = mine === 'iron-plate' ? port(m, other) : port(s, mine);
        if (Math.abs(copper - iron - C.PAIR_GAP) <= C.PAIR_TOL) return 1;
      }
      return 0;
    }

    // Legal spots for cell s, best first.
    candidates(s, ins, mayReplace, replacing) {
      const bp = s.bp, sh = s.shape, out = [], seen = new Set(), was = s.at;
      const takeSpot = (x, y, inLine, before) => {
        const k = x + ',' + y;
        if (seen.has(k)) return;
        seen.add(k);
        s.at = { x, y };
        const r = this.check(s, x, y, inLine, undefined, before);
        if (!r.ok) return;
        // (a drill column: none of its drills left out for something standing there)
        if (bp.partial && r.blocked) return;
        let over = null, burners = 0;
        if (replacing) {
          [over, burners] = this.under(s, x, y, r.skip, replacing.set);
          if (!worth(r.placed, replacing.free, burners)) return;
        }
        const [cx, cy] = centre(s);
        let est = 0;
        for (const n of ins) est += this.estimate(n);
        let direct = 0;
        for (const n of ins) { const e = !n.gap && ends(n); if (e && e.direct) direct++; }
        const score = est + C.PULL * Math.sqrt((cx - this.landing[0]) ** 2 + (cy - this.landing[1]) ** 2) + (bp.partial ? -3 * r.placed : 0) + 1.5 * burners
          - C.LINE_BONUS * this.lineHit(s, ins) - C.PAIR_BONUS * this.pairHit(s) - C.DIRECT_BONUS * direct;
        out.push({ x, y, after: inLine, before, est, score, placed: r.placed, over, n: out.length + 1 });
      };
      if (bp.resource && !bp.power) {
        const o = this.origin(s);
        const ox = round(o[0]), oy = round(o[1]);
        const tiles = byDistance(this.ores()[0][bp.resource] || [], ox, oy, 0, 0).sort(nearestFirst);
        const anchors = anchorsOf(sh);
        let tried = 0;
        for (const an of bp.partial ? anchors : anchors.slice(0, 1)) {
          for (const t of tiles) {
            takeSpot(t[0] - an[0], t[1] - an[1], null);
            tried++;
            if (out.length >= C.CANDS * 3 || tried > C.COLUMN_TRIES) break;
          }
          if (out.length >= C.CANDS * 3 || tried > C.COLUMN_TRIES) break;
        }
      } else {
        // the spot (X, Y) as a head in line: the item of its head straight on its sender's end, ALL when every head of a
        // blueprint taking more than one is; and whether such a sender is built after it
        const at = (X, Y) => {
          let inLine = null, early = false, before = null;
          const joined = [];
          s.at = { x: X, y: Y };
          for (const n of ins) {
            const e = ends(n);
            if (e && e.direct && n.t === s) { inLine = n.item; early = early || n.o.from > s.from; joined.push(n.item); }
            if (e && e.direct && n.o === s) before = before ? before + '|' + n.item : n.item;
          }
          if (inLine && sh.takes.length > 1 && sh.takes.every(item => joined.some(o => o === item || samePort(sh, 'in', o, item)))) inLine = ALL;
          return [inLine, early, before];
        };
        // the spots where a head stands straight on its sender's end
        for (const n of ins) {
          const o = n.o, e = n.t === s && !n.gap && !n.tap && !n.join && o.at && o.shape.ports.out[n.item], hd = sh.ports.in[n.item];
          if (!(e && hd && e.d === hd.d)) continue;
          const X = o.at.x + e.x + DXY[e.d][0] - hd.x, Y = o.at.y + e.y + DXY[e.d][1] - hd.y;
          const [inLine, early, before] = at(X, Y);
          if (!early) takeSpot(X, Y, inLine, before);
        }
        // the spots where its ends run straight into the heads of a taker that stands (ground kept for later)
        for (const n of ins) {
          const tk = n.t, e = n.o === s && !n.tap && !n.join && tk.at && sh.ports.out[n.item], hd = tk.shape.ports.in[n.item];
          if (!(e && hd && e.d === hd.d)) continue;
          const X = tk.at.x + hd.x - DXY[e.d][0] - e.x, Y = tk.at.y + hd.y - DXY[e.d][1] - e.y;
          const [inLine, early, before] = at(X, Y);
          if (!early) takeSpot(X, Y, inLine, before);
        }
        // the head's goal tile about the ideal point: each in-net's start (ten tiles on after a drill column)
        let wx = 0, wy = 0, ws = 0;
        s.at = { x: 0, y: 0 };
        const outs = ins.some(n => n.o === s);
        for (const n of ins) {
          const e = ends(n);
          if (!e) continue;
          if (outs) {
            // (with lines from its ends: the corner each line would have it at, its end or head one tile off the other)
            const hd = sh.ports.in[n.item];
            const [px, py] = n.o === s ? [e.g[0] - e.s[0], e.g[1] - e.s[1]] : [e.s[0] - (hd.x - DXY[hd.d][0]), e.s[1] - (hd.y - DXY[hd.d][1])];
            wx += n.w * px; wy += n.w * py; ws += n.w;
            continue;
          }
          const gap = n.gap ? C.ORE_GAP : 1;
          wx += n.w * (e.s[0] + DXY[e.sd][0] * gap);
          wy += n.w * (e.s[1] + DXY[e.sd][1] * gap);
          ws += n.w;
        }
        const hd = ins.length ? sh.ports.in[ins[0].item] : null;
        let hx, hy;
        if (outs) { hx = 0; hy = 0; } else if (hd) { hx = hd.x - DXY[hd.d][0]; hy = hd.y - DXY[hd.d][1]; } else { hx = Math.floor(sh.w / 2); hy = Math.floor(sh.h / 2); }
        let cx, cy;
        if (ws > 0) { cx = round(wx / ws); cy = round(wy / ws); } else { const o = this.origin(s); cx = round(o[0]); cy = round(o[1]); }
        let tried = 0;
        for (const d of spiral()) {
          const X = cx + d[0] - hx, Y = cy + d[1] - hy;
          const [inLine, early, before] = at(X, Y);
          // (no head right at the end of a sender built after it: that end would have no room then)
          if (!early) takeSpot(X, Y, inLine, before);
          tried++;
          if (out.length >= C.CANDS || tried > C.SPOT_TRIES) break;
        }
      }
      // (furnace blocks on ore stand level, in one row, where one can: they are offered the spots at its height
      // about what feeds them)
      if (smelts(s) && this.turns === 0 && this.rowY !== null && !replacing) {
        const y = this.rowY;
        let sum = 0, weight = 0;
        for (const n of ins) {
          const e = n.o.at && n.o.shape.ports.out[n.item], hd = sh.ports.in[n.item];
          if (e && hd) { sum += n.w * (n.o.at.x + e.x - hd.x); weight += n.w; }
        }
        const from = weight ? Math.round(sum / weight) : out.length ? out[0].x : this.landing[0];
        for (let d = 0; d <= C.ROW_REACH; d++) for (const x of d ? [from - d, from + d] : [from]) takeSpot(x, y, null);
        // (the wall stands in the ground held for it: every spot of its row)
        const hold = this.hold;
        if (hold) for (let x = hold[0]; x <= hold[2] - sh.w + 1; x++) takeSpot(x, y, null);
        const inHold = c => !hold || (c.x >= hold[0] && c.x + sh.w - 1 <= hold[2]);
        // (and of those the ones against a block that stands there: one wall of furnaces, as a speedrunner has it)
        const level = out.filter(c => c.y === y && inHold(c)), every = level.slice();
        if (C.WALL) {
          const n = out.length, wall = new Set();
          for (const m of this.cells) if (m !== s && m.at && m.at.y === y && smelts(m) && overlaps(m, s)) {
            for (let g = C.WALL_GAP; g <= C.WALL_GAPS; g++) for (const x of [m.at.x + m.shape.w + g, m.at.x - sh.w - g]) { wall.add(x); takeSpot(x, y, null); }
          }
          level.push(...out.slice(n).filter(inHold));
          const flush = level.filter(c => wall.has(c.x));
          // (the ore may come up to WALL_MORE tiles further for it: a pair far off has a wall of its own)
          const least = list => list.reduce((v, c) => Math.min(v, c.score), Infinity);
          const load = ins.reduce((v, n) => v + n.w, 0);
          if (flush.length && least(flush) <= least(level) + C.WALL_MORE * load) { level.length = 0; level.push(...flush); }
        }
        if (level.length) { out.length = 0; out.push(...level); }
        // (the slot of its kind, Plan:wallSlot; `C.SLOTX[id] = x` from outside, tools/planner/slots.js, an experiment, goes first)
        const fx = C.SLOTX && C.SLOTX[s.id] !== undefined ? C.SLOTX[s.id] : C.SLOTS ? this.wallSlot(s, ins, y) : null;
        if (fx !== undefined && fx !== null) { const f = every.filter(c => c.x === fx); if (f.length) { out.length = 0; out.push(...f); } else if (C.SLOTDBG) { s.at = { x: fx, y }; console.log('slot', s.id, fx, JSON.stringify(this.check(s, fx, y, null, undefined, null)).slice(0, 300)); s.at = was; } }
      }
      s.at = was;
      out.sort((a, b) => a.score - b.score || a.n - b.n);
      if (mayReplace && this.replacing && bp.partial) {
        let free = 0;
        for (const c of out) free = Math.max(free, c.placed);
        const old = tight(s.shape.electric, free) ? this.replaceable(s) : [];
        if (old.length) {
          const till = cut(old, s.from);   // (as if they were gone)
          const over = this.candidates(s, ins, false, { set: new Set(old), free });
          restore(old, till);
          if (over.length) return over;
        }
      }
      return out;
    }

    settle(s, c, nets, keep, wide, first) {
      s.at = { x: c.x, y: c.y, after: c.after, before: c.before };
      if (c.over) this.replace(s, c.over);
      this.put(s);
      if (keep || s.openEnds) this.keepHeads(s, nets, keep);
      let sum = 0;
      this.lost = []; // (the second value of the mod's Plan:settle)
      for (const n of nets) {
        n.path = route(this.map, n, ends(n), Infinity, wide); put(this.map, n); n.shut = undefined; sum += routed(n);
        if (!n.path && this.lost.push(n) && first) break;
      }
      return sum;
    }
    tryAt(s, c, nets, keep, wide, first) {
      const sum = this.settle(s, c, nets, keep, wide, first);
      for (const n of nets) { take(this.map, n); n.path = null; n.shut = undefined; }
      this.take(s);
      if (c.over) this.unreplace(s);
      s.at = null;
      return sum;
    }
    // How many cells of s's stage after it stand one straight on the end of the one before from spot c of s.
    chainLinks(s, c) {
      if (c.over) return 0;
      s.at = { x: c.x, y: c.y, after: c.after, before: c.before };
      this.put(s);
      const placed = [s];
      let cur = s, links = 0;
      for (let depth = 0; depth < 8; depth++) {
        const nt = this.nextTaker(cur);
        if (!nt) break;
        const t = nt[0];
        if (t.kind !== 'net' || t.bp.partial) break;
        let X = null, Y = null;
        const joined = [];
        for (const item of t.shape.takes) {
          const e = cur.shape.ports.out[item], hd = t.shape.ports.in[item];
          if (!(e && hd && e.d === hd.d)) continue;
          const x = cur.at.x + e.x + DXY[e.d][0] - hd.x, y = cur.at.y + e.y + DXY[e.d][1] - hd.y;
          if (X === null) { X = x; Y = y; }
          if (x === X && y === Y) joined.push(item);
        }
        if (X === null) break;
        let inLine = joined[joined.length - 1];
        if (t.shape.takes.length > 1 && joined.length === t.shape.takes.length) inLine = ALL;
        if (!this.check(t, X, Y, inLine).ok) break;
        t.at = { x: X, y: Y, after: inLine };
        this.put(t);
        placed.push(t);
        links++;
        cur = t;
      }
      // (and the cells of the stage sending into one of those straight: ground kept for a block that feeds the chain)
      const chain = placed.slice();
      for (const u of this.cells) {
        if (u.at || u.key !== s.key || u.kind !== 'net' || u.bp.partial) continue;
        // (the spot with the most of its ends in line)
        let X = null, Y = null, items = [];
        const spots = new Map();
        for (const t of chain) for (const item of u.shape.sends) {
          const e = u.shape.ports.out[item], hd = has(t.shape.takes, item) && t.shape.ports.in[item];
          if (!(e && hd && e.d === hd.d)) continue;
          const x = t.at.x + hd.x - DXY[e.d][0] - e.x, y = t.at.y + hd.y - DXY[e.d][1] - e.y;
          const k = x + ',' + y;
          if (!spots.has(k)) spots.set(k, []);
          const list = spots.get(k);
          list.push(item);
          if (list.length > items.length) { X = x; Y = y; items = list; }
        }
        if (X === null) continue;
        const before = items.join('|');
        if (!this.check(u, X, Y, null, undefined, before).ok) continue;
        u.at = { x: X, y: Y, before };
        this.put(u);
        placed.push(u);
        links++;
      }
      for (let k = placed.length - 1; k >= 0; k--) { this.take(placed[k]); placed[k].at = null; }
      return links;
    }
    nextTaker(s) {
      for (let i = s.n; i < this.cells.length; i++) {
        const t = this.cells[i];
        if (t.key === s.key && !t.at) for (const item of t.shape.takes) if (has(s.shape.sends, item)) return [t, item];
      }
      return null;
    }

    // -------------------------------------------------------------- carrying on a power row
    turn(s, orient) {
      const bp = this.library(s.name, orient);
      s.bp = bp; s.shape = this.shapeOf(bp); s.orient = orient;
    }
    toTail(s, orient) {
      const bp = this.library(s.tailName, orient);
      s.bp = bp; s.shape = this.shapeOf(bp); s.orient = orient; s.tail = true;
    }
    // The landing and the nearest patch of each ore, in the middle.
    middle() {
      if (this.mid) return this.mid;
      const [lx, ly] = this.landing, near = {};
      for (const p of this.ores()[1]) {
        const d = (p.cx - lx) ** 2 + (p.cy - ly) ** 2;
        if (!near[p.ore] || d < near[p.ore].d) near[p.ore] = { d, x: p.cx, y: p.cy };
      }
      let x = lx, y = ly, n = 1;
      for (const ore of ['coal', 'copper-ore', 'iron-ore', 'stone']) if (near[ore]) { x += near[ore].x; y += near[ore].y; n++; }
      this.mid = [x / n, y / n];
      return this.mid;
    }
    lineEnd(s, X, Y) {
      const tail = this.library(this.tailName, s.orient);
      const anchor = tail && tail.anchors && tail.anchors[0];
      if (!anchor) return null;
      const [back, own] = tailStep(tail);
      let far = null, n = 0;
      for (const b of s.bp.buildings) {
        if (b.type !== anchor.type) continue;
        n++;
        const x = X + b.x, y = Y + b.y;
        if (!far || x * back[0] + y * back[1] < far[0] * back[0] + far[1] * back[1]) far = [x, y];
      }
      if (!far) return null;
      const more = { bp: tail, shape: this.shapeOf(tail), from: s.from, till: s.till };
      while (n + own <= C.ROW_BOILERS) {
        const x = Math.floor(far[0] - anchor.x + 0.5), y = Math.floor(far[1] - anchor.y + 0.5);
        if (!this.check(more, x, y).ok) return null;
        n += own;
        far = [far[0] - back[0] * own, far[1] - back[1] * own];
      }
      return far;
    }
    placeLine(s) {
      const o = this.origin(s);
      const ox = round(o[0]), oy = round(o[1]);
      const [mx, my] = this.middle();
      const was = [s.bp, s.shape, s.orient];
      let away = null, any = null;
      for (const mirror of [false, true]) for (let t = 0; t < 4; t++) {
        const orient = { turns: (this.turns + t) % 4, mirror };
        this.turn(s, orient);
        const pump = waterPart(s.shape), [wx, wy] = pump.water[pump.water.length - 1];
        const cands = byDistance(this.shore(), ox, oy, wx, wy).sort(nearestFirst);
        for (const c of cands) {
          if (away && c[2] >= away.d) break;
          if (!this.check(s, c[0], c[1]).ok) continue;
          const e = this.lineEnd(s, c[0], c[1]);
          if (!e) continue;
          if (!any || c[2] < any.d) any = { x: c[0], y: c[1], d: c[2], orient };
          const px = c[0] + pump.x0 + 0.5, py = c[1] + pump.y0 + 0.5;
          if ((e[0] - px) * (px - mx) + (e[1] - py) * (py - my) > 0) { away = { x: c[0], y: c[1], d: c[2], orient }; break; }
        }
      }
      const best = away || any;
      if (!best) { [s.bp, s.shape, s.orient] = was; return false; }
      this.turn(s, best.orient);
      s.at = { x: best.x, y: best.y };
      return true;
    }
    append(s) {
      if (!s.tailName) return false;
      const boilers = new Set(), list = [];
      const at = (x, y) => Math.floor(x * 2 + 0.5) + ',' + Math.floor(y * 2 + 0.5);
      for (const h of this.cells) {
        if (!(h !== s && h.at && h.kind === 'power' && h.from <= s.from && overlaps(h, s))) continue;
        for (const b of h.bp.buildings) {
          if (b.type !== 'boiler') continue;
          const x = h.at.x + b.x, y = h.at.y + b.y;
          boilers.add(at(x, y));
          list.push([x, y, b.type, b.direction || 0, h.orient]);
        }
      }
      const was = [s.bp, s.shape, s.orient];
      for (const [bx, by, type, dir, orient] of list) {
        // (the tail turned as the row it carries on)
        const tail = this.library(s.tailName, orient);
        const anchor = tail && tail.anchors && tail.anchors[0];
        if (!(anchor && anchor.type === type && (anchor.direction || 0) === dir)) continue;
        const [back, own] = tailStep(tail);
        let length = 0;
        for (let x = bx, y = by; boilers.has(at(x, y)); x += back[0], y += back[1]) length++;
        if (length + own > C.ROW_BOILERS) continue;
        this.toTail(s, orient);
        const X = Math.floor(bx - anchor.x + 0.5), Y = Math.floor(by - anchor.y + 0.5);
        if (this.check(s, X, Y).ok) { s.at = { x: X, y: Y }; return true; }
        [s.bp, s.shape, s.orient] = was;
        s.tail = false;
      }
      return false;
    }

    feedsPower(s) {
      return s.shape.sends.some(item => this.cells.some(t => t.kind === 'power' && overlaps(t, s) && t.shape.ports.in[item]));
    }
    // A placed cell of ground kept for later (a stage's `reserve`) with a head of `item` no line comes to yet, or null.
    keptWaiting(s, item) {
      for (const t of this.cells) {
        if (!(t.kept && t !== s && t.at && overlaps(t, s) && t.shape.ports.in[item] && fillsHead(s.shape, t.shape, item))) continue;
        if (!this.nets.some(n => n.t === t && (n.item === item || samePort(t.shape, 'in', n.item, item)))) return t;
      }
      return null;
    }
    headWaiting(s, item) {
      for (let pass = 1; pass <= 2; pass++) {
        for (const t of this.cells) {
          const kind = pass === 1 ? t.kind === 'power' && t.from <= s.from : t.kind !== 'power' && item === 'coal';
          if (!(kind && t !== s && t.at && overlaps(t, s) && t.shape.ports.in[item])) continue;
          if (!this.nets.some(n => n.t === t && n.item === item && n.o !== s)) return t;
        }
      }
      return null;
    }
    // -------------------------------------------------------------- the coal bus
    // The straight tiles of the coal belts laid, where a belt may be split off or come in: [{x, y, d, n}].
    straights() {
      const used = new Set();
      for (const n of this.nets) for (const j of [n.tap, n.join]) if (j) used.add(j.x + ',' + j.y);
      const out = [];
      for (const n of this.nets) if (n.item === 'coal' && n.path) {
        const t = n.path.tiles;
        for (let i = 1; i + 1 < t.length; i++) {
          const [x, y, d, kind] = t[i];
          if (kind === 'b' && t[i - 1][2] === d && !used.has(x + ',' + y)) out.push({ x, y, d, n });
        }
      }
      return out;
    }
    // Coal net `n` laid from or to the first of `spots` that gives the shortest belt under `cap`: each spot is
    // {low (a lower bound), set() (the net's tap or join put on it)}. {cost, n, path, tap, join} or null.
    shortest(spots, cap) {
      spots.sort((a, b) => a.low - b.low);
      let best = null, tried = 0;
      for (const f of spots) {
        const under = best ? best.cost : cap;
        if (f.low >= under || tried >= C.BUS_TRIES) break;
        const net = f.set();
        if (!net) continue;
        tried++;
        // (the splitter's other half is a tile nothing may be laid through, the branch included)
        const half = { from: net.from, till: net.till, path: { tiles: [], ugAt: new Set() } };
        if (net.tap) this.map.add(this.map.use, net.tap.sx, net.tap.sy, half);
        const path = route(this.map, net, ends(net), Infinity);
        if (net.tap) this.map.remove(this.map.use, net.tap.sx, net.tap.sy, m => m === half);
        if (!path || path.tiles.some(([x, y]) => this.map.others(net, this.map.key(x, y)) > 0)) continue;
        const cost = path.tiles.length + R.UG_PEN * path.ug + (net.tap ? 1 : 0);
        if (cost < under) best = { cost, net, path };
      }
      return best;
    }
    free(n, x, y) { return !this.map.closed(n, x, y) && !this.map.others(n, this.map.key(x, y)); }
    // The cheapest way coal gets to the head of `t`: from the free end of a block it passes through, or off a
    // splitter on a straight tile of what is laid, fed by the column `first`.
    busJoin(first, t, cap) {
      const head = t.shape.ports.in.coal, spots = [];
      const gx = t.at.x + head.x, gy = t.at.y + head.y;
      const far = (x, y) => Math.abs(x - gx) + Math.abs(y - gy);
      const fed = new Set(), used = new Set();
      for (const n of this.nets) if (n.item === 'coal' && n.path) { fed.add(n.t.id); if (!n.tap) used.add(n.o.id); }
      for (const o of this.cells) {
        const e = o !== t && o.at && !used.has(o.id) && fed.has(o.id) && o.shape.ports.in.coal && o.shape.ports.out.coal;
        if (!e || !overlaps(o, t)) continue;
        spots.push({ low: far(o.at.x + e.x, o.at.y + e.y), set: () => this.net(o, t, 'coal', C.COAL_W) });
      }
      for (const q of this.straights()) {
        for (const side of [1, 3]) {
          const sx = q.x + DXY[(q.d + side) % 4][0], sy = q.y + DXY[(q.d + side) % 4][1];
          const ax = sx + DXY[q.d][0], ay = sy + DXY[q.d][1];
          spots.push({
            low: far(ax, ay) + 1,
            set: () => {
              const n = this.net(first, t, 'coal', C.COAL_W);
              // (no splitter before logistics)
              if (!n.ug || !this.free(n, sx, sy) || !this.free(n, ax, ay)) return null;
              n.tap = { x: q.x, y: q.y, d: q.d, sx, sy, on: q.n.id };
              return n;
            },
          });
        }
      }
      return this.shortest(spots, cap);
    }
    // Another column's belt into the side of what is laid.
    busMerge(column, t, cap) {
      const out = column.shape.ports.out.coal, spots = [];
      const x = column.at.x + out.x, y = column.at.y + out.y;
      for (const q of this.straights()) {
        for (const side of [1, 3]) {
          const gx = q.x + DXY[(q.d + side) % 4][0], gy = q.y + DXY[(q.d + side) % 4][1];
          spots.push({
            low: Math.abs(x - gx) + Math.abs(y - gy),
            set: () => {
              const n = this.net(column, t, 'coal', C.COAL_W);
              if (!this.free(n, gx, gy)) return null;
              n.join = { x: q.x, y: q.y, d: (q.d + side + 2) % 4, on: q.n.id };
              return n;
            },
          });
        }
      }
      return this.shortest(spots, cap);
    }
    lay(n, path) {
      n.path = path;
      put(this.map, n);
      this.nets.push(n);
    }
    // The coal as one bus: once everything stands and is routed, the coal belts are laid again as one tree, in the
    // order of building, so what a branch is split off stands by then. The first column's belt goes to the head
    // nearest it; then the cheapest first, each head is joined to what is laid (busJoin) and each other column
    // comes into its side (busMerge). One with no way is left to the bot (ConnectBelts: the nearest free end).
    layBus() {
      // (a head's belt weighs what it weighed: the boilers' what the column mines)
      const weight = new Map();
      for (const n of this.nets) if (n.item === 'coal') { take(this.map, n); weight.set(n.t, n.w); }
      this.nets = this.nets.filter(n => n.item !== 'coal');
      const port = (c, kind) => c.at && c.shape.ports[kind].coal;
      const order = (a, b) => a.from - b.from || a.n - b.n;
      const columns = this.cells.filter(c => port(c, 'out') && !c.shape.ports.in.coal).sort(order);
      const first = columns[0];
      if (!first) return;
      let heads = this.cells.filter(c => port(c, 'in') && overlaps(c, first)).sort(order);
      let more = columns.slice(1);
      const when = t => Math.max(t.from, first.from);
      let trunk = false;
      while (heads.length || more.length) {
        const now = Math.min(...heads.map(when), ...more.map(c => c.from));
        const ready = heads.filter(t => when(t) === now), joining = more.filter(c => c.from === now);
        let best = null;
        if (!trunk) {
          for (const t of ready) {
            const n = this.net(first, t, 'coal', C.COAL_W), e = ends(n);
            const path = e && route(this.map, n, e, Infinity);
            if (!path || path.tiles.length < 3 || path.tiles.some(([x, y]) => this.map.others(n, this.map.key(x, y)) > 0)) continue;
            if (!best || path.tiles.length < best.cost) best = { cost: path.tiles.length, net: n, path, t };
          }
          if (best) trunk = true;
        } else {
          for (const t of ready) {
            const found = this.busJoin(first, t, best ? best.cost : Infinity);
            if (found) best = { ...found, t };
          }
          for (const c of joining) {
            const found = this.busMerge(c, this.nets.find(n => n.item === 'coal').t, best ? best.cost : Infinity);
            if (found) best = { ...found, column: c };
          }
        }
        if (!best) {
          // (none of these can be joined: left to the bot)
          heads = heads.filter(t => !ready.includes(t));
          more = more.filter(c => !joining.includes(c));
          continue;
        }
        if (best.t) best.net.w = weight.get(best.t) || best.net.w;
        this.lay(best.net, best.path);
        if (best.column) more = more.filter(c => c !== best.column);
        else heads = heads.filter(t => t !== best.t);
      }
    }

    chainCoal() {
      const fed = new Set(), used = new Set();
      for (const n of this.nets) if (n.item === 'coal') { fed.add(n.t.id); used.add(n.o.id); }
      for (;;) {
        let from = null, to = null, best = null;
        for (const t of this.cells) {
          const head = t.at && t.kind !== 'power' && t.shape.ports.in.coal;
          if (!head || fed.has(t.id)) continue;
          for (const o of this.cells) {
            const e = o !== t && o.at && !used.has(o.id) && overlaps(o, t) && o.shape.ports.out.coal;
            if (!e || !(fed.has(o.id) || !o.shape.ports.in.coal)) continue;
            const d = Math.abs(o.at.x + e.x - t.at.x - head.x) + Math.abs(o.at.y + e.y - t.at.y - head.y);
            if (best === null || d < best) { from = o; to = t; best = d; }
          }
        }
        if (!from) return;
        this.nets.push(this.net(from, to, 'coal', C.COAL_W));
        fed.add(to.id);
        used.add(from.id);
      }
    }
    feed(s) {
      for (const item of s.shape.takes) {
        const p = this.pickSender(s, item);
        if (!p) continue;
        const n = this.net(p.o, s, item, Math.max(0.5, Math.min(RATE.belt, p.f)));
        n.path = route(this.map, n, ends(n), Infinity);
        put(this.map, n);
        this.nets.push(n);
      }
    }

    place(s) {
      const bp = s.bp;
      if (s.tailName && this.append(s)) { this.put(s); return true; }
      if ((!s.shape.takes.length && !s.shape.sends.length) || bp.power) {
        // burner buildings near the landing, power where the bot would put it
        if (!((s.kind === 'burner' && this.placeBurner(s)) || this.autoplace(s))) return false;
        this.put(s);
        if (bp.power) this.feed(s);
        return true;
      }
      const ins = [];
      // (a consumer of both plates takes the copper first, and the iron from the column that makes a pair with it)
      const order = C.PAIR_PICK && s.shape.takes.includes('copper-plate') && s.shape.takes.includes('iron-plate')
        ? ['copper-plate', ...s.shape.takes.filter(i => i !== 'copper-plate')] : s.shape.takes;
      let copperAt = null;
      for (const item of order) {
        const want = item === 'iron-plate' && copperAt !== null ? copperAt - C.PAIR_GAP : undefined;
        const p = item !== 'coal' && this.pickSender(s, item, want);   // (coal: chainCoal)
        if (p && item === 'copper-plate') copperAt = this.rootAcross(p.o, item);
        if (!p) continue;
        // (an item that rides the other lane of a line already planned to this head has that line)
        const twin = ins.some(n => n.o === p.o && samePort(p.o.shape, 'out', n.item, item) && samePort(s.shape, 'in', n.item, item));
        if (!twin) ins.push(this.net(p.o, s, item, Math.max(0.5, Math.min(RATE.belt, p.f))));
      }
      // (one fed by a blueprint of its own has no use without it: not placed)
      // (the nets stay in the order of the blueprint's `takes`: it decides the order they are laid in)
      if (order !== s.shape.takes) ins.sort((a, b) => s.shape.takes.indexOf(a.item) - s.shape.takes.indexOf(b.item));
      if (bp.fed_by && !ins.length) return false;
      // (and the lines from its ends to the heads of ground kept for later that wait for what it sends)
      for (const item of s.shape.sends) {
        const t = item !== 'coal' && this.keptWaiting(s, item);
        // (an item on the other lane of a line already planned to that head has that line)
        if (t && !ins.some(n => n.o === s && n.t === t && samePort(s.shape, 'out', n.item, item) && samePort(t.shape, 'in', n.item, item))) ins.push(this.net(s, t, item, Math.max(0.5, Math.min(RATE.belt, t.shape.wants[item] || 1))));
      }
      // (and the lines from its ends to heads that stand: a column's coal to a power row)
      for (const item of bp.partial ? s.shape.sends : []) {
        const t = this.headWaiting(s, item);
        // (the furnaces burn little: their line weighs the least)
        if (t) ins.push(this.net(s, t, item, t.kind === 'power' ? Math.max(0.5, Math.min(RATE.belt, RATE.ed * s.shape.electric)) : C.COAL_W));
      }
      let cands = this.candidates(s, ins, true);
      if (!cands.length) {
        // nowhere about its senders: where the bot would put it, its nets kept
        if (!this.autoplace(s)) return false;
        cands = [{ x: s.at.x, y: s.at.y, score: 0, est: 0, placed: 0 }];
        s.at = null;
      }
      const late = !!this.stages[s.from].on_top;
      if (late && this.otherSenders(s, ins, cands)) { const c = this.candidates(s, ins, true); if (c.length) cands = c; }
      // (the first of blocks its stage builds one on the end of the other: a spot counts as many of them as fit there in line)
      // (one fed by a block of its stage already placed is not the first: it goes on the end of that one)
      const first = !ins.some(n => n.t === s && n.o.key === s.key && n.o.at);
      if (C.CHAIN_BONUS > 0 && first && s.kind === 'net' && cands.length > 1 && this.nextTaker(s)) {
        for (const c of cands) c.score -= C.CHAIN_BONUS * this.chainLinks(s, c);
        cands.sort((a, b) => a.score - b.score || a.n - b.n);
      }
      let top = cands.slice(0, Math.max(C.TOP, C.LOOK));
      const taker = bp.partial ? this.nextTaker(s) : null;
      if (taker) {
        // a drill column with its taker after it: the taker's best spot counts too
        const [t, item] = taker;
        const looked = top.slice(0, C.LOOK).map((c, i) => {
          s.at = { x: c.x, y: c.y };
          if (c.over) this.replace(s, c.over);
          this.put(s);
          const n = this.net(s, t, item, Math.min(RATE.belt, RATE.ed * c.placed));
          const tc = this.candidates(t, [n]);
          this.take(s);
          if (c.over) this.unreplace(s);
          s.at = null;
          return { x: c.x, y: c.y, after: c.after, before: c.before, est: c.est, placed: c.placed, over: c.over, n: i + 1, score: c.score + (tc.length ? tc[0].score : C.FAIL * 10) };
        });
        looked.sort((a, b) => a.score - b.score || a.n - b.n);
        top = looked;
      }
      top = top.slice(0, C.TOP);
      let best = top[0], keep, wide;
      if (ins.length && top.length > 1) {
        // (a late block's own belts first leave the tile past each of its ends free, for the next late block; else as without)
        const was = [...ins];
        for (const ends of late ? [true, false] : [false]) {
          s.openEnds = ends;
          ins.splice(0, ins.length, ...was);
          let bc = Infinity, open = false;
          for (const c of top) {
            const v = this.tryAt(s, c, ins) + c.score - c.est;
            if (v < bc) { bc = v; best = c; open = !this.lost.length; }
          }
          if (late && !open) [best, keep, wide, open] = this.openSpot(s, ins, cands, best);
          if (open) break;
        }
      }
      this.settle(s, best, ins, keep, wide);
      s.openEnds = undefined;
      for (const n of ins) this.nets.push(n);
      return true;
    }

    // (floorplan.lua: Plan:other_senders) A late block's sender whose end no line gets away from, in the wide window too, to none of
    // the cheapest spots: the next free one that has a way, if any. Whether any was changed.
    otherSenders(s, ins, cands) {
      let changed = false;
      ins.forEach((n, i) => {
        if (n.t !== s || s.shape.takes.some(item => item !== n.item && samePort(s.shape, 'in', n.item, item))) return;
        const but = new Set();
        let m = n;
        while (m && !cands.slice(0, C.TOP).some(c => { this.tryAt(s, c, [m], false, R.WIDE); return !this.lost.length; })) {
          but.add(m.o);
          const p = this.pickSender(s, n.item, undefined, but);
          m = p && this.net(p.o, s, n.item, Math.max(0.5, Math.min(RATE.belt, p.f)));
        }
        if (m && m !== n) { ins[i] = m; changed = true; }
      });
      return changed;
    }

    // (floorplan.lua: Plan:open_spot) On a finished base no belt makes way later: with none of the first C.TOP spots letting
    // every line through, the first spot past them that does; with no such spot, all of them again with the lines that had no way
    // from the best one laid first. Then the same with each line kept off the tiles before the block's other heads
    // (keepHeads), then in the wider window of layWide too, last in one wider still (R.FAR). [the spot, whether the heads are kept, the window to lay it in]
    cutOff(s, ins, cands, wide) {
      const off = [];
      for (const n of ins) {
        const heads = [];
        let from = null, box = [Infinity, Infinity, -Infinity, -Infinity];
        if (n.t === s) cands.forEach((c, j) => {
          s.at = c;
          const e = ends(n);
          if (!e || e.direct || c.over) return;
          const w = routeWindow(this.map, e, wide);
          box = box.map((v, i) => i < 2 ? Math.min(v, w[i]) : Math.max(v, w[i]));
          heads[j] = e.g; from = e;
        });
        s.at = null;
        const reached = from && reach(this.map, n, from, box);
        heads.forEach(([x, y], j) => { off[j] = off[j] || !reached(x, y); });
      }
      return off;
    }
    openSpot(s, ins, cands, best) {
      const was = [...ins];
      let off;
      for (const [keep, wide] of [[false], [true], [true, R.WIDE], [true, R.FAR]]) {
        if (!keep || wide) off = this.cutOff(s, was, cands, wide);
        const dead = [...off]; // the spots where a belt laid before all the others had no way: it has none in any order
        ins.splice(0, ins.length, ...was);
        for (let round = 0; round < ins.length; round++) {
          if (round) {
            this.tryAt(s, best, ins, keep, wide);
            const lost = this.lost;
            ins.sort((p, q) => lost.includes(q) - lost.includes(p));
          }
          for (let i = round || keep ? 0 : C.TOP; i < cands.length; i++) {
            if (dead[i]) continue;
            this.tryAt(s, cands[i], ins, keep, wide, true);
            if (!this.lost.length) return [cands[i], keep, wide, true];
            dead[i] = this.lost[0] === ins[0];
          }
        }
      }
      return [best];
    }

    // (floorplan.lua: Plan:keep_heads) The tile before each head and end of cell s that a line of `nets` is for, closed to the others (`keep`),
    // and the one past each of its ends, closed to those the end is not for (`s.openEnds`)
    keepHeads(s, nets, keep) {
      const tile = n => { const e = ends(n); return e && !e.direct ? this.map.key(...(n.t === s ? e.g : e.s)) : null; };
      const at = nets.map(tile), shut = keep ? [...at] : [];
      if (s.openEnds) for (const item of s.shape.sends) { const e = s.shape.ports.out[item]; if (e) shut.push(this.map.key(s.at.x + e.x + DXY[e.d][0], s.at.y + e.y + DXY[e.d][1])); }
      nets.forEach((n, i) => { n.shut = new Set(shut.filter(k => k !== null && k !== at[i])); });
    }

    // What whole plans are compared by, in a fixed order (user, 2026-12-18): first the nets with no way, then the belts.
    total() { return this.nets.reduce((a, n) => a + routed(n) + (n.path ? 0 : C.NO_WAY), 0); }

    improve() {
      let bestCost = this.total(), bestAt = snapshot(this.cells), moves = 0;
      for (let r = 0; r < C.ROUNDS; r++) {
        const T = C.T0 * (1 - r / C.ROUNDS);
        const cost = new Map();
        for (const n of this.nets) {
          const d = routed(n) - this.estimate(n);
          for (const c of [n.o, n.t]) cost.set(c, (cost.get(c) || 0) + d);
        }
        // (a column that had burners taken down stays; a power row where its water and its line put it)
        // (a cell in line with a sender or a taker stays: moved, the blocks joined end to head would come apart)
        const joined = new Set();
        if (C.DIRECT_BONUS > 0) for (const n of this.nets) { const e = ends(n); if (e && e.direct) { joined.add(n.o); joined.add(n.t); } }
        const worst = [...cost.keys()].filter(c => cost.get(c) > 1 && c.at && !c.over && c.kind !== 'power' && !joined.has(c))
          .sort((a, b) => cost.get(b) - cost.get(a) || a.n - b.n);
        for (const s of worst.slice(0, C.WORST)) {
          const mine = this.nets.filter(n => n.o === s || n.t === s);
          const now = mine.reduce((a, n) => a + routed(n), 0);
          const here = { x: s.at.x, y: s.at.y, after: s.at.after, before: s.at.before };
          for (const n of mine) take(this.map, n);
          this.take(s);
          s.at = null;
          const cands = this.candidates(s, mine);
          let best = here, bc = Infinity;
          for (const c of cands.slice(0, C.TOP)) {
            const v = this.tryAt(s, c, mine);
            if (v < bc) { bc = v; best = c; }
          }
          if (!(bc < now || (bc < Infinity && this.random() < Math.exp(-(bc - now) / Math.max(T, 1e-6))))) best = here;
          else if (best !== here) moves++;
          this.settle(s, best, mine);
        }
        this.routeAll();
        const t = this.total();
        if (t < bestCost) { bestCost = t; bestAt = snapshot(this.cells); }
      }
      return { moves, bestAt, bestCost };
    }

    // The blocks fed by one that only passes an item on, while a block that makes it has its end free (pickSender with `made`):
    // each is put anew by its makers, last of all and alone, and only where every line of it has a way; else it stays.
    reseat() {
      for (const s of this.cells) {
        if (!s.at || s.kind !== 'net' || s.over) continue;
        const mine = this.nets.filter(n => n.o === s || n.t === s);
        if (mine.some(n => n.join || n.tap)) continue;
        // (its heads free while the senders are picked)
        const others = this.nets, next = [];
        this.nets = others.filter(n => n.t !== s);
        this.reseating = true;
        for (const n of mine) {
          const p = n.t === s && has(n.o.shape.takes, n.item) ? this.pickSender(s, n.item) : null;
          const better = p && p.made && !p.late && p.f >= this.sends(n.o, n.item);
          next.push(better ? this.net(p.o, s, n.item, n.w) : n);
        }
        this.reseating = false;
        this.nets = others;
        if (next.every((n, i) => n === mine[i])) continue;
        const here = { x: s.at.x, y: s.at.y, after: s.at.after, before: s.at.before }, paths = mine.map(n => n.path);
        for (const n of mine) take(this.map, n);
        this.take(s);
        s.at = null;
        let best = null, bc = Infinity;
        // (past the first C.TOP spots the first one that does)
        for (const [i, c] of this.candidates(s, next).entries()) {
          if (i >= C.TOP && best) break;
          const v = this.tryAt(s, c, next);
          if (!this.lost.length && v < bc) { bc = v; best = c; }
        }
        if (best) {
          this.settle(s, best, next);
          this.nets = others.map(n => mine.includes(n) ? next[mine.indexOf(n)] : n);
        } else {
          // (back as it was, its belts on the very tiles they had)
          s.at = here;
          this.put(s);
          mine.forEach((n, i) => { n.path = paths[i]; put(this.map, n); });
        }
      }
    }

    // (floorplan.lua: Plan:lay_wide) The nets left with no way, the heaviest first, looked for once more in a wider window.
    layWide() {
      for (const n of this.nets.filter(n => !n.path).sort(heaviestFirst)) {
        n.path = route(this.map, n, ends(n), Infinity, R.WIDE);
        put(this.map, n);
      }
    }

    // (floorplan.lua: Plan:turn_ends) The last belt of an end no line goes on from, turned aside where it would run into a
    // laid belt that carries something else: c.turned [{index, d}]. The tile it then points at is empty and held.
    turnEnds() {
      const map = this.map;
      for (const c of this.cells) {
        c.turned = null;
        if (!c.at || c.reserve || c.bp.power) continue;
        for (const item of c.shape.sends) {
          const p = c.shape.ports.out[item];
          if (!p || this.nets.some(n => n.o === c && !n.tap && samePort(c.shape, 'out', n.item, item))) continue;
          const i = c.shape.parts.findIndex(q => q.kind === 'transport-belt' && !q.kept && q.x0 === p.x && q.y0 === p.y);
          const x = c.at.x + p.x, y = c.at.y + p.y, ax = x + DXY[p.d][0], ay = y + DXY[p.d][1];
          if (i < 0 || (c.turned || []).some(e => e.index === i) || !map.inside(ax, ay)) continue;
          const mine = c.shape.sends.filter(o => samePort(c.shape, 'out', o, item));
          const into = (map.use[map.key(ax, ay)] || []).some(n => {
            const t = overlaps(n, c) && n.path && n.path.tiles.find(t => t[0] === ax && t[1] === ay);
            return t && t[2] !== (p.d + 2) % 4 && mine.some(o => o !== n.item && !samePort(n.o.shape, 'out', n.item, o));
          });
          if (!into) continue;
          for (const d of [(p.d + 1) % 4, (p.d + 3) % 4]) {
            const bx = x + DXY[d][0], by = y + DXY[d][1], k = map.inside(bx, by) && map.key(bx, by);
            if (k === false || map.water[k] || map.blocked[k]) continue;
            if ([map.bld, map.use].some(l => (l[k] || []).some(o => overlaps(o, c))) || (map.prt[k] || []).some(q => overlaps(q.cell, c))) continue;
            (c.turned || (c.turned = [])).push({ index: i, d });
            map.add(map.prt, bx, by, { cell: c, item, out: true });
            c.own.push([bx, by]);
            c.prtKeys.push([bx, by]);
            break;
          }
        }
      }
    }

    // Each cell's head in line (and its `before`) as the plan stands now.
    inLineNow() {
      for (const c of this.cells) {
        if (!c.at || c.at.after === ALL) continue;
        const joined = [];
        let last = null, before = null;
        for (const n of this.nets) {
          const e = !n.join && !n.tap && ends(n);
          if (e && e.direct && n.t === c) { joined.push(n.item); last = n.item; }
          if (e && e.direct && n.o === c) before = before ? before + '|' + n.item : n.item;
        }
        let after = last;
        if (last && c.shape.takes.length > 1 && c.shape.takes.every(item => joined.some(o => o === item || samePort(c.shape, 'in', o, item)))) after = ALL;
        if ((after || null) !== (c.at.after || null) || (before || null) !== (c.at.before || null)) {
          // (its own belts lie by now, on the tiles behind its heads and ahead of its ends: lifted, or they fail its check)
          const mine = this.nets.filter(n => n.o === c || n.t === c);
          for (const n of mine) take(this.map, n);
          this.take(c);
          c.at.after = after; c.at.before = before;
          this.put(c);
          for (const n of mine) put(this.map, n);
        }
      }
    }
    routeAll() { return routeAll(this.map, this.nets, ends); }
    relay() {
      this.map.clear();
      for (const c of this.cells) {
        c.own = null;
        if (c.at) this.put(c);
      }
      for (const n of this.nets) n.path = null;
      return this.routeAll();
    }
    unplace(s) {
      const kept = [];
      for (const n of this.nets) if (n.o === s || n.t === s) take(this.map, n); else kept.push(n);
      this.nets = kept;
      this.take(s);
      this.unreplace(s);
      s.at = null;
    }

    attach(c, host) {
      if (!(host.at && host.bp.resource === c.bp.shared && overlaps(host, c))) return false;
      const hostHas = (type, x, y) => host.bp.buildings.some(b => b.type === type && Math.abs(host.at.x + b.x - x) < 0.1 && Math.abs(host.at.y + b.y - y) < 0.1);
      const bp = c.bp, shape = c.shape;
      for (let k = 0; k < c.layouts.length; k++) {
        const layout = c.layouts[k];
        const anchor = layout.shared_buildings && layout.shared_buildings[0];
        for (const b of anchor ? host.bp.buildings : []) {
          if (b.type !== anchor.type) continue;
          const X = Math.floor(host.at.x + b.x - anchor.x + 0.5), Y = Math.floor(host.at.y + b.y - anchor.y + 0.5);
          if (!layout.shared_buildings.every(sb => hostHas(sb.type, X + sb.x, Y + sb.y))) continue;
          c.bp = layout; c.shape = this.shapeOf(layout); c.at = { x: X, y: Y };
          if (this.check(c, X, Y).ok) {
            c.layout = k; c.host = host;
            this.put(c);
            return true;
          }
          c.at = null;
        }
      }
      c.bp = bp; c.shape = shape;
      return false;
    }

    // The height of the furnace row: a first placing of the same plan, not routed together nor improved, and the
    // middle one of its furnace blocks (a first block alone may stand far off by its ore).
    scout() {
      const p = new Plan(this.o);
      p.scouting = true;
      const y = p.placeAll();
      this.map.clear();
      return y;
    }
    // The ground held for the furnace wall (util/floorplan.lua Plan:wall_rect), found before anything is placed: the free
    // rectangle of `lines` furnace lines side by side and the tallest furnace block deep, no ore within C.HOLD_ORE tiles,
    // no water within C.HOLD_WATER, no rock, a ring of 2 tiles round it on the map, the one nearest the iron and copper
    // the wall smelts. [x0, y0, x1, y1] or null.
    wallRect(lines) {
      const map = this.map;
      let depth = 0;
      for (const c of this.cells) if (smelts(c)) depth = Math.max(depth, c.shape.h);
      const w = lines * C.HOLD_LINE_W, W = map.w, H = map.h;
      if (!depth || w + 4 > W || depth + 4 > H) return null;
      const sums = test => {
        const ps = new Int32Array((W + 1) * (H + 1));
        for (let r = 1; r <= H; r++) {
          let row = 0;
          for (let c = 1; c <= W; c++) {
            if (test((r - 1) * W + (c - 1))) row++;
            ps[r * (W + 1) + c] = ps[(r - 1) * (W + 1) + c] + row;
          }
        }
        return ps;
      };
      const ore = sums(k => map.ore[k] !== null), water = sums(k => map.water[k] === 1), rock = sums(k => map.blocked[k] === 1);
      const count = (ps, x0, y0, x1, y1) => {
        x0 = Math.max(x0, map.x0) - map.x0; y0 = Math.max(y0, map.y0) - map.y0; x1 = Math.min(x1, map.x1) - map.x0; y1 = Math.min(y1, map.y1) - map.y0;
        if (x0 > x1 || y0 > y1) return 0;
        return ps[(y1 + 1) * (W + 1) + x1 + 1] - ps[y0 * (W + 1) + x1 + 1] - ps[(y1 + 1) * (W + 1) + x0] + ps[y0 * (W + 1) + x0];
      };
      let tx = 0, ty = 0, n = 0;
      for (const name of ['iron-ore', 'copper-ore']) {
        let best = null, bd = Infinity;
        for (const p of this.ores()[1]) {
          const d = Math.hypot(p.cx - this.landing[0], p.cy - this.landing[1]);
          if (p.ore === name && d < bd) { best = p; bd = d; }
        }
        if (best) { tx += best.cx; ty += best.cy; n++; }
      }
      if (!n) { tx = this.landing[0]; ty = this.landing[1]; } else { tx /= n; ty /= n; }
      // (the lines run on from the ore towards the landing and the base: the wall stands between, on the base's side of the
      // ore, and as near the middle of the two as the ground allows)
      const mx = (tx + this.landing[0]) / 2, my = (ty + this.landing[1]) / 2, mo = C.HOLD_ORE, mw = C.HOLD_WATER;
      for (let pass = 1; pass <= 2; pass++) {
        let best = null, bestD = Infinity;
        for (let y = map.y0 + 2; y <= map.y1 - depth - 1; y += 2) {
          for (let x = map.x0 + 2; x <= map.x1 - w - 1; x += 2) {
            const x1 = x + w - 1, y1 = y + depth - 1;
            const d = Math.hypot(x + w / 2 - mx, y + depth / 2 - my);
            // (pass 1: not on the far side of the ore from the landing)
            const side = pass === 2 || !n || (y + depth / 2 - ty) * (this.landing[1] - ty) >= 0;
            if (side && d < bestD && count(rock, x - 1, y - 1, x1 + 1, y1 + 1) === 0 && count(ore, x - mo, y - mo, x1 + mo, y1 + mo) === 0 &&
                count(water, x - mw, y - mw, x1 + mw, y1 + mw) === 0) { best = [x, y, x1, y1]; bestD = d; }
          }
        }
        if (best) return best;
      }
      return null;
    }
    setHold(box) {
      this.hold = box;
      this.map.hold.fill(0);
      if (box) for (let x = box[0]; x <= box[2]; x++) for (let y = box[1]; y <= box[3]; y++) if (this.map.inside(x, y)) this.map.hold[this.map.key(x, y)] = 1;
    }
    // The kind of a furnace block for the wall's order: copper, iron (its plates leave) or steel (iron ore, no plate out).
    slotKind(c) {
      if (c.shape.takes.includes('copper-ore')) return 'copper';
      return c.shape.ports.out['iron-plate'] ? 'iron' : c.shape.ports.out['steel-plate'] || c.shape.takes.includes('iron-ore') ? 'steel' : 'iron';
    }
    // The slots of the wall: C.SLOT_ORDER of the kinds the order has blocks of, side by side in the held row, SLOT_GAP between,
    // laid about the middle of the iron and copper patches nearest the landing (the ore comes down on them), inside the held
    // ground. null: no ground held, lines not south, the blocks wider than the ground.
    wallSlots() {
      if (this.slots !== undefined) return this.slots;
      this.slots = null;
      const hold = this.hold;
      if (!C.SLOTS || !hold || this.turns !== 0) return null;
      const count = {}, width = {};
      for (const c of this.cells) if (smelts(c)) { const k = this.slotKind(c); count[k] = (count[k] || 0) + 1; width[k] = Math.max(width[k] || 0, c.shape.w); }
      const left = { ...count }, seq = [];
      for (const k of C.SLOT_ORDER) if (left[k] > 0) { seq.push(k); left[k]--; }
      if (!seq.length) return null;
      const gap = (a, b) => a === 'steel' || b === 'steel' ? C.SLOT_GAP_STEEL : C.SLOT_GAP;
      // (the iron and copper patches nearest the landing: the slots lie about their middle, and the order is turned round
      // where the iron is the west one, so that no block's ore crosses the slot of the other kind)
      let tx = 0, tw = 0;
      const at = {};
      for (const [ore, kind] of [['iron-ore', 'iron'], ['copper-ore', 'copper']]) {
        let best = null, bd = Infinity;
        for (const p of this.ores()[1]) {
          const d = Math.hypot(p.cx - this.landing[0], p.cy - this.landing[1]);
          if (p.ore === ore && d < bd) { best = p; bd = d; }
        }
        if (best) at[kind] = best.cx;
        if (best && count[kind]) { tx += best.cx * count[kind]; tw += count[kind]; }
      }
      if (at.iron !== undefined && at.copper !== undefined && at.iron < at.copper) seq.reverse();
      let total = 0;
      seq.forEach((k, i) => { total += width[k] + (i ? gap(seq[i - 1], k) : 0); });
      if (total > hold[2] - hold[0] + 1) return null;
      tx = tw ? tx / tw : (hold[0] + hold[2]) / 2;
      let x = Math.max(hold[0], Math.min(hold[2] - total + 1, Math.round(tx - total / 2)));
      this.slots = seq.map((k, i) => { if (i) x += gap(seq[i - 1], k); const t = { kind: k, x }; x += width[k]; return t; });
      return this.slots;
    }
    // The slot x for block s on row y: the free one of its kind whose head is nearest the end of its drill pair (straight in).
    wallSlot(s, ins, y) {
      const slots = this.wallSlots();
      if (!slots) return null;
      const kind = this.slotKind(s);
      const free = slots.filter(t => t.kind === kind && !this.cells.some(m => m !== s && m.at && m.at.y === y && m.at.x === t.x && smelts(m)));
      if (!free.length) return null;
      for (const n of ins) {
        const e = n.t === s && isOre(n.item) && n.o.at && n.o.shape.ports.out[n.item], hd = s.shape.ports.in[n.item];
        if (e && hd) {
          const at = n.o.at.x + e.x;
          return free.reduce((b, t) => Math.abs(t.x + hd.x + 2.5 - at) < Math.abs(b.x + hd.x + 2.5 - at) ? t : b).x;
        }
      }
      return free[0].x;
    }
    // The cells of the stages placed on top (`on_top`): one by one, columns first, then what belts feed, last the shore
    // blocks that make no power (kind 'power', no belts), when the rest of the base stands. Nothing
    // of the rest moves for them, no belt of it is laid anew; what finds no spot or no way is told as for any other.
    placeOnTop() {
      const cells = this.cells.filter(c => c.kind && !c.at && this.stages[c.from].on_top);
      for (const kind of ['column', 'net', 'power']) for (const s of cells) if (s.kind === kind) this.place(s);
    }
    level() {
      const ys = this.cells.filter(c => c.at && smelts(c)).map(c => c.at.y).sort((a, b) => a - b);
      return ys.length ? ys[ys.length >> 1] : null;
    }
    placeAll() {
      if (C.ROW && !this.scouting && this.turns === 0) {
        // (a map planned on before holds nothing: the rectangle is looked for first, the wall stands in it, else as before)
        this.setHold(null);
        let rect = null;
        if (C.HOLD) for (let lines = C.HOLD_LINES; lines >= C.HOLD_MIN && !rect; lines--) rect = this.wallRect(lines);
        if (rect) { this.rowY = rect[1]; this.setHold(rect); } else this.rowY = this.scout();
      }
      this.slots = undefined;
      const groups = { burner: [], column: [], power: [], net: [], attached: [] };
      // (labs are placed in the order of the cells, among the nets: their ground is not left to what comes later)
      const onTop = c => !!this.stages[c.from].on_top;
      for (const c of this.cells) if (c.kind && !onTop(c)) groups[c.kind === 'lab' ? 'net' : c.kind].push(c);
      // (one cell standing against burner buildings put beside each host as it is placed)
      const attachTo = host => { for (const c of groups.attached) if (!c.at && this.attach(c, host)) return; };
      // (what a column alone feeds, fed_by, is placed with it)
      const columnPlaced = s => {
        if (!s.at) return;
        const t = this.nextTaker(s);
        if (t && t[0].bp.fed_by === s.name) this.place(t[0]);
      };
      const later = [], feeders = [];
      for (const kind of ['burner', 'column', 'power', 'net']) {
        // (the column that feeds the boilers is placed from the head it feeds, so after the power rows)
        if (kind === 'net') for (const s of feeders) { this.place(s); columnPlaced(s); }
        for (const s of groups[kind]) {
          let wait = s.shape.takes.length > 0 && s.kind !== 'power';
          for (const item of s.shape.takes) if (item !== 'coal' && this.pickSender(s, item)) wait = false;
          // (a taker with nothing placed yet to feed it waits for the rest)
          if (s.at) { /* placed with the column that feeds it */ }
          else if (kind === 'column' && (feeders.length || this.feedsPower(s))) feeders.push(s);
          else if (wait) later.push(s);
          else this.place(s);
          if (kind === 'burner' && s.at) attachTo(s);
          if (kind === 'column') columnPlaced(s);
        }
      }
      for (const s of later) if (!s.at) this.place(s);
      // (a stack with no room as one block: its copies each on a spot of its own)
      for (const s of this.cells.filter(c => c.ids && !c.at && !onTop(c))) {
        this.unstack(s);
        for (const p of s.parts) this.place(p);
      }
      // a fill stage keeps the pairs that found a place, up to the first that did not
      for (const st of this.stages) {
        if (!(st.key in this.fills)) continue;
        let kept = 0;
        for (let p = 1; p <= this.fills[st.key]; p++) {
          const pair = this.cells.filter(c => c.key === st.key && c.pair === p);
          if (kept === p - 1 && pair.every(c => c.at)) kept = p;
          else for (const c of pair) if (c.at) this.unplace(c);
        }
        this.fills[st.key] = kept;
      }
      this.chainCoal();
      if (this.scouting) return this.level();
      const rounds = this.routeAll();
      const imp = this.improve();
      if (this.total() > imp.bestCost) {
        for (const c of this.cells) c.at = imp.bestAt.get(c.id) || null;
        this.relay();
      }
      if (C.BUS) this.layBus();
      this.reseat();
      this.layWide();   // (the older belts first: a late block is not to take their way)
      this.placeOnTop();
      this.layWide();
      this.unstack();
      this.inLineNow();
      this.turnEnds();
      return {
        rounds, moves: imp.moves, nets: this.nets.length, noWay: this.nets.filter(n => !n.path).length,
        placed: this.cells.filter(c => c.at).length, cells: this.cells.length, cost: this.total(),
      };
    }
  }

  // `cells` stand until stage `from` at the latest; what their `till` was, and back.
  function cut(cells, from) {
    return cells.map(c => { const was = c.till; c.till = Math.min(c.till, from); return was; });
  }
  function restore(cells, was) { cells.forEach((c, i) => { c.till = was[i]; }); }
  function snapshot(cells) {
    const at = new Map();
    for (const c of cells) if (c.at) at.set(c.id, { x: c.at.x, y: c.at.y, after: c.at.after, before: c.at.before });
    return at;
  }

  return { ALL, C, R, RATE, DXY, SiteMap, Plan, route, routeAll, put, take, ends, routed, kindOf, overlaps, reserveCells };
})();
if (typeof module !== 'undefined') module.exports = Chip;
