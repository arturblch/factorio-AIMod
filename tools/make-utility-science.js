#!/usr/bin/env node
/*
  The blueprints for utility (yellow) science, made from a tile grid like those of blue science (Node, no dependencies):

    node tools/make-utility-science.js          writes blueprints/src/*.json, prints the strings
    node tools/make-utility-science.js --lua    prints only `["name"] = "string",` lines for blueprints/library.lua

  Three packs take 3 low density structures, 2 processing units and one flying robot frame, 21 s; a frame takes one electric
  engine, 2 batteries, a steel plate and 3 circuits, 20 s; an electric engine one engine, 2 circuits and 15 lubricant, 10 s.
  In assembling machines 2: one electric engine machine (4.5 a minute) for two frame machines (2.25 each) for two pack
  machines (2.14 crafts each, 12.9 packs a minute together). Each hands what it makes to its one taker, so neither the
  electric engines nor the frames see a belt.

    utility-science-line  those five machines: the electric engine machine between the two frame machines, a pack machine under
                          each. Batteries, circuits, engines, processing units and low density structures on belts that go on
                          past it; steel (4.3 a minute at full work) from one chest between the frame machines, the packs of
                          both into one chest; lubricant by a pipe that runs through, under the inserters
    battery-plant         one chemical plant (15 batteries a minute, enough for 1.75 of the lines above); iron and copper plates
                          from a chest each, stocked by the bot (2026-12-26: 667 of each for all of rocket-silo, one stack in 22
                          minutes); the batteries on a belt of their own; acid by a pipe that runs through
  A fluid each: a blueprint has one `fluid_in` (rule connect_pipes), and so acid and lubricant never meet.

  Direction of an inserter = the side it takes from.
*/
'use strict';
const { Grid, write, N, E, S, W } = require('./make-blue-science.js');

const pipe = (g, x, y) => g.put('pipe', x, y, 1, 1);
const under = (g, x, y, open) => g.put('pipe-to-ground', x, y, 1, 1, open);       // open: the side it joins above ground
const tunnel = (g, x, y, type) => g.put('underground-belt', x, y, 1, 1, E, { type });

// ---- rows: belts y 0 (batteries), 1 (circuits), 2 (engines, under the frame machines' inserters); frame machines y 3-5, the
//   electric engine machine y 4-6 between them, a row lower, so that inserters at y 3 reach it from both near belts;
//   inserters 6; pack machines 7-9; inserters and the lubricant 10; belts y 11 (processing units), 12 (low density structures)
function utilityScienceLine() {
  const g = new Grid(), right = 10;
  under(g, 0, 10, W);                        // 1: fluid_in_at, the west end of the lubricant's pipe
  g.belt(0, 0, right, 0, E);                 // batteries
  g.belt(0, 1, right, 1, E);                 // circuits
  tunnel(g, 0, 2, 'input');                  // engines
  tunnel(g, 3, 2, 'output');
  g.belt(4, 2, 6, 2, E);
  tunnel(g, 7, 2, 'input');
  tunnel(g, right, 2, 'output');
  g.belt(0, 11, right, 11, E);               // processing units
  g.belt(0, 12, right, 12, E);               // low density structures
  g.put('assembling-machine-2', 4, 4, 3, 3, S, { recipe: 'electric-engine-unit' }); // (its fluid box on the south side)
  g.inserter(4, 3, N);                       // engines
  g.long(6, 3, N);                           // circuits over the engine belt
  g.chest(5, 3);                             // steel, stocked by the bot: one chest for both frame machines
  under(g, 5, 7, N);                         // lubricant up, under the packs' chest
  under(g, 5, 9, S);
  under(g, 3, 10, E);
  for (const x of [4, 5, 6]) pipe(g, x, 10);
  under(g, 7, 10, W);
  under(g, right, 10, E);
  g.chest(5, 8);                             // packs, for the bot to empty
  // one side, and the other mirrored: `x` of a tile, `m` of the west tile of a machine; the side it takes from
  for (const [x, m, inner, outer] of [[a => a, a => a, E, W], [a => right - a, a => right - 2 - a, W, E]]) {
    g.machine(m(0), 3, 'flying-robot-frame');
    g.inserter(x(1), 2, N);                  // circuits
    g.long(x(2), 2, N);                      // batteries over the circuit belt
    g.long(x(3), 3, inner);                  // steel
    g.inserter(x(3), 5, inner);              // electric engines
    g.inserter(x(1), 6, N);                  // frames down
    g.machine(m(0), 7, 'utility-science-pack');
    g.inserter(x(1), 10, S);                 // processing units
    g.long(x(2), 10, S);                     // low density structures over their belt
    g.long(x(3), 8, outer);                  // packs into the chest
    g.pole(x(3), 4);
    g.pole(x(3), 9);
  }
  return write('utility-science-line', 'Utility science: an electric engine machine between two frame machines, a pack machine under each; batteries, circuits, engines, processing units and low density structures on belts that go on, lubricant by a pipe that runs through, steel from a chest, packs into a chest',
    'utility-science-pack', g);
}

// ---- chests y 0 (iron, copper), inserters 1, the plant 2-4 facing south, acid and the way out 5, batteries on belt y 6
function batteryPlant() {
  const g = new Grid();
  g.put('chemical-plant', 0, 2, 3, 3, S, { recipe: 'battery' });
  pipe(g, 0, 5);
  under(g, 1, 5, W);
  under(g, 3, 5, E);                         // 4: fluid_in_at, the east end: a power row's coal belt runs along the west one on seed 4
  g.chest(1, 0);                             // 5: iron plates (`stocks` in the library: one item a chest)
  g.chest(2, 0);                             // 6: copper plates
  g.inserter(1, 1, N);
  g.inserter(2, 1, N);
  g.inserter(2, 5, N);                       // batteries out, over the acid
  g.belt(0, 6, 3, 6, E);
  g.pole(3, 3);
  return write('battery-plant', 'Battery plant: a chemical plant on a chest of iron plates and one of copper plates, batteries on a belt of their own, acid by a pipe that runs through',
    'battery', g);
}

const strings = { 'utility-science-line': utilityScienceLine(), 'battery-plant': batteryPlant() };
for (const [key, text] of Object.entries(strings)) console.log(process.argv.includes('--lua') ? `  ["${key}"] = "${text}",` : key + '\n' + text + '\n');
