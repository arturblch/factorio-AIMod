#!/usr/bin/env node
/*
  Where the labs stand in the plan, and what the ground kept for more of them costs the rest.

    node tools/planner/labs.js [--seed <seed>] [--reserve N] [--at <stage id>] [--set K=V] [--json]

  Lines run south. Everything is placed at once (placeAllIn, as verdict.js does). --reserve N puts N more `LabRow`
  (3 labs each, never built) into stage --at (default: the stage that builds the first labs), as the `reserve` field
  of an order's stage would. Per map: the plan's verdict, belts, walk, and for the labs:
    labs      labs standing at the last stage in blueprints that hold them (PackStation, RedScienceAtColumn, SteamPower,
              LabRow) and in the reserve
    rows      LabRow: where each stands (x, y) and how far from the centre of the other buildings that hold labs and from
              the landing
    field     the box the reserved rows fill, and its distance from the landing
*/
'use strict';
const vm = require('vm');
const { load } = require('./check-maps.js');

const args = process.argv.slice(2);
const flag = n => { const i = args.indexOf(n); return i < 0 ? null : args.splice(i, 2)[1]; };
const has = n => { const i = args.indexOf(n); if (i >= 0) args.splice(i, 1); return i >= 0; };
const json = has('--json');
const onlySeed = flag('--seed'), reserve = Number(flag('--reserve') || 0), at = flag('--at');
const sets = [];
for (let i; (i = args.indexOf('--set')) >= 0;) sets.push(args.splice(i, 2)[1]);

const seeds = (() => {
  const c = { window: {} };
  vm.createContext(c);
  vm.runInContext(require('fs').readFileSync(require('path').join(__dirname, 'data.js'), 'utf8'), c);
  return Object.keys(c.window.PLANNER_DATA.maps);
})().filter(s => !onlySeed || s === onlySeed);

const PROBE = `JSON.stringify((function () {
  const last = STAGES.length - 1, r = report('S', false), v = verdict();
  const stand = SLOTS.filter(s => plan.at[s.id] && s.from <= last && last < s.until);
  const labsIn = s => shapeOf(s).parts.filter(p => p.k === 'lab' && !p.shared).length;
  const cen = s => centre(s);
  const holdersAt = row => stand.filter(s => !s.reserve && s.name !== 'LabRow' && labsIn(s) > 0 && s.from <= row.from);
  const centreOf = list => list.length ? [list.reduce((a, s) => a + cen(s)[0], 0) / list.length, list.reduce((a, s) => a + cen(s)[1], 0) / list.length] : null;
  const holders = holdersAt({ from: Infinity }), hc = centreOf(holders);
  const rows = stand.filter(s => s.name === 'LabRow').map(s => { const h = centreOf(holdersAt(s)); return { id: s.id, reserve: !!s.reserve, x: plan.at[s.id].x, y: plan.at[s.id].y, w: shapeOf(s).w, h: shapeOf(s).h,
    toHolders: h ? Math.round(Math.hypot(cen(s)[0] - h[0], cen(s)[1] - h[1])) : null, toLanding: Math.round(Math.hypot(cen(s)[0], cen(s)[1])) }; });
  const unplaced = SLOTS.filter(s => s.name === 'LabRow' && !plan.at[s.id]).map(s => s.id);
  return { ok: v.ok, by: v.by, belts: r.belts, walk: r.walk,
    labs: { built: stand.filter(s => !s.reserve).reduce((a, s) => a + labsIn(s), 0), reserved: stand.filter(s => s.reserve).reduce((a, s) => a + labsIn(s), 0),
      holders: holders.map(s => s.name).reduce((m, n) => (m[n] = (m[n] || 0) + 1, m), {}) },
    holders: hc, rows, unplaced };
})())`;

function measure(seed) {
  const ctx = load(seed);
  for (const kv of sets) { const [k, v] = kv.split('='); vm.runInContext(`Chip.C.${k} = ${Number(v)}`, ctx); }
  if (reserve) {
    vm.runInContext(`(() => {
      const st = ${at ? `STAGE[${JSON.stringify(at)}]` : `STAGES.find(s => s.build.some(b => /^Lab/.test(b)))`};
      st.reserve = Array(${reserve}).fill('LabRow');
    })()`, ctx);
  }
  vm.runInContext(`placeAllIn('S', false)`, ctx);
  return { seed, ...JSON.parse(vm.runInContext(PROBE, ctx)) };
}

const res = seeds.map(measure);
if (json) { console.log(JSON.stringify(res)); process.exit(0); }
for (const r of res) {
  console.log(`\nmap ${r.seed}: ${r.ok ? 'STANDS' : 'DOES NOT STAND ' + JSON.stringify(r.by)}   belts ${r.belts}   walk ${r.walk}`);
  console.log(`  labs: ${r.labs.built} built + ${r.labs.reserved} reserved; in ${Object.entries(r.labs.holders).map(([k, v]) => v + ' ' + k).join(', ')}`);
  if (r.holders) console.log(`  centre of all the lab holders at the end: ${r.holders.map(Math.round).join(', ')}`);
  for (const w of r.rows) console.log(`  ${w.id.padEnd(8)} ${w.reserve ? 'reserved' : 'built   '} at ${w.x},${w.y}  ${w.w}x${w.h}  ${w.toHolders === null ? '' : w.toHolders + ' from the labs standing before it, '}${w.toLanding} from the landing`);
  if (r.unplaced.length) console.log(`  NO SPOT: ${r.unplaced.join(' ')}`);
}
