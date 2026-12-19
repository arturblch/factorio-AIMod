#!/usr/bin/env node
/*
  Coefficients of the slot model from placings (2026-12-18): reads `.claude/runs/slots-sample-<seed>.json` (slots.js --sample)
  and fits   target = per-map constant + sum(coefficient * feature)   by ridge least squares.

    node tools/planner/slots-fit.js [--target cost|belts|walk] [--lambda 1] [--files a.json b.json ...]

  target `cost` = belt tiles + FAIL tiles for every net with no way or head with no belt (the verdict's counts), what the
  plan itself calls a failure. Checked leaving one map out: the coefficients of the other maps ranking this map's samples
  (rank correlation; and the real cost of the arrangement the fit puts first against the baseline's), because a fit that
  only describes the maps it was made from says nothing.
*/
'use strict';
const fs = require('fs');
const path = require('path');
const args = process.argv.slice(2);
const flag = n => { const i = args.indexOf(n); return i < 0 ? null : args.splice(i, 2)[1]; };
const target = flag('--target') || 'cost', lambda = Number(flag('--lambda') || 1), FAIL = Number(flag('--fail') || 150);
const dir = path.join(__dirname, '..', '..', '.claude', 'runs');
const files = fs.readdirSync(dir).filter(f => /^slots-sample-.*\.json$/.test(f)).map(f => path.join(dir, f));
const FEATS = ['ore', 'cross', 'pair', 'center', 'stEnd'];

const maps = files.map(f => JSON.parse(fs.readFileSync(f, 'utf8'))).filter(m => m.samples && m.samples.length);
const y = r => target === 'belts' ? r.belts : target === 'walk' ? r.walk
  : r.belts + FAIL * ((r.by && r.by.belts) || 0) + FAIL * ((r.by && r.by.heads) || 0) + FAIL * ((r.by && r.by.placed) || 0);
const baseY = m => y(m.base);

function solve(A, b) {
  const n = b.length, M = A.map((r, i) => [...r, b[i]]);
  for (let i = 0; i < n; i++) {
    let p = i;
    for (let r = i + 1; r < n; r++) if (Math.abs(M[r][i]) > Math.abs(M[p][i])) p = r;
    [M[i], M[p]] = [M[p], M[i]];
    for (let r = 0; r < n; r++) if (r !== i) { const f = M[r][i] / M[i][i]; for (let c = i; c <= n; c++) M[r][c] -= f * M[i][c]; }
  }
  return M.map((r, i) => r[n] / r[i]);
}
// the maps' own means taken off, then ridge over the shared coefficients
function fit(set) {
  const rows = [];
  for (const m of set) {
    const my = m.samples.reduce((s, r) => s + y(r), 0) / m.samples.length;
    const mf = FEATS.map(k => m.samples.reduce((s, r) => s + r.feats[k], 0) / m.samples.length);
    for (const r of m.samples) rows.push({ x: FEATS.map((k, i) => r.feats[k] - mf[i]), y: y(r) - my });
  }
  const n = FEATS.length, A = Array.from({ length: n }, () => new Array(n).fill(0)), b = new Array(n).fill(0);
  for (const r of rows) for (let i = 0; i < n; i++) { b[i] += r.x[i] * r.y; for (let j = 0; j < n; j++) A[i][j] += r.x[i] * r.x[j]; }
  for (let i = 0; i < n; i++) A[i][i] += lambda;
  return solve(A, b);
}
const rank = a => { const o = a.map((v, i) => [v, i]).sort((p, q) => p[0] - q[0]), r = new Array(a.length); o.forEach(([, i], k) => { r[i] = k; }); return r; };
const corr = (a, b) => { const n = a.length, ma = a.reduce((s, v) => s + v, 0) / n, mb = b.reduce((s, v) => s + v, 0) / n; let c = 0, va = 0, vb = 0; for (let i = 0; i < n; i++) { c += (a[i] - ma) * (b[i] - mb); va += (a[i] - ma) ** 2; vb += (b[i] - mb) ** 2; } return c / Math.sqrt(va * vb || 1); };

console.log(`target ${target}; ${maps.map(m => m.seed + ': ' + m.samples.length + ' samples').join(', ')}`);
const all = fit(maps);
console.log('coefficients (all maps): ' + FEATS.map((k, i) => `${k} ${all[i].toFixed(2)}`).join('   '));
console.log('\nper map: the baseline, the best and the worst of the samples (real), the arrangement the other maps\' fit puts first');
for (const m of maps) {
  const others = maps.filter(o => o !== m);
  const co = others.length ? fit(others) : all;
  const pred = m.samples.map(r => FEATS.reduce((s, k, i) => s + co[i] * r.feats[k], 0));
  const real = m.samples.map(y);
  const first = pred.indexOf(Math.min(...pred));
  const best = Math.min(...real), worst = Math.max(...real);
  const stands = m.samples.filter(r => r.ok).length;
  console.log(`  map ${String(m.seed).padEnd(10)} base ${Math.round(baseY(m))}${m.base.ok ? '' : ' (not standing)'}   samples best ${Math.round(best)} worst ${Math.round(worst)}  standing ${stands}/${m.samples.length}   ` +
    `rank corr ${corr(rank(pred), rank(real)).toFixed(2)}   fit's first ${Math.round(real[first])} (${m.samples[first].order} @${m.samples[first].x0})`);
}
