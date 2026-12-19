#!/usr/bin/env node
/*
  Does the whole base stand on this map: one yes or no a map, with the rules that failed.

    node tools/planner/verdict.js [--seed <seed>] [--orient S|W|N|E] [--mirror] [--all] [--json]

  Everything of every stage is placed at once, as the game does when the bot is set up (Plan:place_all), and
  `verdict()` of planner.js is asked (its comment lists the rules; each is a count that must be 0). Exit code 0
  when every map asked passes, 1 when one fails, so it can gate a change to the plan, the blueprints or the order.
  Default: the lines running south, the four maps of data.js, the first 6 faults of each rule. --all: every fault.
*/
'use strict';
const vm = require('vm');
const { load } = require('./check-maps.js');

const args = process.argv.slice(2);
const flag = n => { const i = args.indexOf(n); return i < 0 ? null : args.splice(i, 2)[1]; };
const has = n => { const i = args.indexOf(n); if (i >= 0) args.splice(i, 1); return i >= 0; };
const selftest = has('--selftest'), json = has('--json'), all = has('--all'), mirror = has('--mirror');
const onlySeed = flag('--seed'), orient = flag('--orient') || 'S';

const seeds = (() => {
  const c = { window: {} };
  vm.createContext(c);
  vm.runInContext(require('fs').readFileSync(require('path').join(__dirname, 'data.js'), 'utf8'), c);
  return Object.keys(c.window.PLANNER_DATA.maps);
})().filter(s => !onlySeed || s === onlySeed);

const RULES = ['blueprints', 'placed', 'faults', 'overlap', 'terrain', 'belts', 'heads'];
if (selftest) { process.exitCode = runSelftest(); return; }
const rows = [];
for (const seed of seeds) {
  const ctx = load(seed), t0 = Date.now();
  vm.runInContext(`placeAllIn(${JSON.stringify(orient)}, ${mirror})`, ctx);
  const v = JSON.parse(vm.runInContext('JSON.stringify(verdict())', ctx));
  rows.push({ seed, orient, mirror, ...v, ms: Date.now() - t0 });
}
if (json) console.log(JSON.stringify(rows, null, 1));
else {
  for (const r of rows) {
    console.log(`${r.seed}: ${r.ok ? 'STANDS' : 'DOES NOT STAND'}  (lines ${r.orient}${r.mirror ? ', mirrored' : ''}, ${r.ms} ms)` +
      (r.ok ? '' : '  ' + RULES.filter(k => r.by[k]).map(k => `${k} ${r.by[k]}`).join(', ')));
    for (const k of RULES) {
      const list = r.fails.filter(f => f.rule === k);
      for (const f of all ? list : list.slice(0, 6)) console.log(`    ${k}: ${f.what}`);
      if (!all && list.length > 6) console.log(`    ${k}: ... ${list.length - 6} more (--all)`);
    }
  }
  console.log(rows.every(r => r.ok) ? 'ALL MAPS STAND' : `${rows.filter(r => !r.ok).length} of ${rows.length} maps do not stand`);
}
process.exitCode = rows.every(r => r.ok) ? 0 : 1;

// Each rule must be able to say no: the base of one map broken in one way at a time, and the rule that should
// catch it asked. A rule that cannot fail makes the verdict a rubber stamp.
function runSelftest() {
  const seed = onlySeed || '4';
  const cases = [
    ['blueprints', 'a stage names a blueprint the library lacks', `STAGES[0].build.push('NoSuchBlueprint')`],
    ['placed', 'a placed net blueprint taken off the map', `delete plan.at[SLOTS.find(s => plan.at[s.id] && PLAN.cell[s.id] && PLAN.cell[s.id].kind === 'net').id]`],
    ['faults', 'a blueprint moved onto another one',
      `(() => { const [a, b] = SLOTS.filter(s => plan.at[s.id] && s.from === 0 && s.until === Infinity && shapeOf(s).parts.some(p => !p.shared)).slice(0, 2); plan.at[b.id].x = plan.at[a.id].x; plan.at[b.id].y = plan.at[a.id].y; })()`],
    ['overlap', 'two buildings put on the same tiles with the plan\'s own check bypassed',
      `(() => { const [a, b] = SLOTS.filter(s => plan.at[s.id] && s.from === 0 && s.until === Infinity && shapeOf(s).parts.some(p => !p.shared)).slice(0, 2); plan.at[b.id].x = plan.at[a.id].x; plan.at[b.id].y = plan.at[a.id].y; })(); rebuildOcc(); SLOTS.forEach(s => { if (s.res) s.res.ok = true; })`],
    ['terrain', 'a building moved onto water, the plan\'s own check bypassed',
      `(() => { const m = PLAN.map; let w = null; for (let x = MAP.box[0]; x < MAP.box[2] && !w; x++) for (let y = MAP.box[1]; y < MAP.box[3] && !w; y++) if (m.water[m.key(x, y)]) w = [x, y]; const s = SLOTS.find(s => plan.at[s.id] && !modBp(s).power && !modBp(s).resource); plan.at[s.id].x = w[0]; plan.at[s.id].y = w[1]; })(); rebuildOcc(); SLOTS.forEach(s => { if (s.res) s.res.ok = true; })`],
    ['belts', 'a belt taken out of the plan\'s routes', `(() => { const r = plan.routes.find(r => r.tiles && SLOT[r.o] && SLOT[r.t] && SLOT[r.t].until === Infinity); r.tiles = null; })()`],
    ['heads', 'a belt dropped from the plan\'s routes with its pair', `plan.routes.splice(plan.routes.findIndex(r => r.tiles && SLOT[r.t] && SLOT[r.t].until === Infinity), 1)`],
  ];
  let bad = 0;
  const base = load(seed);
  vm.runInContext(`placeAllIn('S', false)`, base);
  const v0 = JSON.parse(vm.runInContext('JSON.stringify(verdict().by)', base));
  for (const [rule, what, mutate] of cases) {
    const ctx = load(seed);
    vm.runInContext(`placeAllIn('S', false)`, ctx);
    const before = JSON.parse(vm.runInContext('JSON.stringify(verdict().by)', ctx))[rule] || 0;
    let after;
    try {
      vm.runInContext(mutate, ctx);
      if (!/rebuildOcc/.test(mutate)) vm.runInContext('rebuildOcc()', ctx);
      after = JSON.parse(vm.runInContext('JSON.stringify(verdict().by)', ctx))[rule] || 0;
    } catch (e) { after = 'error: ' + e.message; }
    const caught = typeof after === 'number' && after > before;
    if (!caught) bad++;
    console.log(`${caught ? 'caught' : 'MISSED'}  ${rule.padEnd(10)} ${what}  (${before} -> ${after})`);
  }
  console.log(bad ? `${bad} rules did not catch their fault` : 'every rule catches its fault');
  return bad ? 1 : 0;
}
