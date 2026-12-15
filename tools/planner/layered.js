/*
  Layered layout of the processing blocks: a prototype of the planner, NOT in the mod.

  The mod's plan is made first (chip.js). The blocks that stand on the ground as they must (burners, drill
  columns on ore, power on the shore) stay, with their belts. Every other block (furnaces, assemblers, malls,
  science) is placed again in rows, as a layered drawing of the production graph (Sugiyama): a block's row is
  how deep what it makes is in the recipes, in a row it stands under what feeds it, the tops of a row are
  level, and a corridor for belts is left between rows. Who feeds a block is picked again as it is placed, by
  the mod's rule (pickSender). Blocks the mod set end to head stay one block. Lines run south only.
*/
'use strict';
const Layered = (() => {
  const OPT = {
    corridor: 3,   // tiles between rows, for the belts
    gap: 2,        // tiles between blocks of a row
    reach: 48,     // how far along its row a block may stand from under its feeders
    drop: 10,      // how far below the row's top, when nothing in line is free
    span: 150,     // width of the field of rows
    coarse: 24,    // step of the field's origins tried, then of the finer pass about the best three
    fine: 6,
    swaps: 2,      // passes of swapping two blocks of a row
    stack: true,   // a block fed by one of its row stands under it
    keep: true,    // the mod's own sender first
    above: true,   // a sender of a row above before one of its own
    recipes: {},
  };
  const isOre = item => item.endsWith('-ore');
  const samePort = (shape, kind, a, b) => {
    const p = shape.ports[kind][a], q = shape.ports[kind][b];
    return !!p && !!q && p.x === q.x && p.y === q.y && p.d === q.d;
  };

  function arrange(plan, options) {
    const o = Object.assign({}, OPT, options || {});
    if (plan.turns !== 0) return null;
    const movable = new Set(plan.cells.filter(c => c.at && c.kind === 'net' && !c.over && !c.host));

    // blocks set end to head stay together; one set so against a block that stays, stays
    const up = new Map([...movable].map(c => [c, c]));
    const find = c => { while (up.get(c) !== c) c = up.get(c); return c; };
    const held = [];
    for (const n of plan.nets) {
      const e = Chip.ends(n);
      if (!e || !e.direct) continue;
      if (movable.has(n.o) && movable.has(n.t)) up.set(find(n.o), find(n.t));
      else if (movable.has(n.o)) held.push(n.o);
      else if (movable.has(n.t)) held.push(n.t);
    }
    const anchored = new Set(held.map(find));
    const byRoot = new Map();
    for (const c of movable) {
      const root = find(c);
      if (anchored.has(root)) continue;
      if (!byRoot.has(root)) byRoot.set(root, []);
      byRoot.get(root).push(c);
    }

    // A row by what a block takes from outside, as deep as that is in the recipes (ore 0, plates 1, gears 2,
    // circuits 3, inserters 4): whoever makes it stands in a row above. Blocks that take the same stand side by
    // side, whatever of a kind hands on to what.
    const itemTier = item => isOre(item) || item === 'coal' || item === 'stone' ? 0
      : o.recipes[item] ? 1 + Math.max(...Object.keys(o.recipes[item].ingredients).map(itemTier)) : 1;
    const rowOf = cells => {
      const inside = new Set(cells);
      const inner = plan.nets.filter(n => inside.has(n.o) && inside.has(n.t));
      let d = 0;
      for (const c of cells) for (const item of c.shape.takes) {
        if (item === 'coal' || inner.some(n => n.t === c && (n.item === item || samePort(c.shape, 'in', n.item, item)))) continue;
        d = Math.max(d, itemTier(item));
      }
      return d + 1;
    };
    const blocks = [...byRoot.values()].map(cells => {
      const x0 = Math.min(...cells.map(c => c.at.x)), y0 = Math.min(...cells.map(c => c.at.y));
      const parts = cells.map(c => ({ c, dx: c.at.x - x0, dy: c.at.y - y0, after: c.at.after || null }))
        .sort((a, b) => a.dy - b.dy || a.dx - b.dx || a.c.n - b.c.n);
      return {
        parts, n: Math.min(...cells.map(c => c.n)), nets: [],
        layer: rowOf(cells),
        w: Math.max(...parts.map(p => p.dx + p.c.shape.w)), h: Math.max(...parts.map(p => p.dy + p.c.shape.h)),
      };
    }).sort((a, b) => a.n - b.n);
    const blockOf = new Map(), partOf = new Map();
    for (const b of blocks) for (const p of b.parts) { blockOf.set(p.c, b); partOf.set(p.c, p); }
    const layers = [];
    for (const b of blocks) (layers[b.layer] || (layers[b.layer] = [])).push(b);
    const rows = layers.filter(Boolean);

    // The belts that stay as the mod has them: between what stays, from a block that stays (a drill column to
    // its furnaces), and inside a block. The rest is picked anew; the furnaces' coal is chained at the end.
    const laid = plan.nets.filter(n => !(n.item === 'coal' && blockOf.has(n.t)));
    const fixed = laid.filter(n => !blockOf.has(n.o) && !blockOf.has(n.t));
    const given = new Map(blocks.map(b => [b, laid.filter(n => blockOf.get(n.t) === b && (!blockOf.has(n.o) || blockOf.get(n.o) === b))]));
    const out = new Map(blocks.map(b => [b, laid.filter(n => blockOf.get(n.o) === b && !blockOf.has(n.t))]));

    // everything movable taken up
    const was = new Map(blocks.flatMap(b => b.parts.map(p => [p.c, p.c.at])));
    for (const b of blocks) for (const p of b.parts) p.c.at = null;
    plan.map.clear();
    for (const c of plan.cells) { c.own = null; if (c.at) plan.put(c); }
    for (const n of plan.nets) n.path = null;
    plan.nets = fixed.slice();

    const standing = [];   // the blocks of the rows put down
    const near = (b, X, Y) => standing.some(q => q !== b && X < q.x + q.w + o.gap && q.x < X + b.w + o.gap &&
      Y < q.y + q.h + 1 && q.y < Y + b.h + 1);

    // who feeds a block: what stays so, else by the mod's rule from what stands
    function wire(b) {
      b.nets = [...given.get(b), ...out.get(b)];
      b.hungry = 0;
      plan.nets.push(...b.nets);
      feedPorts(b);
    }
    function feedPorts(b) {
      b.hungry = 0;
      for (const p of b.parts) for (const item of p.c.shape.takes) {
        if (item === 'coal') continue;
        const fed = b.nets.some(n => n.t === p.c && (n.item === item || (samePort(p.c.shape, 'in', n.item, item) && samePort(n.o.shape, 'out', n.item, item))));
        if (fed) continue;
        // the mod's own sender if it stands with its end free, else from a row above if one has a free end (a
        // line within a row loops back), else any
        let from = null;
        if (o.keep) {
          const old = laid.find(n => n.t === p.c && n.item === item);
          if (old && old.o.at && !plan.nets.some(n => n.o === old.o && (n.item === item || samePort(old.o.shape, 'out', n.item, item)))) {
            from = { o: old.o, f: old.w };
          }
        }
        if (!from && o.above) {
          const hidden = standing.filter(q => q.layer === b.layer).flatMap(q => q.parts.map(x => [x.c, x.c.at]));
          for (const [c] of hidden) c.at = null;
          from = plan.pickSender(p.c, item);
          for (const [c, at] of hidden) c.at = at;
        }
        if (!from) from = plan.pickSender(p.c, item);
        if (!from) { b.hungry++; continue; }
        const net = plan.net(from.o, p.c, item, Math.max(0.5, Math.min(Chip.RATE.belt, from.f)));
        b.nets.push(net);
        plan.nets.push(net);
      }
    }
    function unwire(b) {
      plan.nets = plan.nets.filter(n => !b.nets.includes(n));
      b.nets = [];
    }

    function lift(b) {
      for (const p of b.parts) if (p.c.at) { plan.take(p.c); p.c.at = null; }
      const i = standing.indexOf(b);
      if (i >= 0) standing.splice(i, 1);
    }
    function set(b, X, Y) {
      if (near(b, X, Y)) return false;
      for (const p of b.parts) {
        const c = p.c, x = X + p.dx, y = Y + p.dy;
        c.at = { x, y, after: p.after };
        const r = plan.check(c, x, y, p.after);
        if (!r.ok || (c.bp.partial && r.blocked)) { c.at = null; lift(b); return false; }
        plan.put(c);
      }
      b.x = X; b.y = Y;
      standing.push(b);
      return true;
    }

    // where a block would stand for its heads to be under the ends that feed it
    function under(b, X0) {
      let sum = 0, weight = 0;
      for (const n of b.nets) {
        if (blockOf.get(n.t) !== b || blockOf.get(n.o) === b || n.item === 'coal') continue;
        const e = n.o.at && n.o.shape.ports.out[n.item], hd = n.t.shape.ports.in[n.item];
        if (!e || !hd) continue;
        sum += n.w * (n.o.at.x + e.x - partOf.get(n.t).dx - hd.x);
        weight += n.w;
      }
      return weight ? Math.round(sum / weight) : X0 - (b.w >> 1);
    }
    const length = nets => nets.reduce((a, n) => a + (n.o.at && n.t.at ? plan.estimate(n) : 0), 0);
    const cost = b => length(plan.nets.filter(n => blockOf.get(n.o) === b || blockOf.get(n.t) === b));

    function pack(X0, Y0) {
      for (const b of [...standing]) lift(b);
      for (const b of blocks) b.nets = [];
      plan.nets = fixed.slice();
      let y = Y0, left = 0, hungry = 0;
      for (const row of rows) {
        let bottom = y;
        for (const b of row) {
          wire(b);
          const wx = Math.max(X0 - (o.span >> 1), Math.min(X0 + (o.span >> 1) - b.w, under(b, X0)));
          // (fed by one of its own row, a line handed on: below it, a column in the row)
          let top = y;
          if (o.stack) for (const n of b.nets) {
            const from = blockOf.get(n.o);
            if (blockOf.get(n.t) === b && from && from !== b && from.layer === b.layer && standing.includes(from) && n.item !== 'coal') {
              top = Math.max(top, from.y + from.h + o.corridor);
            }
          }
          let done = false;
          for (let dy = 0; dy <= o.drop && !done; dy++) {
            for (let d = 0; d <= o.reach && !done; d++) done = set(b, wx + d, top + dy) || (d > 0 && set(b, wx - d, top + dy));
          }
          if (done) { bottom = Math.max(bottom, b.y + b.h); hungry += b.hungry; }
          else { unwire(b); left++; }
        }
        y = bottom + o.corridor;
      }
      return left * 1e7 + hungry * 1e5 + length(plan.nets);
    }

    // the field of rows where its belts are shortest
    const tried = [];
    for (let X0 = -96; X0 <= 96; X0 += o.coarse) for (let Y0 = -96; Y0 <= 120; Y0 += o.coarse) tried.push([pack(X0, Y0), X0, Y0]);
    tried.sort((a, b) => a[0] - b[0]);
    for (const [, X0, Y0] of tried.slice(0, 3)) {
      for (let dx = -o.coarse / 2; dx <= o.coarse / 2; dx += o.fine) for (let dy = -o.coarse / 2; dy <= o.coarse / 2; dy += o.fine) {
        tried.push([pack(X0 + dx, Y0 + dy), X0 + dx, Y0 + dy]);
      }
    }
    tried.sort((a, b) => a[0] - b[0]);
    const origin = [tried[0][1], tried[0][2]];
    pack(origin[0], origin[1]);

    // two blocks of a row change places when their belts get shorter by it
    let swapped = 0;
    for (let pass = 0; pass < o.swaps; pass++) {
      for (const row of rows) for (let i = 0; i < row.length; i++) for (let j = i + 1; j < row.length; j++) {
        const a = row[i], b = row[j];
        if (!standing.includes(a) || !standing.includes(b)) continue;
        const before = cost(a) + cost(b), pa = [a.x, a.y], pb = [b.x, b.y];
        lift(a); lift(b);
        const ok = set(a, pb[0], pb[1]) && set(b, pa[0], pa[1]);
        if (ok && cost(a) + cost(b) < before - 0.5) { swapped++; continue; }
        lift(a); lift(b);
        set(a, pa[0], pa[1]); set(b, pb[0], pb[1]);
      }
    }

    // heads left without a sender, now that all stand (a line handed on may reach them from a later one)
    for (let had = -1; had !== plan.nets.length;) { had = plan.nets.length; for (const b of standing) feedPorts(b); }

    // what found no place in the rows goes where the mod would put it
    let stray = 0, lost = 0;
    for (const b of blocks) if (!standing.includes(b)) {
      wire(b);
      for (const p of b.parts) {
        const c = p.c;
        const cands = plan.candidates(c, b.nets.filter(n => n.t === c && n.o.at));
        if (cands.length) c.at = { x: cands[0].x, y: cands[0].y, after: cands[0].after };
        else if (!plan.autoplace(c)) c.at = null;
        if (c.at) { plan.put(c); stray++; } else lost++;
      }
    }

    plan.nets = plan.nets.filter(n => n.o.at && n.t.at);
    plan.chainCoal();
    plan.relay();
    return {
      blocks: blocks.length, rows: rows.map(r => r.length), origin, swapped, stray, lost, held: anchored.size,
      moved: [...was].filter(([c, at]) => c.at && (c.at.x !== at.x || c.at.y !== at.y)).length,
    };
  }

  /* A third prototype: a power row is turned or mirrored so that its coal belt lies on the landing's side of
     the boilers, where the coal comes from, and a lane `lane` tiles wide stays free along that belt (and past
     its head): nothing is built there, then or later, so the coal always has a way in. Called on a plan before
     its placeAll. With no spot at all that way, the row stands as in the mod. */
  const middle = (c, type, X, Y) => {
    const of = c.bp.buildings.filter(b => b.type === type);
    return of.length ? [of.reduce((a, b) => a + X + b.x, 0) / of.length, of.reduce((a, b) => a + Y + b.y, 0) / of.length] : null;
  };
  // from the boilers to their belt, one step along an axis; null: no boilers or no belt
  function outward(c, X, Y) {
    const belt = middle(c, 'transport-belt', X, Y), boiler = middle(c, 'boiler', X, Y);
    if (!belt || !boiler) return null;
    const dx = belt[0] - boiler[0], dy = belt[1] - boiler[1];
    return Math.abs(dx) > Math.abs(dy) ? [Math.sign(dx), 0] : [0, Math.sign(dy)];
  }
  function coalNear(plan, c, X, Y) {
    const u = outward(c, X, Y), boiler = middle(c, 'boiler', X, Y);
    return !u || u[0] * (plan.landing[0] - boiler[0]) + u[1] * (plan.landing[1] - boiler[1]) > 0;
  }
  // the tiles of the lane of row `c` at X, Y
  function laneOf(c, X, Y, width) {
    const u = outward(c, X, Y);
    if (!u) return [];
    const belts = [];
    for (const b of c.bp.buildings) if (b.type === 'transport-belt') {
      const f = Blueprints.footprint(Blueprints.ENTITY[b.type], [b.x, b.y], b.direction);
      belts.push([X + f.x0, Y + f.y0]);
    }
    const head = c.shape.ports.in.coal, tiles = [];
    if (head) {
      const [fx, fy] = [[0, -1], [1, 0], [0, 1], [-1, 0]][head.d];
      for (let i = 1; i <= width; i++) belts.push([X + head.x - fx * i, Y + head.y - fy * i]);
    }
    for (const [x, y] of belts) for (let i = 1; i <= width; i++) tiles.push([x + u[0] * i, y + u[1] * i]);
    return tiles;
  }
  function coalSide(plan, options) {
    const o = Object.assign({ lane: 1 }, options || {});
    const base = Chip.Plan.prototype, stats = { given: [] }, kept = new Map();
    let any = false;
    const free = (self, c, x, y) => {
      const map = self.map;
      if (!map.inside(x, y)) return false;
      const k = map.key(x, y);
      return !map.water[k] && !map.blocked[k] && !(map.bld[k] || []).some(other => other !== c && Chip.overlaps(other, c));
    };
    plan.check = function (c, X, Y, inLine, report) {
      const r = base.check.call(this, c, X, Y, inLine, report);
      if (!r.ok || any) return r;
      if (!coalNear(this, c, X, Y) || laneOf(c, X, Y, o.lane).some(t => !free(this, c, t[0], t[1]))) r.ok = false;
      else for (const p of c.shape.parts) for (let x = X + p.x0; x <= X + p.x1; x++) for (let y = Y + p.y0; y <= Y + p.y1; y++) {
        const owner = kept.get(x + ',' + y);
        if (owner && owner !== c.id) r.ok = false;
      }
      return r;
    };
    const keep = s => { if (s.at) for (const t of laneOf(s, s.at.x, s.at.y, o.lane)) kept.set(t[0] + ',' + t[1], s.id); };
    plan.place = function (s) {
      const was = [s.bp, s.shape, s.orient];
      if (base.place.call(this, s)) { keep(s); return true; }
      if (!s.shape.parts.some(p => p.water)) return false;
      [s.bp, s.shape, s.orient] = was;
      any = true;
      const ok = base.place.call(this, s);
      any = false;
      if (ok) stats.given.push(s.id);
      return ok;
    };
    return stats;
  }

  /* A fourth prototype: the base is planned from its belts. The lines are taken as the thing laid first and a
     block is hung on them: a block that takes an item from another (plates, then what is made of them; not ore,
     not coal) stands straight on the end that feeds it, its head on the line of that end, at the nearest gap that
     is free. As it is or mirrored, whichever puts more of its heads on their lines (iron on the left column and
     copper on the right one, the body of a one-item block to the outer side). With no such spot it stands where
     the mod would put it. Called on a plan before its placeAll (the mod's plan stands the furnace blocks level:
     their heads are the coal's line). */
  const plated = item => item !== 'coal' && item !== 'stone' && !isOre(item);
  const STEP = [[0, -1], [1, 0], [0, 1], [-1, 0]];
  function trunk(plan, options) {
    const o = Object.assign({ gap: 24, mirror: true, soft: true, bonus: 10 }, options || {});
    if (plan.turns !== 0) return null;
    const stats = { docked: new Set(), mirrored: new Set(), off: new Set() };
    const place = plan.place, candidates = plan.candidates;
    const hangs = s => s.kind === 'net' && !s.bp.power && !s.shape.burners && s.shape.takes.some(plated);
    // how many of `ins` end straight on a head of s standing at X, Y
    const straight = (s, ins, X, Y) => ins.reduce((n, net) => {
      const from = net.o.at && net.o.shape.ports.out[net.item], head = s.shape.ports.in[net.item];
      if (!from || !head || from.d !== head.d || !plated(net.item)) return n;
      const [dx, dy] = STEP[from.d];
      const ax = X + head.x - (net.o.at.x + from.x + dx), ay = Y + head.y - (net.o.at.y + from.y + dy);
      return n + (ax * dy === ay * dx && ax * dx + ay * dy >= 0 ? 1 : 0);
    }, 0);
    // the legal spots on the ends that feed s, best first
    function hung(self, s, ins) {
      const out = [], seen = new Set(), was = s.at;
      for (const net of ins) {
        const from = net.o.at && net.o.shape.ports.out[net.item], head = s.shape.ports.in[net.item];
        if (!from || !head || from.d !== head.d || !plated(net.item)) continue;
        const [dx, dy] = STEP[from.d];
        // (no head right at the end of a sender built after it: that end would have no room then)
        for (let k = net.o.from > s.from ? 1 : 0, found = 0; k <= o.gap && found < 2; k++) {
          const x = net.o.at.x + from.x + dx * (k + 1) - head.x, y = net.o.at.y + from.y + dy * (k + 1) - head.y;
          if (seen.has(x + ',' + y)) continue;
          seen.add(x + ',' + y);
          s.at = { x, y };
          const after = k === 0 ? net.item : null;
          if (!self.check(s, x, y, after).ok) continue;
          found++;
          const est = ins.reduce((a, n) => a + self.estimate(n), 0);
          const score = est + Chip.C.PULL * Math.hypot(x + s.shape.w / 2 - self.landing[0], y + s.shape.h / 2 - self.landing[1]);
          out.push({ x, y, after, est, score, placed: 0, over: null, on: straight(s, ins, x, y), n: out.length + 1 });
        }
      }
      s.at = was;
      return out.sort((a, b) => b.on - a.on || a.score - b.score || a.n - b.n);
    }
    // the nets the mod would give s now
    const feeding = (self, s) => s.shape.takes.filter(plated).map(item => {
      const p = self.pickSender(s, item);
      return p && self.net(p.o, s, item, Math.max(0.5, Math.min(Chip.RATE.belt, p.f)));
    }).filter(Boolean);

    plan.place = function (s) {
      if (o.mirror && hangs(s) && !s.tailName) {
        const was = [s.bp, s.shape, s.orient];
        let best = null;
        for (const mirror of [false, true]) {
          this.turn(s, { turns: this.turns, mirror });
          const ins = feeding(this, s), top = hung(this, s, ins)[0];
          if (top && (!best || top.on > best.on || (top.on === best.on && top.score < best.score))) {
            best = { on: top.on, score: top.score, mirror, was: [s.bp, s.shape, s.orient] };
          }
        }
        if (best && best.mirror) { [s.bp, s.shape, s.orient] = best.was; stats.mirrored.add(s.id); }
        else [s.bp, s.shape, s.orient] = was;
      }
      return place.call(this, s);
    };
    plan.candidates = function (s, ins, mayReplace, replacing) {
      if (hangs(s) && !replacing) {
        const list = hung(this, s, ins);
        if (list.length && !o.soft) { stats.off.delete(s.id); stats.docked.add(s.id); return list; }
        if (list.length) {
          // (a straight head is worth `bonus` tiles of belt, no more: the mod's own spots stay in the running)
          const seen = new Set(list.map(c => c.x + ',' + c.y));
          const rest = candidates.call(this, s, ins, mayReplace, replacing).filter(c => !seen.has(c.x + ',' + c.y));
          const was = s.at;
          for (const c of rest) { s.at = { x: c.x, y: c.y }; c.on = straight(s, ins, c.x, c.y); }
          s.at = was;
          const all = [...list, ...rest].map(c => ({ ...c, score: c.score - o.bonus * c.on }));
          all.sort((a, b) => a.score - b.score || a.n - b.n);
          if (all[0].on > 0) { stats.off.delete(s.id); stats.docked.add(s.id); } else { stats.docked.delete(s.id); stats.off.add(s.id); }
          return all;
        }
        stats.docked.delete(s.id); stats.off.add(s.id);
      }
      return candidates.call(this, s, ins, mayReplace, replacing);
    };
    return stats;
  }

  return { arrange, coalSide, coalNear, trunk, OPT };
})();
if (typeof module !== 'undefined') module.exports = Layered;
