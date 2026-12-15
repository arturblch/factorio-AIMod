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
    TOP: 4, LOOK: 6, CANDS: 60, ROUNDS: 3, WORST: 5, T0: 20, PULL: 0.05, GAP_FAULT: 1000, FAIL: 150, FAIL_W: 7.5,
    ORE_GAP: 10, CHAIN_MIN: 1.0, COAL_W: 0.5, ROW: true, BUS: true, ROW_REACH: 64, BUS_TRIES: 12, SPIRAL: 110, COLUMN_TRIES: 20000, SPOT_TRIES: 8000, FILL_MAX: 4,
    FAR_KEEP: 1, FAR_MARGIN: 3, FAR_UNTIL: 'electric-mining-drill', TIGHT: 2 / 3, GAIN_MIN: 3, ROW_BOILERS: 16,
  };
  // util/ratios.lua: electric drill on ore, stone furnace on plates, yellow belt, items a second
  const RATE = { ed: 0.5, furnace: 0.3125, belt: 15 };
  const R = { TURN: 1.5, ORE: 3, UG_PEN: 4, UG_MAX: 5, MARGIN: 40, ITERS: 8, VISITS: 200000, LOOP: 12 };
  const DXY = [[0, -1], [1, 0], [0, 1], [-1, 0]];   // north, east, south, west
  const LINE = [[0, 1], [-1, 0], [0, -1], [1, 0]];  // the way the lines run (Orientation)

  const overlaps = (a, b) => a.from < b.till && b.from < a.till;
  const round = v => Math.floor(v + 0.5);
  const isOre = item => item.endsWith('-ore');
  const has = (list, x) => !!list && list.includes(x);
  // a furnace block on ore: those stand level, their heads on the line the coal comes along
  const smelts = c => c.kind === 'net' && c.shape.furnaces > 0 && c.shape.takes.some(isOre);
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
  function route(map, n, e, pres) {
    if (!e) return null;
    if (e.direct) return { tiles: [], ug: 0, ugAt: new Set() };
    const [sx, sy] = e.s, [gx, gy] = e.g, gd = e.gd;
    if (map.closed(n, sx, sy) || map.closed(n, gx, gy)) return null;
    const M = R.MARGIN;
    const x0 = Math.max(map.x0, Math.min(sx, gx) - M), x1 = Math.min(map.x1, Math.max(sx, gx) + M);
    const y0 = Math.max(map.y0, Math.min(sy, gy) - M), y1 = Math.min(map.y1, Math.max(sy, gy) + M);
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
    if (g[s0] === Infinity) return null;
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
  const kindOf = bp => bp.shared ? null : bp.power ? 'power' : bp.resource && bp.partial ? 'column' : bp.resource ? 'burner'
    : bp.takes.length || bp.sends.length ? 'net' : null;   // (labs: where the bot would put them, when they are built)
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
      const add = (st, i, id, name, pair) => {
        const bp = o.library(name);
        if (!bp) return;
        let till = Infinity;
        for (let j = i + 1; j < o.stages.length; j++) for (const removed of o.stages[j].remove || []) if (removed === name && till === Infinity) till = j;
        const c = { id, name, bp, shape: this.shapeOf(bp), key: st.key, from: i, till, pair, kind: kindOf(bp), n: this.cells.length + 1, at: null };
        if (bp.shared) {
          const layouts = o.variants ? o.variants(name) : [];
          c.kind = 'attached';
          c.layouts = layouts.length ? layouts : [bp];
        }
        if (bp.tail) { c.tailName = bp.tail; this.tailName = bp.tail; }
        this.cells.push(c);
        this.cell[id] = c;
      };
      o.stages.forEach((st, i) => {
        (st.build || []).forEach((name, k) => add(st, i, `${st.key}#${k + 1}`, name));
        if (st.fill && st.fill.length) {
          this.fills[st.key] = st.fill_max || C.FILL_MAX;
          for (let p = 1; p <= this.fills[st.key]; p++) st.fill.forEach((name, k) => add(st, i, `${st.key}#f${p}.${k + 1}`, name, p));
        }
      });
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
    check(c, X, Y, inLine, report) {
      const map = this.map, sh = c.shape, bp = c.bp, partial = bp.partial;
      const skip = new Set();
      // (placed: drills the plan counts, the whole mining area on their ore; built: drills the bot puts up there,
      // any of their ore under them and no other, as BuildBlueprintTask has it)
      let placed = 0, built = 0, blocked = false, ok = true;
      const far = c.from <= this.farUpto ? this.farSet() : null;
      const fault = (x, y, why) => { if (report) { report.bad.push([x, y]); report.why.add(why); } };
      const taken = k => {
        if (map.blocked[k]) return 'blocked';
        const bld = map.bld[k];
        if (bld) for (const o of bld) if (o !== c && overlaps(o, c)) return 'building';
        const use = map.use[k];
        if (use) for (const n of use) if (overlaps(n, c)) return 'belt';
        return null;
      };
      const portAt = k => {
        const prt = map.prt[k];
        if (prt) for (const p of prt) if (p.cell !== c && overlaps(p.cell, c) && !(inLine && p.out && p.item === inLine)) return true;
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
            const t = taken(k), q = portAt(k);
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
          if (kind === 'in' && item === inLine) continue;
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
      c.res = this.check(c, c.at.x, c.at.y, c.at.after);
      c.own = []; c.bldKeys = []; c.prtKeys = [];
      for (const p of sh.parts) {
        if (c.res.skip.has(p.index)) continue;
        for (let x = c.at.x + p.x0; x <= c.at.x + p.x1; x++) {
          for (let y = c.at.y + p.y0; y <= c.at.y + p.y1; y++) {
            map.add(map.bld, x, y, c);
            c.own.push([x, y]);
            c.bldKeys.push([x, y]);
          }
        }
      }
      for (const [kind, ahead] of [['out', 1], ['in', -1]]) {
        for (const [item, p] of Object.entries(sh.ports[kind])) {
          const x = c.at.x + p.x + DXY[p.d][0] * ahead, y = c.at.y + p.y + DXY[p.d][1] * ahead;
          map.add(map.prt, x, y, { cell: c, item, out: kind === 'out' });
          c.own.push([x, y]);
          // (behind a head in line is its sender's end: the sender's ground)
          if (!(kind === 'in' && item === c.at.after)) c.prtKeys.push([x, y]);
        }
      }
    }
    take(c) {
      const map = this.map;
      for (const [x, y] of c.own || []) {
        map.remove(map.bld, x, y, e => e === c);
        map.remove(map.prt, x, y, e => e.cell === c);
      }
      c.own = [];
    }

    // -------------------------------------------------------------- nets
    net(o, t, item, w) {
      const n = { id: `${o.id}>${t.id}|${item}`, o, t, item, w, gap: isOre(item) && !!o.bp.partial, from: Math.max(o.from, t.from), till: Math.min(o.till, t.till), path: null };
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

    pickSender(s, item) {
      let best = null;
      for (const o of this.cells) {
        if (!(o !== s && o.at && overlaps(o, s) && o.shape.ports.out[item] && (!s.bp.fed_by || o.name === s.bp.fed_by))) continue;
        let free = true;
        for (const n of this.nets) if (n.o === o && (n.item === item || samePort(o.shape, 'out', n.item, item))) free = false;
        if (free && has(o.shape.takes, item)) {
          free = false;
          for (const n of this.nets) if (n.t === o && (n.item === item || samePort(o.shape, 'in', n.item, item))) free = true;
        }
        if (!free) continue;
        const f = this.sends(o, item);
        if (isOre(item) && f < C.CHAIN_MIN) continue;
        const late = o.from > s.from ? 1 : 0;
        if (!best || late < best.late || (late === best.late && (f > best.f || (f === best.f && o.from < best.o.from)))) best = { o, f, late };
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
      return last(o => o.bp.power) || last(() => true) || [this.landing[0], this.landing[1]];
    }

    // Where the bot's search would put cell s.
    autoplace(s) {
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

    // Legal spots for cell s, best first.
    candidates(s, ins, mayReplace, replacing) {
      const bp = s.bp, sh = s.shape, out = [], seen = new Set(), was = s.at;
      const takeSpot = (x, y, inLine) => {
        const k = x + ',' + y;
        if (seen.has(k)) return;
        seen.add(k);
        s.at = { x, y };
        const r = this.check(s, x, y, inLine);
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
        const score = est + C.PULL * Math.sqrt((cx - this.landing[0]) ** 2 + (cy - this.landing[1]) ** 2) + (bp.partial ? -3 * r.placed : 0) + 1.5 * burners;
        out.push({ x, y, after: inLine, est, score, placed: r.placed, over, n: out.length + 1 });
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
        // the head's goal tile about the ideal point: each in-net's start (ten tiles on after a drill column)
        let wx = 0, wy = 0, ws = 0;
        s.at = { x: 0, y: 0 };
        for (const n of ins) {
          const e = ends(n);
          if (!e) continue;
          const gap = n.gap ? C.ORE_GAP : 1;
          wx += n.w * (e.s[0] + DXY[e.sd][0] * gap);
          wy += n.w * (e.s[1] + DXY[e.sd][1] * gap);
          ws += n.w;
        }
        const hd = ins.length ? sh.ports.in[ins[0].item] : null;
        let hx, hy;
        if (hd) { hx = hd.x - DXY[hd.d][0]; hy = hd.y - DXY[hd.d][1]; } else { hx = Math.floor(sh.w / 2); hy = Math.floor(sh.h / 2); }
        let cx, cy;
        if (ws > 0) { cx = round(wx / ws); cy = round(wy / ws); } else { const o = this.origin(s); cx = round(o[0]); cy = round(o[1]); }
        let tried = 0;
        for (const d of spiral()) {
          const X = cx + d[0] - hx, Y = cy + d[1] - hy;
          let inLine = null, early = false;
          s.at = { x: X, y: Y };
          for (const n of ins) {
            const e = ends(n);
            if (e && e.direct) { inLine = n.item; early = early || n.o.from > s.from; }
          }
          // (no head right at the end of a sender built after it: that end would have no room then)
          if (!early) takeSpot(X, Y, inLine);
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
        const level = out.filter(c => c.y === y);
        if (level.length) { out.length = 0; out.push(...level); }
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

    tryAt(s, c, nets) {
      s.at = { x: c.x, y: c.y, after: c.after };
      if (c.over) this.replace(s, c.over);
      this.put(s);
      let sum = 0;
      for (const n of nets) { n.path = route(this.map, n, ends(n), Infinity); put(this.map, n); sum += routed(n); }
      for (const n of nets) { take(this.map, n); n.path = null; }
      this.take(s);
      if (c.over) this.unreplace(s);
      s.at = null;
      return sum;
    }
    settle(s, c, nets) {
      s.at = { x: c.x, y: c.y, after: c.after };
      if (c.over) this.replace(s, c.over);
      this.put(s);
      for (const n of nets) { n.path = route(this.map, n, ends(n), Infinity); put(this.map, n); }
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
      for (const item of s.shape.takes) {
        const p = item !== 'coal' && this.pickSender(s, item);   // (coal: chainCoal)
        if (!p) continue;
        // (an item that rides the other lane of a line already planned to this head has that line)
        const twin = ins.some(n => n.o === p.o && samePort(p.o.shape, 'out', n.item, item) && samePort(s.shape, 'in', n.item, item));
        if (!twin) ins.push(this.net(p.o, s, item, Math.max(0.5, Math.min(RATE.belt, p.f))));
      }
      // (one fed by a blueprint of its own has no use without it: not placed)
      if (bp.fed_by && !ins.length) return false;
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
          return { x: c.x, y: c.y, after: c.after, est: c.est, placed: c.placed, over: c.over, n: i + 1, score: c.score + (tc.length ? tc[0].score : C.FAIL * 10) };
        });
        looked.sort((a, b) => a.score - b.score || a.n - b.n);
        top = looked;
      }
      top = top.slice(0, C.TOP);
      let best = top[0];
      if (ins.length && top.length > 1) {
        let bc = Infinity;
        for (const c of top) {
          const v = this.tryAt(s, c, ins) + c.score - c.est;
          if (v < bc) { bc = v; best = c; }
        }
      }
      this.settle(s, best, ins);
      for (const n of ins) this.nets.push(n);
      return true;
    }

    total() { return this.nets.reduce((a, n) => a + routed(n), 0); }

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
        const worst = [...cost.keys()].filter(c => cost.get(c) > 1 && c.at && !c.over && c.kind !== 'power')
          .sort((a, b) => cost.get(b) - cost.get(a) || a.n - b.n);
        for (const s of worst.slice(0, C.WORST)) {
          const mine = this.nets.filter(n => n.o === s || n.t === s);
          const now = mine.reduce((a, n) => a + routed(n), 0);
          const here = { x: s.at.x, y: s.at.y, after: s.at.after };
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
    level() {
      const ys = this.cells.filter(c => c.at && smelts(c)).map(c => c.at.y).sort((a, b) => a - b);
      return ys.length ? ys[ys.length >> 1] : null;
    }
    placeAll() {
      if (C.ROW && !this.scouting && this.turns === 0) this.rowY = this.scout();
      const groups = { burner: [], column: [], power: [], net: [], attached: [] };
      for (const c of this.cells) if (c.kind) groups[c.kind].push(c);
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
    for (const c of cells) if (c.at) at.set(c.id, { x: c.at.x, y: c.at.y, after: c.at.after });
    return at;
  }

  return { C, R, RATE, DXY, SiteMap, Plan, route, routeAll, put, take, ends, routed, kindOf, overlaps };
})();
if (typeof module !== 'undefined') module.exports = Chip;
