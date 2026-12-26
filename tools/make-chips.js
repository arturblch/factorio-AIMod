#!/usr/bin/env node
/*
  The blueprints for processing units and low density structure, made from a tile grid (Node, no dependencies):

    node tools/make-chips.js          writes blueprints/src/*.json, prints the strings
    node tools/make-chips.js --lua    prints only `["name"] = "string",` lines for blueprints/library.lua

  After the blocks of the speedrun's late columns (research_notes, late_columns_rocket.md, 1.1-1.6): what is much and has one
  taker goes from machine to machine (cable into circuits, circuits into processors), what has many rides belts that run west
  to east and go straight on, so copies stack without a gap; the acid's pipe does the same.

    processor-line      9 x 17: three cable, two circuit and two processing unit machines, 9 a minute computed; its iron from a chest (6.9)
    acid-plant          9 x 5 on the shore: a chemical plant on a pump of its own, sulfur and iron from chests, the acid in a tank
    low-density-line    9 x 12: four machines on both sides of a pair of belts, 12 a minute computed; its steel from a chest

  Inserters by what they move, a second: inserter 0.83, long-handed 1.2, fast 2.31. A machine works at 0.75.
  Direction of an inserter = the side it takes from; of a pipe-to-ground = the side it is open to.
*/
'use strict';
const { Grid, write, N, E, S, W } = require('./make-blue-science.js');

const FAST = 'fast-inserter';
const underground = (g, x, y, direction, type) => g.put('underground-belt', x, y, 1, 1, direction, { type });
const duct = (g, x, y, open) => g.put('pipe-to-ground', x, y, 1, 1, open);
const pipe = (g, x, y) => g.put('pipe', x, y, 1, 1);

// ---- rows: copper belt 0; inserters 1; three cable machines 2-4; inserters 5; two circuit machines 6-8, each under one cable
//   machine and a third of the next, so that 9 cable a second fall 3 + 1.5 on either; inserters 9 and the iron belt 10 between the
//   circuit and the processor machines 11-13 (circuits go over the belt by long inserters: 1.5 a second, two of them);
//   inserters and the acid's pipe 14; belts 15 (advanced circuits) and 16 (processors).
//   The iron (2026-12-26) comes out of a chest the bot stocks at the start of its belt: no iron line of the base has a free end. A fast
//   inserter, 139 a minute: an ordinary one gives 50, all of which the first circuit machine takes, so the other half stands (the stand).
//   20 plates a unit: what the bot brings decides; for a rate it takes a belt again
function processorLine() {
  const g = new Grid(), right = 8;
  g.belt(0, 0, right, 0, E);                 // copper plates, 4.5 a second
  g.belt(0, 10, 5, 10, E);                   // iron plates; it ends in the block, turned into the machine beside its last taker: past the
  g.belt(6, 10, 6, 10, S);                   //   edge it would run onto a foreign belt
  g.belt(0, 15, right, 15, E);               // advanced circuits, 0.3 a second
  g.belt(0, 16, right, 16, E);               // processors, 0.15 a second
  for (const [x, i] of [[0, 2], [3, 3], [6, 6]]) {
    g.machine(x, 2, 'copper-cable');
    g.inserter(i, 1, N, FAST);               // 1.5 a second
  }
  for (const x of [1, 5]) {
    g.machine(x, 6, 'electronic-circuit');
    for (let i = 0; i < 3; i++) g.inserter(x + i, 5, N, FAST); // cable: two off the machine that is this one's alone, one off the middle one
    g.long(x, 9, N);                         // circuits over the iron belt
    g.inserter(x + 1, 9, S, FAST);           // iron, 1.5 a second
    g.long(x + 2, 9, N);
  }
  // the acid's pipe goes in between the two processor machines, whose inlets face each other over it
  for (const [x, open] of [[0, W], [3, E], [5, W], [8, E]]) duct(g, x, 14, open);
  for (const y of [14, 13, 12]) pipe(g, 4, y);
  for (const [x, inlet, into, out] of [[1, E, 1, 2], [5, W, 7, 6]]) {
    g.put('assembling-machine-2', x, 11, 3, 3, inlet, { recipe: 'processing-unit' });
    g.inserter(into, 14, S);                 // advanced circuits
    g.long(out, 14, N);                      // processors over their belt
  }
  for (const [x, y] of [[4, 1], [4, 7], [0, 7], [8, 7], [0, 12], [8, 12]]) g.pole(x, y);
  g.chest(0, 8);                             // iron plates (`stocks` in the library)
  g.inserter(0, 9, N, FAST);
  return write('processor-line', 'Processing units: three cable machines over two circuit machines over two processor machines, each handing on to the next; copper, advanced circuits and the processors on belts that go on, iron from a chest onto a belt of its own, sulfuric acid by a pipe that goes on',
    'processing-unit', g);
}

// ---- the plant faces east, as in sulfur-plant: water in on its north-east, the pump a pipe away from it; the acid out on the west
//   into a tank, whose other joints are free for the line to the processors. Sulfur and iron from a chest each
function acidPlant() {
  const g = new Grid();
  g.put('chemical-plant', 4, 0, 3, 3, E, { recipe: 'sulfuric-acid' }); // 1
  g.put('offshore-pump', 8, 0, 1, 1, E);
  pipe(g, 7, 0);
  pipe(g, 3, 2);
  g.put('storage-tank', 0, 0, 3, 3);
  g.inserter(4, 3, S);
  g.chest(4, 4);                             // 7: iron plates (`stocks` in the library: one item a chest)
  g.inserter(6, 3, S);                       // 0.83 sulfur a second: 8.3 acid, a sixth of the plant's own pace
  g.chest(6, 4);                             // 9: sulfur
  g.pole(5, 3);
  return write('acid-plant', 'Sulfuric acid on the shore: an offshore pump and a pipe into a chemical plant, sulfur and iron from a chest each, the acid into a tank',
    'sulfuric-acid', g);
}

// ---- rows: machines 0-2; inserters 3; belts 4 (copper) and 5 (steel on the left lane, plastic on the right); inserters 6; machines
//   7-9; inserters 10; the product's belt 11. The two belts dive under the middle three tiles, where the north machines put
//   theirs on a belt down between the south ones, and the poles stand.
//   Columns 0 and 1 (2026-12-26) make the pair belt: the steel, 24 a minute, comes out of a chest the bot stocks (50 a minute by its
//   inserter, onto the far lane), and the plastic, on a head of its own, joins from the side one tile on and so fills the near lane
//   whichever lane it came on. One head for both would want one sender of both (Floorplan.fills_head), and no block is. The pair
//   belt ends in the block, turned into an inserter; copper and the product go on, so a copy beside it needs plastic of its own
function lowDensityLine() {
  const g = new Grid(), right = 8;
  g.belt(0, 4, 2, 4, E);                     // copper: first, a head takes the first item it can
  underground(g, 3, 4, E, 'input');
  underground(g, 7, 4, E, 'output');
  g.belt(8, 4, 8, 4, E);
  g.belt(0, 5, 2, 5, E);                     // the pair belt
  underground(g, 3, 5, E, 'input');
  underground(g, 7, 5, E, 'output');
  g.belt(8, 5, 8, 5, S);
  g.belt(0, 9, 0, 9, E);                     // plastic
  g.belt(1, 9, 1, 6, N);
  g.chest(0, 7);                             // steel
  g.inserter(0, 6, S);
  g.pole(0, 8);
  g.belt(0, 11, right, 11, E);
  g.belt(4, 5, 4, 5, E);
  g.belt(6, 5, 6, 5, W);
  g.belt(5, 5, 5, 10, S);
  for (const [x, near, m, out, last] of [[2, 3, 2, 4, 3], [8, 7, 6, 6, 6]]) {
    g.machine(m, 0, 'low-density-structure');
    g.inserter(near, 3, S, FAST);            // copper, 1 a second
    g.long(x, 3, S);                         // steel and plastic, 0.35 a second
    g.long(out, 3, N);                       // product, over the pole, down the middle
    g.machine(m, 7, 'low-density-structure');
    g.long(x, 6, N);                         // copper over the other belt
    g.inserter(near, 6, N);                  // steel and plastic
    g.inserter(last, 10, N);                 // product
  }
  for (const [x, y] of [[4, 4], [6, 4], [4, 10]]) g.pole(x, y);
  return write('low-density-line', 'Low density structure: four machines on both sides of a belt of copper that goes on and one of steel and plastic, a lane each: steel from a chest, plastic by a belt that joins from the side; the product on a belt that goes on',
    'low-density-structure', g);
}

const strings = { 'processor-line': processorLine(), 'acid-plant': acidPlant(), 'low-density-line': lowDensityLine() };
for (const [key, text] of Object.entries(strings)) console.log(process.argv.includes('--lua') ? `  ["${key}"] = "${text}",` : key + '\n' + text + '\n');
