#!/usr/bin/env node
/*
  Where the plan puts the steel of R51 (SteelDrills + SteelSmelter) and the furnace wall's other blocks, and the belts
  that join them: one line a cell, then each belt into or out of a steel cell with its length.

    node tools/planner/steel-check.js [--seed <seed>] [--orient S|W|N|E] [--mirror]
*/
'use strict';
const vm = require('vm');
const { load } = require('./check-maps.js');

const args = process.argv.slice(2);
const flag = n => { const i = args.indexOf(n); return i < 0 ? null : args.splice(i, 2)[1]; };
const mirror = args.includes('--mirror');
const onlySeed = flag('--seed'), orient = flag('--orient') || 'S';
const WALL = /FurnaceLine|Steel|Smelter|DrillPair/;

const seeds = (() => {
  const c = { window: {} };
  vm.createContext(c);
  vm.runInContext(require('fs').readFileSync(require('path').join(__dirname, 'data.js'), 'utf8'), c);
  return Object.keys(c.window.PLANNER_DATA.maps);
})().filter(s => !onlySeed || s === onlySeed);

for (const seed of seeds) {
  const ctx = load(seed);
  vm.runInContext(`placeAllIn(${JSON.stringify(orient)}, ${mirror})`, ctx);
  const r = JSON.parse(vm.runInContext(`JSON.stringify({
    slots: SLOTS.map(s => ({ id: s.id, name: s.name || (s.bp && s.bp.name), at: plan.at[s.id] || null,
      w: s.res && s.res.shape ? s.res.shape.w : undefined })),
    routes: (plan.routes || []).map(r => ({ o: r.o, t: r.t, item: r.item, n: r.tiles ? r.tiles.length : null,
      ug: r.tiles ? r.tiles.filter(t => t[3] === 'i').length : 0 })),
    hold: (typeof PLAN !== 'undefined' && PLAN.wall) ? PLAN.wall : null,
    landing: (typeof D !== 'undefined' && D.maps && D.maps[${JSON.stringify(seed)}]) ? D.maps[${JSON.stringify(seed)}].landing || null : null,
  })`, ctx));
  console.log(`seed ${seed} (lines ${orient}${mirror ? ', mirrored' : ''})`);
  const steel = new Set();
  for (const s of r.slots) {
    if (!WALL.test(s.name || '')) continue;
    if (/Steel/.test(s.name)) steel.add(s.id);
    console.log(`  ${String(s.id).padEnd(34)} ${String(s.name).padEnd(20)} ${s.at ? `at ${s.at.x}, ${s.at.y}` : 'NOT PLACED'}`);
  }
  for (const rt of r.routes) {
    if (!steel.has(rt.o) && !steel.has(rt.t)) continue;
    console.log(`  belt ${rt.item}: ${rt.o} > ${rt.t}: ${rt.n === null ? 'NO WAY' : rt.n + ' tiles' + (rt.ug ? `, ${rt.ug} underground` : '')}`);
  }
}
