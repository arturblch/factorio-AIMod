#!/usr/bin/env node
/*
  The base planner without the page: every map of data.js placed in each orientation
  asked, with what report() says of the last stage.

    node tools/planner/check-maps.js [orient ...] [--mirror] [--seed <seed>] [--json]

  orient: S W N E (default S, the mod's default; "auto" = the four, the best kept as the page does).
  planner.js runs as it is in the page, with the page's elements stubbed. With the lines running south
  (the game's plan in the map: build-maps.js) the planner is held against the game: how many blueprints of
  its plan stand where the planner puts them, and which don't.
*/
'use strict';
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const args = process.argv.slice(2);
const flag = n => { const i = args.indexOf(n); return i < 0 ? null : args.splice(i, 2)[1]; };
const json = args.includes('--json'); if (json) args.splice(args.indexOf('--json'), 1);
const mirror = args.includes('--mirror'); if (mirror) args.splice(args.indexOf('--mirror'), 1);
const onlySeed = flag('--seed');
const orients = args.length ? args : ['S'];

const dir = __dirname;
const dataSrc = fs.readFileSync(path.join(dir, 'data.js'), 'utf8');
const plannerSrc = fs.readFileSync(path.join(dir, 'planner.js'), 'utf8');
const blueprintsSrc = fs.readFileSync(path.join(dir, 'blueprints.js'), 'utf8');
const chipSrc = fs.readFileSync(path.join(dir, 'chip.js'), 'utf8');
const layeredSrc = fs.readFileSync(path.join(dir, 'layered.js'), 'utf8');

// anything the page code touches: a function that returns itself, 0 as a number, '' as a string
function stub() {
  const f = function () { return p; };
  const p = new Proxy(f, {
    get: (t, k) => k === Symbol.toPrimitive ? (hint => hint === 'number' ? 0 : '') : k === 'length' ? 0 : k in t && k !== 'call' && k !== 'apply' ? t[k] : p,
    set: () => true, apply: () => p, construct: () => p,
  });
  return p;
}
function load(seed) {
  const store = new Map();
  const ctx = {
    console, Math, JSON, Map, Set, Array, Object, Number, String, Int32Array, Uint8Array, Date, Infinity, NaN, Symbol, Proxy, URLSearchParams,
    location: { search: '?seed=' + seed },
    localStorage: { getItem: k => store.get(k) ?? null, setItem: (k, v) => store.set(k, String(v)), removeItem: k => store.delete(k) },
    document: stub(), navigator: stub(), alert: () => {}, confirm: () => true, devicePixelRatio: 1,
    addEventListener: () => {}, requestAnimationFrame: () => {},
  };
  ctx.window = ctx;
  vm.createContext(ctx);
  vm.runInContext(dataSrc, ctx);
  vm.runInContext(blueprintsSrc, ctx, { filename: 'blueprints.js' });
  vm.runInContext(chipSrc, ctx, { filename: 'chip.js' });
  vm.runInContext(layeredSrc, ctx, { filename: 'layered.js' });
  vm.runInContext(plannerSrc, ctx, { filename: 'planner.js' });
  return ctx;
}

// The planner's placement in `ctx` against the plan the game made on this map (maps.json `game`).
function againstGame(ctx) {
  const run = e => JSON.parse(vm.runInContext(`JSON.stringify(${e})`, ctx));
  const game = run('MAP.game || null');
  if (!game) return null;
  const mine = run('Object.fromEntries(SLOTS.map(s => [s.id, plan.at[s.id] ? [plan.at[s.id].x, plan.at[s.id].y] : null]))');
  const at = c => c.x == null ? '-' : c.x + ',' + c.y;
  const differ = [];
  for (const c of game.cells) {
    const p = mine[c.id];
    if ((p ? p.join(',') : '-') !== at(c)) differ.push(`${c.id} ${c.name}: game ${at(c)}, planner ${p ? p.join(',') : '-'}`);
  }
  const net = n => `${n.o}>${n.t}|${n.item}${n.tiles != null ? ' ' + n.tiles : ' no way'}`;
  const nets = new Set(run('(plan.routes || []).map(r => ({ o: r.o, t: r.t, item: r.item, tiles: r.tiles && r.tiles.length }))').map(net));
  return { cells: game.cells.length, same: game.cells.length - differ.length, differ,
    nets: game.nets.length, sameNets: game.nets.filter(n => nets.has(net(n))).length };
}

module.exports = { load, againstGame };
if (require.main === module) main();
function main() {
const D = (() => { const c = { window: {} }; vm.createContext(c); vm.runInContext(dataSrc, c); return c.window.PLANNER_DATA; })();
const rows = [];
for (const seed of Object.keys(D.maps)) {
  if (onlySeed && seed !== onlySeed) continue;
  for (const o of orients) {
    const ctx = load(seed), t0 = Date.now();
    let r;
    if (o === 'auto') {
      vm.runInContext(`plan.orientAuto = true; plan.mirrorAuto = false; pickBest(${mirror});`, ctx);
      r = vm.runInContext(`report(plan.orient, plan.mirror)`, ctx);
    } else r = vm.runInContext(`placeAllIn(${JSON.stringify(o)}, ${mirror})`, ctx);
    const game = r.o === 'S' && !r.m ? againstGame(ctx) : null;
    rows.push({ seed, ...r, game, ms: Date.now() - t0 });
  }
}
if (json) { console.log(JSON.stringify(rows, null, 1)); return; }
const cols = [['seed', 'seed'], ['o', 'lines'], ['placed', 'placed'], ['total', 'of'], ['missing', 'no place'], ['bad', 'faults'],
  ['links', 'belts'], ['belts', 'tiles'], ['wl', 'flow x tiles'], ['ug', 'undergr.'], ['noway', 'unfed heads'], ['pairs', 'no-way pairs'], ['plates', 'smelt Fe/Cu'], ['onBelt', 'on belt'], ['chest', 'chests'],
  ['takers', 'takers got/want Fe · Cu'], ['walk', 'walk'], ['hand', 'refuel/min'], ['ms', 'ms']];
const fmt = v => typeof v === 'number' ? (Number.isInteger(v) ? String(v) : v.toFixed(1)) : String(v);
const table = [cols.map(c => c[1]), ...rows.map(r => cols.map(c => fmt(r[c[0]])))];
const w = cols.map((c, k) => Math.max(...table.map(row => row[k].length)));
for (const row of table) console.log(row.map((v, k) => v.padEnd(w[k])).join('  '));
for (const r of rows) if (r.nowayList.length) console.log(`${r.seed} ${r.o}: no way ${r.nowayList.join('; ')}`);
for (const r of rows) if (r.game) {
  const g = r.game;
  console.log(`${r.seed}: against the game's plan: ${g.same} of ${g.cells} blueprints on the same spot, ${g.sameNets} of ${g.nets} belts the same`);
  for (const d of g.differ) console.log('  ' + d);
}
}
