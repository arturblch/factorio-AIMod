#!/usr/bin/env node
/*
  The maps of the base planner, from run records (`-Record` runs: their `mapbox`, `map` and `plan` lines,
  written when the plan of the base is made: tests/recorder.lua). The ground is the one the game's plan was
  made on, and the plan is kept beside it for check-maps.js to hold the planner against:

    node tools/planner/build-maps.js <out.json> <seed>=<record.jsonl> ...

  Writes {seed: {box, ore: {name: rows}, water: rows, blocked: rows, game: {cells, nets}}} where rows are
  [y, x0, length] runs of tiles, so a map is small enough to load in the page.
*/
'use strict';
const fs = require('fs');
const [out, ...args] = process.argv.slice(2);
if (!out || !args.length) throw new Error('usage: build-maps.js <out.json> <seed>=<record.jsonl> ...');
const maps = {};
for (const a of args) {
  const [seed, file] = a.split('=');
  const tiles = {};
  let box = null, game = null;
  // (an empty Lua table is written as {}: a list of tiles or of cells then)
  const list = v => Array.isArray(v) ? v : Object.values(v || {});
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    if (!/"k":"(map|mapbox|plan)"/.test(line)) continue;
    const o = JSON.parse(line);
    if (o.k === 'mapbox') box = o.box;
    else if (o.k === 'plan') game = { cells: list(o.cells), nets: list(o.nets) };
    else tiles[o.n] = list(o.tiles);
  }
  if (!box || !game) throw new Error(file + ': no mapbox and plan lines (a record from before them: run again with -Record)');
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
  const ore = {};
  for (const [n, l] of Object.entries(tiles)) if (n !== 'water' && n !== 'blocked') ore[n] = rows(l);
  maps[seed] = { box, ore, water: rows(tiles.water || []), blocked: rows(tiles.blocked || []), game,
    counts: Object.fromEntries(Object.entries(tiles).map(([n, l]) => [n, l.length])) };
  console.log(seed, JSON.stringify(maps[seed].box), JSON.stringify(maps[seed].counts));
}
fs.writeFileSync(out, JSON.stringify(maps));
