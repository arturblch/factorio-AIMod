#!/usr/bin/env node
/*
  Picks the order and the type of the blue science blueprints by the plan of the base, outside the game:

    node tools/planner/choose.js [--seed <seed>] [--orient S|W|N|E]            one map, JSON lines to stdout
    node tools/planner/choose.js --table <file> <file> ...                    ranks what those runs wrote

  A candidate is a way to build the stages R94 (engines), R92 (advanced circuits) and R95 (blue science):
    - order: the six orders of the three stages (the order of building is the order of the plan: the walk is counted
      along it, and a stage placed earlier takes the better spot);
    - type of R95: four `BlueScienceLine` (one machine each, copies stacked straight) or two `BlueScienceLine2` (a
      machine either side of one pair of belts).
  Each is placed on the map as the game places everything at once (placeAllIn, as verdict.js does) and measured:
    fails    the verdict's faults, all rules (what the base already fails on every map counts the same in every candidate)
    newBelts belt tiles of the nets that start or end in the three stages (the stacked copies lay none between them)
    belts    all belt tiles, ug the pairs of underground belts, noway the pairs with no way
    walk     how far the bot walks between the spots it builds on, in the order of the plan, from the landing
  Only the plan of the base speaks here: nothing of how fast the stages produce (the packs a minute) or what holds
  them in the game; see docs/blue-science.md for what a choice by this alone leaves open.
*/
'use strict';
const vm = require('vm');
const fs = require('fs');
const { load } = require('./check-maps.js');

const args = process.argv.slice(2);
const flag = n => { const i = args.indexOf(n); return i < 0 ? null : args.splice(i, 2)[1]; };
const onlySeed = flag('--seed'), orient = flag('--orient') || 'S';

const STAGE_IDS = ['R94', 'R92', 'R95'];
const TYPES = {
  'four lines': ['BlueScienceLine', 'BlueScienceLine', 'BlueScienceLine', 'BlueScienceLine'],
  'two on both sides': ['BlueScienceLine2', 'BlueScienceLine2'],
};
const ORDERS = [
  ['R94', 'R92', 'R95'], ['R92', 'R94', 'R95'], ['R94', 'R95', 'R92'],
  ['R92', 'R95', 'R94'], ['R95', 'R94', 'R92'], ['R95', 'R92', 'R94'],
];

if (args[0] === '--table') { table(args.slice(1)); return; }

const seeds = (() => {
  const c = { window: {} };
  vm.createContext(c);
  vm.runInContext(fs.readFileSync(require('path').join(__dirname, 'data.js'), 'utf8'), c);
  return Object.keys(c.window.PLANNER_DATA.maps);
})().filter(s => !onlySeed || s === onlySeed);

for (const seed of seeds) {
  const ctx = load(seed);
  // the stages as the data has them, to put back in each candidate's order
  const original = JSON.parse(vm.runInContext('JSON.stringify(STAGES)', ctx));
  const at = original.findIndex(s => s.id === STAGE_IDS[0] || s.id === STAGE_IDS[1] || s.id === STAGE_IDS[2]);
  for (const [typeName, science] of Object.entries(TYPES)) {
    for (const order of ORDERS) {
      const t0 = Date.now();
      const stages = original.filter(s => !STAGE_IDS.includes(s.id));
      const mine = Object.fromEntries(original.filter(s => STAGE_IDS.includes(s.id)).map(s => [s.id, { ...s }]));
      mine.R95.build = science;
      stages.splice(at, 0, ...order.map(id => mine[id]));
      vm.runInContext(`STAGES.length = 0; STAGES.push(...${JSON.stringify(stages)});`, ctx);
      vm.runInContext(`placeAllIn(${JSON.stringify(orient)}, false)`, ctx);
      const out = JSON.parse(vm.runInContext(`(function () {
        const v = verdict(), r = report(${JSON.stringify(orient)}, false), last = STAGES.length - 1;
        const mine = id => /^R(92|94|95)#/.test(id || '');
        const ls = links(last).filter(l => !l.failed);
        const newBelts = ls.filter(l => mine(l.o && l.o.id) || mine(l.t && l.t.id)).reduce((n, l) => n + l.d, 0);
        const placed = SLOTS.filter(s => /^R(92|94|95)#/.test(s.id) && plan.at[s.id]).length;
        const total = SLOTS.filter(s => /^R(92|94|95)#/.test(s.id)).length;
        return JSON.stringify({ fails: v.fails.length, by: v.by, belts: r.belts, ug: r.ug, noway: r.noway, walk: r.walk, newBelts, placed, total });
      })()`, ctx));
      console.log(JSON.stringify({ seed, type: typeName, order: order.join('>'), ms: Date.now() - t0, ...out }));
    }
  }
}

// ---- ranking: per map, a candidate's rank on each measure (fewer is better), summed over maps and measures
function table(files) {
  const rows = [];
  for (const f of files) for (const line of fs.readFileSync(f, 'utf8').split('\n')) if (line.trim()[0] === '{') rows.push(JSON.parse(line));
  const bySeed = {};
  for (const r of rows) (bySeed[r.seed] = bySeed[r.seed] || []).push(r);
  const measures = ['fails', 'noway', 'newBelts', 'ug', 'walk'];
  const score = {};
  for (const [seed, list] of Object.entries(bySeed)) {
    console.log(`\nмап ${seed}`);
    console.log('  type'.padEnd(26) + 'order'.padEnd(16) + measures.map(m => m.padStart(9)).join('') + 'belts'.padStart(8) + '  placed');
    for (const m of measures) {
      const sorted = [...list].sort((a, b) => a[m] - b[m]);
      sorted.forEach(r => {
        const key = r.type + ' | ' + r.order;
        const rank = sorted.findIndex(s => s[m] === r[m]); // ties share the best rank
        score[key] = (score[key] || 0) + rank;
      });
    }
    for (const r of [...list].sort((a, b) => a.walk - b.walk)) {
      console.log(('  ' + r.type).padEnd(26) + r.order.padEnd(16) + measures.map(m => String(r[m]).padStart(9)).join('') +
        String(r.belts).padStart(8) + `  ${r.placed}/${r.total}`);
    }
  }
  console.log('\nсумма мест по картам и мерам (меньше лучше):');
  for (const [key, s] of Object.entries(score).sort((a, b) => a[1] - b[1])) console.log('  ' + String(s).padStart(4) + '  ' + key);
}
