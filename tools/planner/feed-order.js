#!/usr/bin/env node
/*
  Whether what brings a block its belt stands before the block (rule 1 of the root CLAUDE.md), as the plan of the base leads the belts.

    node tools/planner/feed-order.js [--seed <seed>]      all maps at once, or one; exit code 1 when a block goes unfed

  make-order.js knows what a block takes and who makes it, not whose end the plan takes it from: a block passes its iron and
  copper on, and the next one is fed through it. (Seed 4, 2026-12-23: the engine lines stood 23 minutes without iron, as it came
  through the red circuit line, a stage written before theirs that waited for its research and was passed.) So the place in the
  list says nothing: a line for each belt whose sender's stage is not in the taker's `needs`, by itself or through another stage:
  `opening` when the taker is of the start (R..: it is fed by hand until the belt comes, which is meant), UNFED for any other.
  In one stage the blocks are built as listed.
*/
'use strict';
const vm = require('vm'), fs = require('fs'), path = require('path'), { execFile } = require('child_process');
const { load } = require('./check-maps.js'), { parseLua } = require('./lua-data.js');

// stage -> all the stages it waits for (orders.lua: planner data need not hold `needs`)
const WAITS = (() => {
  const needs = {}, all = {}, seq = v => Array.isArray(v) ? v : Object.values(v || {});
  for (const plan of Object.values(parseLua(fs.readFileSync(path.join(__dirname, '..', '..', 'blueprints', 'orders.lua'), 'utf8'))))
    for (const p of seq(plan)) for (const s of seq(p.stages)) needs[s.id || s.key] = seq(s.needs && s.needs.stages);
  const of = k => { if (!all[k]) { all[k] = new Set(); for (const n of needs[k] || []) { all[k].add(n); of(n).forEach(x => all[k].add(x)); } } return all[k]; };
  Object.keys(needs).forEach(of);
  return all;
})();

// runs inside the planner's page code
function links() {
  const stage = s => s.id.replace(/#\d+$/, ''), no = s => +s.id.replace(/^.*#/, '');
  return JSON.stringify(plan.routes.filter(r => SLOT[r.o] && SLOT[r.t] && !SLOT[r.o].reserve && !SLOT[r.t].reserve).map(r => {
    const a = SLOT[r.o], b = SLOT[r.t];
    return { from: a.id + ' ' + a.name, to: b.id + ' ' + b.name, item: r.item, a: stage(a), b: stage(b), na: no(a), nb: no(b), opening: /^R\d/.test(b.id) };
  }));
}
function run(seed) {
  const c = load(seed);
  vm.runInContext(`placeAllIn('S', false)`, c);
  const all = JSON.parse(vm.runInContext(`(${links})()`, c)), lost = all.filter(l => !WAITS[l.a] || !WAITS[l.b]);
  if (lost.length || !all.length) throw new Error(`${seed}: ${all.length} belts, ${lost.length} of stages not in the order`);
  const late = all.filter(l => l.a === l.b ? l.na > l.nb : !WAITS[l.b].has(l.a)), unfed = late.filter(l => !l.opening);
  console.log(`${seed}: ${all.length} belts, ${late.length} their taker does not wait for, ${unfed.length} UNFED`);
  for (const l of late) console.log(`    ${l.opening ? 'opening' : 'UNFED  '} ${l.to}: ${l.item} from ${l.from}`);
  if (unfed.length) process.exitCode = 1;
}
const i = process.argv.indexOf('--seed');
if (i >= 0) run(process.argv[i + 1]);
else {
  const c = { window: {} }; vm.createContext(c); vm.runInContext(fs.readFileSync(path.join(__dirname, 'data.js'), 'utf8'), c);
  for (const seed of Object.keys(c.window.PLANNER_DATA.maps)) execFile(process.execPath, [__filename, '--seed', seed], (e, out, err) => { console.log(out.trimEnd() + (err ? '\n' + err : '')); if (e) process.exitCode = 1; });
}
