#!/usr/bin/env node
/*
  The maps the speedrun planner (speedrun.html) lays its graph on, from run records (`-Record` runs: their `map`
  lines hold the ore and water around the landing at the end of the run):

    node tools/planner/build-maps.js <out.json> <seed>=<record.jsonl> ...

  Writes {seed: {box, ore: {name: rows}, water: rows}} where rows are [y, x0, length] runs of tiles, so a map is
  small enough to load in the page.
*/
'use strict';
const fs = require('fs');
const [out, ...args] = process.argv.slice(2);
if (!out || !args.length) throw new Error('usage: build-maps.js <out.json> <seed>=<record.jsonl> ...');
const maps = {};
for (const a of args) {
  const [seed, file] = a.split('=');
  const tiles = {};
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    if (!line.includes('"k":"map"')) continue;
    const o = JSON.parse(line);
    tiles[o.n] = o.tiles;
  }
  const rows = list => {
    const byY = new Map();
    for (const [x, y] of list) { if (!byY.has(y)) byY.set(y, []); byY.get(y).push(x); }
    const out = [];
    for (const [y, xs] of byY) {
      xs.sort((p, q) => p - q);
      let s = xs[0], n = 1;
      for (let i = 1; i <= xs.length; i++) {
        if (i < xs.length && xs[i] === s + n) { n++; continue; }
        out.push([y, s, n]);
        if (i < xs.length) { s = xs[i]; n = 1; }
      }
    }
    return out;
  };
  let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
  for (const list of Object.values(tiles)) for (const [x, y] of list) { x0 = Math.min(x0, x); y0 = Math.min(y0, y); x1 = Math.max(x1, x); y1 = Math.max(y1, y); }
  const ore = {};
  for (const [n, list] of Object.entries(tiles)) if (n !== 'water') ore[n] = rows(list);
  maps[seed] = { box: [x0, y0, x1, y1], ore, water: rows(tiles.water || []), counts: Object.fromEntries(Object.entries(tiles).map(([n, l]) => [n, l.length])) };
  console.log(seed, JSON.stringify(maps[seed].box), JSON.stringify(maps[seed].counts));
}
fs.writeFileSync(out, JSON.stringify(maps));
