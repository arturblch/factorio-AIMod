#!/usr/bin/env node
/*
  What it costs the plan of the base to keep ground for growth past the end of the order (rule 7 of the root CLAUDE.md).

    node tools/planner/keep-room.js [--seed <seed>]      one map (up to a minute), or all of them at once

  The order is changed in memory only: a stage's `reserve` gets bare names (ground kept for nobody, never built), the whole
  base is placed as verdict.js does it, and a line is told for each try: the verdict, belt tiles, the walk, how many of the
  kept cells have a spot, and the free 44 x 54 or 54 x 44 rectangle nearest to the furnaces and the labs in the plan made (the players'
  empty quarter; no water, ore, building or belt in it). TRIES holds what is kept and at which stage; the counts are what
  `make-order.js --rate` said rocket-silo was short of on 2026-12-23 (power: the three rows it was short of, and the three
  taken out of the order the same day). The plan's geometry only: nothing of the game.
  Results: research_notes/Блоки реплея и причины расстановки/data/keep-room.txt
*/
'use strict';
const vm = require('vm'), fs = require('fs'), path = require('path'), { execFile } = require('child_process');
const { load } = require('./check-maps.js');
const LABS = { 'steel-processing/5': ['LabColumn', 13] }, POWER = { 'engines': ['SteamPowerRow8', 3] }, IRON = { 'engines': ['IronDrillPair', 1, 'IronFurnaceLine', 1] };
const TRIES = { base: [], labs: [LABS], power: [POWER], iron: [IRON], all: [LABS, POWER, IRON] };
const QUARTER = [[44, 54], [54, 44]];

// runs inside the planner's page code
function measure(sizes) {
  const v = verdict(), r = report('S', false), kept = SLOTS.filter(s => s.reserve), m = PLAN.map, W = m.w + 1, S = new Int32Array(W * (m.h + 1));
  const taken = k => m.water[k] || m.blocked[k] || m.ore[k] || [m.bld, m.use, m.prt].some(l => l[k] && l[k].length);
  for (let y = 0; y < m.h; y++) for (let x = 0; x < m.w; x++) S[(y + 1) * W + x + 1] = (taken(y * m.w + x) ? 0 : 1) + S[y * W + x + 1] + S[(y + 1) * W + x] - S[y * W + x];
  const box = n => { const q = SLOTS.filter(s => n.test(s.name) && !s.reserve && plan.at[s.id] && PLAN.cell[s.id]).map(s => { const a = plan.at[s.id], h = PLAN.cell[s.id].shape; return [a.x, a.y, a.x + h.w - 1, a.y + h.h - 1]; }); return [0, 1, 2, 3].map(i => Math[i < 2 ? 'min' : 'max'](...q.map(b => b[i]))); };
  const gap = (a, b) => Math.max(0, a[0] - b[2], b[0] - a[2]) + Math.max(0, a[1] - b[3], b[1] - a[3]), F = box(/FurnaceLine|ColumnLine/), L = box(/LabColumn/);
  let best = null;
  for (const [w, h] of sizes) for (let y = 0; y + h <= m.h; y++) for (let x = 0; x + w <= m.w; x++) {
    if (S[(y + h) * W + x + w] - S[y * W + x + w] - S[(y + h) * W + x] + S[y * W + x] < w * h) continue;
    const b = [x + m.x0, y + m.y0, x + m.x0 + w - 1, y + m.y0 + h - 1], f = gap(b, F), l = gap(b, L); if (!best || f + l < best.f + best.l) best = { b, f, l };
  }
  return JSON.stringify({ ok: v.ok, by: v.by, belts: r.belts, walk: Math.round(r.walk), best, kept: kept.map(s => s.name + '@' + (plan.at[s.id] ? plan.at[s.id].x + ',' + plan.at[s.id].y : '-')) });
}
function run(seed) {
  for (const [name, adds] of Object.entries(TRIES)) {
    const c = load(seed), stages = JSON.parse(vm.runInContext('JSON.stringify(STAGES)', c));
    for (const [id, a] of adds.flatMap(o => Object.entries(o))) {
      const s = stages.find(s => s.id === id); if (!s) throw new Error('no stage ' + id + ' in the order: set TRIES anew');
      const r = s.reserve = [...(s.reserve || [])];
      // beside the cells of the same name kept already, so that they stand as one row
      for (let i = 0; i < a.length; i += 2) { const at = r.findIndex(q => q.name === a[i]); r.splice(at < 0 ? r.length : at + 1, 0, ...Array(a[i + 1]).fill(a[i])); }
    }
    vm.runInContext(`STAGES.length = 0; STAGES.push(...${JSON.stringify(stages)}); placeAllIn('S', false)`, c);
    const o = JSON.parse(vm.runInContext(`(${measure})(${JSON.stringify(QUARTER)})`, c)), q = o.best;
    console.log(`${seed} ${name.padEnd(5)} | ${o.ok ? 'stands' : 'does not stand ' + JSON.stringify(o.by)} | belts ${o.belts}, walk ${o.walk} | kept ${o.kept.filter(k => !k.endsWith('@-')).length} of ${o.kept.length} | quarter ${q ? `[${q.b}], ${q.f} from the furnaces, ${q.l} from the labs` : 'none'}`);
    if (o.kept.length) console.log('    ' + o.kept.join(' '));
  }
}
const i = process.argv.indexOf('--seed');
if (i >= 0) run(process.argv[i + 1]);
else {
  const c = { window: {} }; vm.createContext(c); vm.runInContext(fs.readFileSync(path.join(__dirname, 'data.js'), 'utf8'), c);
  for (const seed of Object.keys(c.window.PLANNER_DATA.maps)) execFile(process.execPath, [__filename, '--seed', seed], (e, out, err) => { console.log(out + (e ? err : '')); if (e) process.exitCode = 1; });
}
