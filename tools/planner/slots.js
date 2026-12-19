#!/usr/bin/env node
/*
  Slots of the furnace wall (2026-12-18, an experiment: planner only, the mod's plan does not do this).

    node tools/planner/slots.js [--seed <seed>] [--top <n>] [--model full|ore] [--json]

  The furnace blocks of the order (IronFurnaceLine x3, CopperFurnaceLine x2, SteelSmelter) stand side by side in the held
  ground, each against the one before (one tile between). Today every block takes the cheapest spot when its stage comes.
  Here the order along the wall is chosen first, from what each block takes straight and gives straight:

    ore in      a block takes its ore from the north, down the east end of its head row (its head is at x + 6; the belt
                comes down at x + 7 .. x + 10); the drill pair that feeds it ends at a known x (the baseline's placing).
                A belt that comes down within the east end of the head needs no jog: cost = how far the pair's end is
                from the middle of that end (x + 8.5), and crossing ore belts (two blocks in the other order than
                their pairs' ends) cost CROSS each.
    plates out  iron leaves at x + 10, copper at x + 4 of the block, straight south. A consumer of both takes its two heads
                PAIR_GAP (6) apart, iron west: that is copper standing directly east of an iron block. A copper block
                without an iron block directly west of it costs PAIRW.
    steel       takes ore only and gives no plate (its chest at its end): cost of ore alone.

  The order is searched over the types, not the blocks: of 6! = 720 orders of the blocks only 6!/(3! 2! 1!) = 60 differ
  (the three iron blocks and the two copper blocks are the same shape; which stage's block takes which slot is then the
  non-crossing matching of the pairs' ends). Each order is slid along the held row (every start x). The best `top` of them
  are placed by the planner (C.SLOTX gives each block its x; everything else as always) and measured like align.js:
  the verdict, belt tiles, plate belt tiles, walk.
*/
'use strict';
const vm = require('vm');
const { load } = require('./check-maps.js');

const args = process.argv.slice(2);
const flag = n => { const i = args.indexOf(n); return i < 0 ? null : args.splice(i, 2)[1]; };
const has = n => { const i = args.indexOf(n); if (i >= 0) args.splice(i, 1); return i >= 0; };
const json = has('--json'), onlySeed = flag('--seed'), top = Number(flag('--top') || 3), model = flag('--model') || 'full';
const CROSS = Number(flag('--cross') || 6), PAIRW = Number(flag('--pairw') || 12), GAP = Number(flag('--gap') || 1), GAPST = Number(flag('--gapst') || 4);
// (between two blocks one GAP; against the steel smelter GAPST: its coal comes and goes round the head row, and a spot one tile off failed the plan's check)
const gapBetween = (a, b) => a.kind === 'St' || b.kind === 'St' ? GAPST : GAP;

const seeds = (() => {
  const c = { window: {} };
  vm.createContext(c);
  vm.runInContext(require('fs').readFileSync(require('path').join(__dirname, 'data.js'), 'utf8'), c);
  return Object.keys(c.window.PLANNER_DATA.maps);
})().filter(s => !onlySeed || s === onlySeed);

// Taken in the page's context after a placing: the held rectangle, the furnace blocks with their ports, the ore links.
const PROBE = `JSON.stringify((function () {
  const last = STAGES.length - 1;
  const p = newPlan(false);
  let rect = null;
  for (let l = Chip.C.HOLD_LINES; l >= Chip.C.HOLD_MIN && !rect; l--) rect = p.wallRect(l);
  const slots = SLOTS.filter(s => plan.at[s.id] && s.from <= last && last < s.until).map(s => {
    const sh = shapeOf(s), bp = bpOf(s), a = plan.at[s.id];
    return { id: s.id, name: s.name, x: a.x, y: a.y, w: sh.w, h: sh.h, takes: bp.takes || [], sends: bp.sends || [], pin: sh.byItem.in, pout: sh.byItem.out };
  });
  const ls = links(last).filter(l => !l.failed).map(l => ({ o: l.o.id, t: l.t.id, item: l.item, d: l.tiles.length }));
  const r = report('S', false), v = verdict();
  return { rect, slots, ls, walk: r.walk, belts: r.belts, ok: v.ok, by: v.by, fails: v.fails.slice(0, 8).map(f => f.rule + ': ' + f.what) };
})())`;

const PLATES = ['iron-plate', 'copper-plate', 'steel-plate'];
const isBlock = s => /^(Iron|Copper)Furnace|^SteelSmelter/.test(s.name);
const kindOf = s => /^Iron/.test(s.name) ? 'Fe' : /^Copper/.test(s.name) ? 'Cu' : 'St';

function place(seed, slotx) {
  const ctx = load(seed);
  vm.runInContext(`Chip.C.SLOTX = ${JSON.stringify(slotx || null)}; Chip.C.SLOTDBG = ${process.env.SLOTDBG ? 1 : 0}`, ctx);
  vm.runInContext(`placeAllIn('S', false)`, ctx);
  const d = JSON.parse(vm.runInContext(PROBE, ctx));
  d.plateBelts = d.ls.filter(l => PLATES.includes(l.item)).reduce((n, l) => n + l.d, 0);
  // straight out: the head of what takes a block's plates against the block's plate port (across), one number a link
  const byId = Object.fromEntries(d.slots.map(s => [s.id, s]));
  d.out = [];
  for (const l of d.ls) {
    const o = byId[l.o], t = byId[l.t];
    if (!o || !t || !isBlock(o) || !PLATES.includes(l.item)) continue;
    const po = o.pout[l.item], pi = t.pin[l.item];
    if (po && pi) d.out.push({ to: t.name, dx: (t.x + pi[0]) - (o.x + po[0]), d: l.d });
  }
  return d;
}

// The blocks of a placing, each with the x its ore pair ends at (the baseline's pair).
function blocksOf(d) {
  const byId = Object.fromEntries(d.slots.map(s => [s.id, s]));
  return d.slots.filter(isBlock).map(s => {
    const ore = s.takes.find(i => /-ore$/.test(i));
    const l = d.ls.find(l => l.t === s.id && l.item === ore);
    const o = l && byId[l.o], e = o && o.pout[ore];
    const hd = s.pin[ore];
    return { id: s.id, name: s.name, kind: kindOf(s), w: s.w, h: s.h, x: s.x, y: s.y, headX: hd[0], oreX: e ? o.x + e[0] : null };
  });
}

// Every distinct order of the kinds (a multiset permutation).
function orders(kinds) {
  const count = {};
  for (const k of kinds) count[k] = (count[k] || 0) + 1;
  const out = [], cur = [];
  (function rec() {
    if (cur.length === kinds.length) { out.push(cur.slice()); return; }
    for (const k of Object.keys(count)) if (count[k] > 0) { count[k]--; cur.push(k); rec(); cur.pop(); count[k]++; }
  })();
  return out;
}

// The cost of an order laid from x0, blocks one GAP apart; the blocks of one kind take the slots in the order of their
// pairs' ends (the matching that crosses nothing). Returns the slots with the cell each took.
function score(order, blocks, x0) {
  const pool = {};
  for (const k of ['Fe', 'Cu', 'St']) pool[k] = blocks.filter(b => b.kind === k).sort((a, b) => a.oreX - b.oreX);
  const taken = { Fe: 0, Cu: 0, St: 0 };
  const lay = [];
  let x = x0;
  for (const k of order) {
    const b = pool[k][taken[k]++];
    if (lay.length) x += gapBetween(lay[lay.length - 1], { kind: k }) - GAP;
    lay.push({ b, x, kind: k });
    x += b.w + GAP;
  }
  let cost = 0, ore = 0, cross = 0, pair = 0;
  for (const s of lay) ore += Math.abs(s.x + (s.b.headX + 2.5) - s.b.oreX);
  for (let i = 0; i < lay.length; i++) for (let j = i + 1; j < lay.length; j++) if (lay[i].b.oreX > lay[j].b.oreX) cross++;
  lay.forEach((s, i) => { if (s.kind === 'Cu' && !(i > 0 && lay[i - 1].kind === 'Fe')) pair++; });
  cost = ore + CROSS * cross + (model === 'full' ? PAIRW * pair : 0);
  const n = order.length, si = order.indexOf('St');
  const feats = { ore, cross, pair, center: Math.abs((x0 + x - GAP) / 2), stEnd: si < 0 ? 0 : Math.min(si, n - 1 - si) };
  return { lay, cost, ore, cross, pair, feats, x0, end: x - GAP };
}

function run(seed) {
  const t0 = Date.now();
  const base = place(seed, null);
  const blocks = blocksOf(base);
  const rect = base.rect;
  const res = { seed, base: { ok: base.ok, by: base.by, belts: base.belts, plateBelts: base.plateBelts, walk: base.walk, xs: blocks.map(b => b.id + '@' + b.x).join(' ') }, tries: [] };
  if (!rect || blocks.some(b => b.oreX === null || b.oreX === undefined)) { res.skip = !rect ? 'no held rectangle' : 'a block without a pair'; return res; }
  const kinds = blocks.map(b => b.kind);
  const all = orders(kinds);
  let best = [];
  for (const o of all) {
    const w = o.reduce((n, k, i) => n + blocks.find(b => b.kind === k).w + (i ? gapBetween({ kind: o[i - 1] }, { kind: k }) : 0), 0);
    let bestHere = null;
    for (let x0 = rect[0]; x0 + w - 1 <= rect[2]; x0++) {
      const sc = score(o, blocks, x0);
      if (!bestHere || sc.cost < bestHere.cost) bestHere = sc;
    }
    if (bestHere) best.push({ order: o.join(' '), ...bestHere });
  }
  best.sort((a, b) => a.cost - b.cost);
  res.orders = all.length; res.permutations = blocks.length;
  res.hold = rect;
  const seen = new Set();
  for (const c of best) {
    if (res.tries.length >= top) break;
    const slotx = {};
    for (const s of c.lay) slotx[s.b.id] = s.x;
    const key = JSON.stringify(slotx);
    if (seen.has(key)) continue;
    seen.add(key);
    const d = place(seed, slotx);
    const got = Object.fromEntries(blocksOf(d).map(b => [b.id, b.x]));
    res.tries.push({ order: c.order, cost: Math.round(c.cost * 10) / 10, ore: c.ore, cross: c.cross, pair: c.pair, at: c.lay.map(s => s.b.id + '@' + s.x).join(' '),
      kept: c.lay.every(s => got[s.b.id] === s.x), got: Object.entries(got).map(([k, v]) => k + '@' + v).join(' '), ok: d.ok, by: d.by, fails: d.fails, belts: d.belts, plateBelts: d.plateBelts, walk: d.walk });
  }
  res.ms = Date.now() - t0;
  return res;
}

// --sample N --out file: N random arrangements (an order, a start near its best) placed by the planner, with the features
// of the model and what came out; the fit is slots-fit.js's.
function rng(a) { return () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; }
function sample(seed, n, outFile) {
  const rnd = rng(Number(seed) % 100000 + 7);
  const base = place(seed, null), blocks = blocksOf(base), rect = base.rect;
  const rec = { seed, base: { ok: base.ok, by: base.by, belts: base.belts, plateBelts: base.plateBelts, walk: base.walk, links: base.ls.length, out: base.out }, hold: rect, samples: [] };
  if (!rect || blocks.some(b => b.oreX === null || b.oreX === undefined)) { rec.skip = true; require('fs').writeFileSync(outFile, JSON.stringify(rec)); return; }
  const all = orders(blocks.map(b => b.kind));
  const seen = new Set();
  for (let tries = 0; rec.samples.length < n && tries < n * 6; tries++) {
    const o = all[Math.floor(rnd() * all.length)];
    const w = o.reduce((m, k, i) => m + blocks.find(b => b.kind === k).w + (i ? gapBetween({ kind: o[i - 1] }, { kind: k }) : 0), 0);
    let best = null;
    for (let x0 = rect[0]; x0 + w - 1 <= rect[2]; x0++) { const sc = score(o, blocks, x0); if (!best || sc.cost < best.cost) best = sc; }
    if (!best) continue;
    const x0 = Math.max(rect[0], Math.min(rect[2] - w + 1, best.x0 + Math.round((rnd() - 0.5) * 24)));
    const key = o.join('') + x0;
    if (seen.has(key)) continue;
    seen.add(key);
    const sc = score(o, blocks, x0);
    const slotx = {};
    for (const s of sc.lay) slotx[s.b.id] = s.x;
    const d = place(seed, slotx);
    const got = Object.fromEntries(blocksOf(d).map(b => [b.id, b.x]));
    rec.samples.push({ order: o.join(' '), x0, feats: sc.feats, kept: sc.lay.every(s => got[s.b.id] === s.x), ok: d.ok, by: d.by, belts: d.belts, plateBelts: d.plateBelts, walk: d.walk, links: d.ls.length, out: d.out });
    require('fs').writeFileSync(outFile, JSON.stringify(rec));
  }
}
const nSample = flag('--sample'), outFile = flag('--out');
if (nSample) { for (const sd of seeds) sample(sd, Number(nSample), outFile.replace('<seed>', sd)); process.exit(0); }
const rows = seeds.map(run);
if (json) console.log(JSON.stringify(rows, null, 1));
else for (const r of rows) {
  console.log(`\nmap ${r.seed}: base ${r.base.ok ? 'stands' : 'NO ' + JSON.stringify(r.base.by)}  belts ${r.base.belts}  plate ${r.base.plateBelts}  walk ${r.base.walk}`);
  console.log(`  ${r.base.xs}`);
  if (r.skip) { console.log('  skipped: ' + r.skip); continue; }
  console.log(`  held x ${r.hold[0]}..${r.hold[2]}, ${r.permutations} blocks, ${r.orders} orders to look at (of ${[1, 2, 3, 4, 5, 6].slice(0, r.permutations).reduce((a, b) => a * b, 1)}), ${r.ms} ms`);
  for (const t of r.tries)
    console.log(`  ${t.order.padEnd(22)} cost ${String(t.cost).padStart(6)} (ore ${t.ore.toFixed(0)}, crossing ${t.cross}, copper unpaired ${t.pair})  ${t.ok ? 'stands' : 'NO ' + JSON.stringify(t.by)}  belts ${t.belts}  plate ${t.plateBelts}  walk ${t.walk}${t.ok ? '' : '\n      ' + t.fails.join('\n      ')}${t.kept ? '' : '\n      wanted ' + t.at + '\n      got    ' + t.got}`);
}
