#!/usr/bin/env node
/*
  The blueprints for blue (chemical) science, made from a tile grid (Node, no dependencies):

    node tools/make-blue-science.js          writes blueprints/src/*.json, prints the strings
    node tools/make-blue-science.js --lua    prints only `["name"] = "string",` lines for blueprints/library.lua

  Every one is a row of machines along belts that run west to east, the whole width, and go on past it (so copies
  stack straight on one another, as RedScienceLine does, and what one makes the next carries on: a belt of products
  that stopped halfway would leave the first copies' products with no way out); machines pass on to each other by
  an inserter between them. What a belt cannot bring comes from a chest the bot keeps stocked (one item a chest:
  the parser's `stocked`), a long-handed inserter over the product belt where the chest lies behind it.

    engine-line       iron plates on one belt; gears and pipes made beside the engine machine and put straight
                      into it; steel from a chest; engines onto a belt of their own (0.075 a second)
    adv-circuit-line  iron and copper plates on two belts; cable and circuit machines feed the two advanced
                      circuit machines below them (cable, circuits); plastic from a chest; circuits onto a belt (0.25 a second)
    blue-science-line engines on one belt, advanced circuits on another; sulfur from a chest; packs into a chest
                      (0.0625 a second: a machine's 24 s make 2 packs)
    blue-science-line2 the same machine on both sides of the two belts (0.125 a second): a second type for the stage

  Direction of an inserter = the side it takes from (util/blueprint_string.lua: `rotate` of its pickup position).
*/
'use strict';
const fs = require('fs');
const path = require('path');
const { encode } = require('./blueprint.js');

const SRC = path.join(__dirname, '..', 'blueprints', 'src');
const N = 0, E = 4, S = 8, W = 12;

class Grid {
  constructor() { this.list = []; this.taken = new Map(); }
  put(name, x, y, w, h, direction, extra) {
    // x, y: the top left tile; entities are placed by their centre
    for (let i = 0; i < w; i++) for (let j = 0; j < h; j++) {
      const k = (x + i) + ',' + (y + j);
      if (this.taken.has(k)) throw new Error(`${name} at ${x},${y} lands on ${this.taken.get(k)} at ${k}`);
      this.taken.set(k, name);
    }
    const e = { entity_number: this.list.length + 1, name, position: { x: x + w / 2, y: y + h / 2 } };
    if (direction) e.direction = direction;
    Object.assign(e, extra || {});
    this.list.push(e);
  }
  machine(x, y, recipe, name = 'assembling-machine-2') { this.put(name, x, y, 3, 3, 0, { recipe }); }
  inserter(x, y, from, name = 'inserter') { this.put(name, x, y, 1, 1, from); }
  long(x, y, from) { this.inserter(x, y, from, 'long-handed-inserter'); }
  chest(x, y) { this.put('iron-chest', x, y, 1, 1); }
  pole(x, y) { this.put('small-electric-pole', x, y, 1, 1); }
  belt(x0, y0, x1, y1, direction) {
    const dx = Math.sign(x1 - x0), dy = Math.sign(y1 - y0);
    for (let x = x0, y = y0; ; x += dx, y += dy) {
      this.put('transport-belt', x, y, 1, 1, direction);
      if (x === x1 && y === y1) break;
    }
  }
}

function write(file, label, icon, grid) {
  const object = { blueprint: { label, item: 'blueprint', icons: [{ signal: { name: icon }, index: 1 }], entities: grid.list } };
  fs.writeFileSync(path.join(SRC, file + '.json'), JSON.stringify(object, null, 1) + '\n');
  return encode(JSON.parse(JSON.stringify(object)));
}

// ---- engines: gear machine | engine machine | pipe machine, on the iron belt's south side
//   belt y 0 (iron plates, east); inserters y 1; machines y 2-4; chest and output on the south side
function engineLine() {
  const g = new Grid();
  g.belt(0, 0, 11, 0, E);                    // iron plates, on past the cell
  g.machine(0, 2, 'iron-gear-wheel');
  g.machine(4, 2, 'engine-unit');
  g.machine(8, 2, 'pipe');
  g.inserter(1, 1, N);                       // iron into the gear machine
  g.inserter(9, 1, N);                       // iron into the pipe machine
  g.inserter(3, 3, W);                       // gears into the engine machine
  g.inserter(7, 3, E);                       // pipes into it
  g.chest(4, 7);                             // steel, stocked by the bot, under the engine belt
  g.long(4, 5, S);                           // over the belt into the engine machine
  g.inserter(6, 5, N);                       // engines out onto their belt
  g.belt(0, 6, 11, 6, E);                    // the whole width: stacked copies hand their engines on along it
  for (const [x, y] of [[3, 1], [7, 1], [3, 5], [7, 5]]) g.pole(x, y);
  return write('engine-line', 'Engine line: gears and pipes made beside the engine machine, steel from a chest, iron on a belt that goes on, engines on a belt of their own',
    'engine-unit', g);
}

// ---- advanced circuits: a cable machine between two circuit machines, two advanced circuit machines under them, each at the cable
//   machine and at a circuit machine of its own (the cable machine is 83 % at work; one circuit machine would do for six of them,
//   but reaches one). 14.5 a minute on the stand against 7.3 of one of each, on the same tiles (2026-12-23)
//   belts y 0 (iron) and y 1 (copper); inserters y 2 (long over the copper one); machines y 3-5 and 7-9
//   belt y 11: the product; chests y 12: plastic, stocked by the bot, under the product's belt
function advCircuitLine() {
  const g = new Grid();
  g.belt(0, 0, 11, 0, E);                    // iron plates
  g.belt(0, 1, 11, 1, E);                    // copper plates
  g.machine(0, 3, 'electronic-circuit');
  g.machine(4, 3, 'copper-cable');
  g.machine(8, 3, 'electronic-circuit');
  g.long(1, 2, N);                           // iron over the copper belt into the circuit machines
  g.inserter(5, 2, N);                       // copper into the cable machine: 1.25 a second, two inserters
  g.inserter(6, 2, N);
  g.long(9, 2, N);
  g.inserter(3, 4, E);                       // cable into the circuit machines
  g.inserter(7, 4, W);
  g.machine(2, 7, 'advanced-circuit');
  g.machine(6, 7, 'advanced-circuit');
  for (const x of [2, 4, 6, 8]) g.inserter(x, 6, N);   // circuits, cable, cable, circuits down
  for (const [chest, out] of [[3, 4], [7, 6]]) {
    g.chest(chest, 12);                      // plastic
    g.long(chest, 10, S);                    // over the belt into the advanced circuit machine
    g.inserter(out, 10, N);                  // advanced circuits out onto their belt
  }
  g.belt(0, 11, 11, 11, E);                  // the whole width: stacked copies hand theirs on along it
  for (const [x, y] of [[3, 2], [7, 2], [3, 6], [7, 6], [5, 10]]) g.pole(x, y);
  return write('adv-circuit-line', 'Advanced circuit line: a cable machine between two circuit machines on iron and copper belts that go on, two advanced circuit machines, plastic from chests, advanced circuits on a belt of their own',
    'advanced-circuit', g);
}

// ---- blue science: one machine, engines and advanced circuits on two belts that go on, sulfur from a chest
function blueScienceLine() {
  const g = new Grid();
  g.belt(0, 0, 6, 0, E);                     // engines
  g.belt(0, 1, 6, 1, E);                     // advanced circuits
  g.machine(0, 3, 'chemical-science-pack');
  g.long(2, 2, N);                           // engines over the circuit belt
  g.inserter(0, 2, N);                       // advanced circuits
  g.chest(4, 4);                             // sulfur, stocked by the bot
  g.inserter(3, 4, E);
  g.inserter(1, 6, N);                       // packs out into a chest the bot empties
  g.chest(1, 7);
  for (const [x, y] of [[1, 2], [2, 6]]) g.pole(x, y);
  return write('blue-science-line', 'Blue science line: engines and advanced circuits on two belts that go on, sulfur from a chest, packs into a chest',
    'chemical-science-pack', g);
}

// ---- the same on both sides of the two belts: two pack machines, one pair of belts (0.125 packs a second)
//   belts y 6 (advanced circuits) and 7 (engines); inserters y 5 (north machine) and y 8 (south machine); a long one
//   reaches the far belt, a short one the near one, so each machine has one of each
function blueScienceLine2() {
  const g = new Grid();
  g.belt(0, 6, 6, 6, E);                     // advanced circuits
  g.belt(0, 7, 6, 7, E);                     // engines
  g.machine(0, 2, 'chemical-science-pack');  // north
  g.inserter(0, 5, S);                       // advanced circuits (near belt)
  g.long(2, 5, S);                           // engines (far belt)
  g.chest(4, 3);                             // sulfur
  g.inserter(3, 3, E);
  g.inserter(1, 1, S);                       // packs out into a chest
  g.chest(1, 0);
  g.machine(0, 9, 'chemical-science-pack');  // south
  g.long(0, 8, N);                           // advanced circuits (far belt)
  g.inserter(2, 8, N);                       // engines (near belt)
  g.chest(4, 10);
  g.inserter(3, 10, E);
  g.inserter(1, 12, N);
  g.chest(1, 13);
  for (const [x, y] of [[2, 1], [1, 5], [1, 8], [2, 12]]) g.pole(x, y);
  return write('blue-science-line2', 'Blue science line on both sides: two pack machines on one pair of belts (advanced circuits and engines) that go on, sulfur from a chest each, packs into chests',
    'chemical-science-pack', g);
}

// ---- sulfur: a chemical plant on the shore, water straight from an offshore pump, petroleum gas by a pipe stub
//   the plant faces east (its inputs on the east side: the water box north, the gas box south, as the sulfur recipe
//   lists them: water 30, petroleum gas 30; checked in the game by tests/unit/blue_science_test.lua); the pump stands
//   in the water's tile of the plant's north input, facing east; the gas pipe runs south from the south input, its
//   last piece (fluid_in_at, the 5th building) is where connect_pipes joins the tank's line; sulfur into a chest
function sulfurPlant() {
  const g = new Grid();
  g.put('chemical-plant', 3, 0, 3, 3, E, { recipe: 'sulfur' });   // 1
  g.put('offshore-pump', 7, 0, 1, 1, E);                           // 2
  g.put('pipe', 6, 2, 1, 1);                                       // 3
  g.put('pipe', 6, 3, 1, 1);                                       // 4
  g.put('pipe', 6, 4, 1, 1);                                       // 5: fluid_in_at
  g.inserter(2, 1, E);                                             // sulfur out, west, into the chest
  g.put('iron-chest', 1, 1, 1, 1, 0, { bar: 2 });                   // two stacks are plenty
  g.pole(2, 0);
  g.put('pipe', 6, 0, 1, 1);                                       // pump to plant: right against it the pump gave no water
  return write('sulfur-plant', 'Sulfur plant on the shore: an offshore pump and a pipe into the plant, petroleum gas by a pipe from the south, sulfur into a chest',
    'sulfur', g);
}

module.exports = { Grid, write, N, E, S, W };
if (require.main !== module) return;

const strings = {
  'engine-line': engineLine(),
  'adv-circuit-line': advCircuitLine(),
  'blue-science-line': blueScienceLine(),
  'blue-science-line2': blueScienceLine2(),
  'sulfur-plant': sulfurPlant(),
};
if (process.argv.includes('--lua')) {
  for (const [key, text] of Object.entries(strings)) console.log(`  ["${key}"] = "${text}",`);
} else {
  for (const [key, text] of Object.entries(strings)) console.log(key + '\n' + text + '\n');
}
