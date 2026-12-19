#!/usr/bin/env node
/*
  How far the consumers of the furnaces' plates stand from the line of a furnace column's plate output
  (the replay's table: x offset from the nearest column, depth along the lines from the wall's exit edge).

    node tools/planner/align.js [--seed <seed>] [--mirror] [--json] [--tol <tiles>] [--list]

  Lines run south (the mod's default). Everything of every stage is placed at once (placeAllIn, as verdict.js does).
  Per map:
    plate belts   belt tiles of every net that carries iron, copper or steel plate (a pass-through assembler's
                  belt on to the next counts: it carries plates)
    walk          report().walk, as the page counts it (centre to centre in the plan's order)
    verdict       verdict(): stands or not, rules failed
    in line       share of the consumers whose plate head is within `tol` (2) tiles in x of the nearest output
                  port of a furnace column of the same plate; consumers = every placed blueprint that takes a
                  plate by belt and is not a furnace block; one row per (blueprint, plate)
  Per blueprint: n, median dx (signed: head x - port x of the nearest column of that plate), median |dx|,
  median depth (head y - the wall's exit edge, the median y of the column ports), the share in line, and the
  same for the column the plan's belt comes from (`wired`, where a belt joins the head; stacked copies lay none).
  `--list` prints every consumer. The numbers before a change are written to .claude/runs/align-<tag>.txt by hand.
*/
'use strict';
const vm = require('vm');
const { load } = require('./check-maps.js');

const args = process.argv.slice(2);
const flag = n => { const i = args.indexOf(n); return i < 0 ? null : args.splice(i, 2)[1]; };
const has = n => { const i = args.indexOf(n); if (i >= 0) args.splice(i, 1); return i >= 0; };
const json = has('--json'), mirror = has('--mirror'), list = has('--list');
const onlySeed = flag('--seed'), tol = Number(flag('--tol') || 2);
// --set KEY=VAL (any number): chip.js constants for the run, e.g. --set LINE_BONUS=10
const sets = [], cport = flag('--copper-port'), iport = flag('--iron-port'), packc = flag('--pack-copper');
for (let i; (i = args.indexOf('--set')) >= 0;) sets.push(args.splice(i, 2)[1]);
const PLATES = ['iron-plate', 'copper-plate', 'steel-plate'];

const seeds = (() => {
  const c = { window: {} };
  vm.createContext(c);
  vm.runInContext(require('fs').readFileSync(require('path').join(__dirname, 'data.js'), 'utf8'), c);
  return Object.keys(c.window.PLANNER_DATA.maps);
})().filter(s => !onlySeed || s === onlySeed);

const med = a => { if (!a.length) return null; const s = [...a].sort((x, y) => x - y), m = s.length >> 1; return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2; };

// Taken in the page's context: slots with their spot, ports by item, and the links of the last stage.
const PROBE = `JSON.stringify((function () {
  const last = STAGES.length - 1;
  const slots = SLOTS.filter(s => plan.at[s.id] && s.from <= last && last < s.until).map(s => {
    const sh = shapeOf(s), bp = bpOf(s), a = plan.at[s.id];
    return { id: s.id, name: s.name, x: a.x, y: a.y, w: sh.w, h: sh.h, takes: bp.takes || [], sends: bp.sends || [], pin: sh.byItem.in, pout: sh.byItem.out };
  });
  const ls = links(last).filter(l => !l.failed).map(l => ({ o: l.o.id, t: l.t.id, item: l.item, d: l.tiles.length }));
  const r = report('S', ${mirror}), v = verdict();
  return { slots, ls, walk: r.walk, belts: r.belts, ok: v.ok, by: v.by };
})())`;

function measure(seed) {
  const ctx = load(seed);
  for (const kv of sets) { const [k, v] = kv.split('='); vm.runInContext(`Chip.C.${k} = ${Number(v)}`, ctx); }
  // (experiments, the geometry of the block not touched: the plate output of the furnace blocks, the copper head of PackStation)
  if (cport !== null || iport !== null || packc !== null) vm.runInContext(`(() => { const orig = Blueprints.shape; const cp = ${cport}, ip = ${iport}, pk = ${packc};
    Blueprints.shape = function (bp, r) { const sh = orig.apply(this, arguments); const o = sh.ports && sh.ports.out;
      if (o && sh.takes.some(i => /-ore\$/.test(i))) {
        if (cp !== null && o['copper-plate']) o['copper-plate'] = { ...o['copper-plate'], x: cp };
        if (ip !== null && o['iron-plate']) o['iron-plate'] = { ...o['iron-plate'], x: ip };
      }
      const pi = sh.ports && sh.ports.in;
      if (pk !== null && pi && pi['copper-plate'] && pi['iron-plate'] && pi['copper-plate'].x === 1 && pi['iron-plate'].x === 0 && sh.takes.includes('inserter')) {
        pi['copper-plate'] = { ...pi['copper-plate'], x: pk }; if (o['copper-plate']) o['copper-plate'] = { ...o['copper-plate'], x: pk };
      }
      return sh; }; })()`, ctx);
  vm.runInContext(`placeAllIn('S', ${mirror})`, ctx);
  const d = JSON.parse(vm.runInContext(PROBE, ctx));
  const byId = Object.fromEntries(d.slots.map(s => [s.id, s]));
  const isOre = i => /-ore$/.test(i) || i === 'coal';
  // a furnace column: takes ore, hands plates out at a port
  const columns = d.slots.filter(s => s.takes.some(i => /-ore$/.test(i)) && PLATES.some(p => s.pout[p]));
  const port = (s, item, kind) => { const p = s[kind][item]; return p ? { x: s.x + p[0], y: s.y + p[1] } : null; };
  const colPorts = {};
  for (const p of PLATES) colPorts[p] = columns.filter(c => c.pout[p]).map(c => ({ id: c.id, name: c.name, ...port(c, p, 'pout') }));
  const edge = med(Object.values(colPorts).flat().map(c => c.y));
  // the column a belt of `item` into slot t comes from, through pass-through assemblers
  const inLink = {};
  for (const l of d.ls) inLink[l.t + '|' + l.item] = l;
  const source = (id, item, hops = 0) => {
    const l = inLink[id + '|' + item];
    if (!l || hops > 40) return null;
    const o = byId[l.o];
    if (o && columns.includes(o)) return o;
    return o ? source(o.id, item, hops + 1) : null;
  };
  const rows = [];
  for (const s of d.slots) {
    if (columns.includes(s)) continue;
    for (const item of s.takes) {
      if (!PLATES.includes(item) || !s.pin[item]) continue;
      const h = port(s, item, 'pin'), cols = colPorts[item];
      if (!cols.length) continue;
      const near = cols.reduce((b, c) => Math.abs(c.x - h.x) < Math.abs(b.x - h.x) ? c : b);
      const wired = source(s.id, item);
      const wp = wired ? port(wired, item, 'pout') : null;
      rows.push({ id: s.id, name: s.name, item, hx: h.x, hy: h.y, dx: h.x - near.x, near: near.id, depth: h.y - edge,
        wiredDx: wp ? h.x - wp.x : null, wired: wired ? wired.id : null });
    }
  }
  const plateBelts = d.ls.filter(l => PLATES.includes(l.item)).reduce((n, l) => n + l.d, 0);
  const byName = {};
  for (const r of rows) (byName[r.name + ' ' + r.item.replace('-plate', '')] = byName[r.name + ' ' + r.item.replace('-plate', '')] || []).push(r);
  const groups = Object.entries(byName).map(([k, a]) => ({
    key: k, n: a.length, dxMed: med(a.map(r => r.dx)), absMed: med(a.map(r => Math.abs(r.dx))), depthMed: med(a.map(r => r.depth)),
    inLine: a.filter(r => Math.abs(r.dx) <= tol).length,
    wiredN: a.filter(r => r.wiredDx !== null).length, wiredAbsMed: med(a.filter(r => r.wiredDx !== null).map(r => Math.abs(r.wiredDx))),
  })).sort((a, b) => a.depthMed - b.depthMed);
  return {
    seed, ok: d.ok, by: d.by, walk: d.walk, belts: d.belts, plateBelts, columns: columns.length, edge,
    wiredN: rows.filter(r => r.wiredDx !== null).length, wiredIn: rows.filter(r => r.wiredDx !== null && Math.abs(r.wiredDx) <= tol).length,
    consumers: rows.length, inLine: rows.filter(r => Math.abs(r.dx) <= tol).length,
    absMed: med(rows.map(r => Math.abs(r.dx))), groups, rows,
  };
}

const res = seeds.map(measure);
if (json) { console.log(JSON.stringify(res)); process.exit(0); }
const f = (v, n = 1) => v === null || v === undefined ? '-' : Number.isInteger(v) ? String(v) : v.toFixed(n);
for (const r of res) {
  console.log(`\nmap ${r.seed}: ${r.ok ? 'STANDS' : 'DOES NOT STAND ' + JSON.stringify(r.by)}   plate belts ${r.plateBelts}   all belts ${r.belts}   walk ${r.walk}`);
  console.log(`  ${r.columns} furnace columns, wall exit edge y=${f(r.edge)}; ${r.consumers} plate takes, ${r.inLine} within ${tol} tiles (${Math.round(100 * r.inLine / Math.max(1, r.consumers))} %), median |dx| ${f(r.absMed)}`);
  console.log('  ' + 'consumer'.padEnd(34) + 'n'.padStart(3) + 'med dx'.padStart(8) + 'med|dx|'.padStart(9) + 'depth'.padStart(7) + 'in line'.padStart(9) + 'wired|dx|'.padStart(11));
  for (const g of r.groups)
    console.log('  ' + g.key.padEnd(34) + String(g.n).padStart(3) + f(g.dxMed).padStart(8) + f(g.absMed).padStart(9) + f(g.depthMed).padStart(7) +
      `${g.inLine}/${g.n}`.padStart(9) + (g.wiredN ? `${f(g.wiredAbsMed)} (${g.wiredN})` : '-').padStart(11));
  if (list) for (const x of r.rows) console.log(`    ${x.id.padEnd(22)} ${x.name.padEnd(20)} ${x.item.padEnd(13)} head ${x.hx},${x.hy}  dx ${x.dx}  depth ${x.depth}  near ${x.near}  wired ${x.wired || '-'} ${x.wiredDx === null ? '' : x.wiredDx}`);
}
if (res.length > 1) {
  const t = k => res.reduce((n, r) => n + r[k], 0);
  console.log(`\nall maps: plate belts ${res.map(r => r.plateBelts).join(' / ')}  walk ${res.map(r => r.walk).join(' / ')}  in line ${res.map(r => r.inLine + '/' + r.consumers).join(' / ')}  (${Math.round(100 * t('inLine') / Math.max(1, t('consumers')))} % of ${t('consumers')})`);
  console.log('in line by the column the belt comes from (wired): ' + res.map(r => r.wiredIn + '/' + r.wiredN).join(' / ') + '  (' + Math.round(100 * t('wiredIn') / Math.max(1, t('wiredN'))) + ' % of ' + t('wiredN') + ')');
  console.log('verdict: ' + res.map(r => `${r.seed} ${r.ok ? 'stands' : 'no'}`).join(', '));
}
