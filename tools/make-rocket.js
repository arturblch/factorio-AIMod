#!/usr/bin/env node
/*
  The blueprints of the end of the game, made from a tile grid like those of blue science (Node, no dependencies):

    node tools/make-rocket.js          writes blueprints/src/*.json, prints the strings
    node tools/make-rocket.js --lua    prints only `["name"] = "string",` lines for blueprints/library.lua

    rocket-fuel-line   two chemical plants (solid fuel of light oil, 1 a second each), each between two rocket fuel machines
                       and putting its fuel straight into them (0.5 a second each); one row either side of the belt the rocket
                       fuel leaves on, light oil by one pipe round the east side. 12 a minute at full work; it takes
                       22 light oil a second
    concrete-plant     one machine on the shore with a pump of its own, bricks and iron ore from a chest each, concrete into a
                       chest that holds the 1000 of a silo and no more: 45 a minute at full work, 22 minutes
    rocket-silo        the silo and a belt with a fast inserter for each of its three items: 13.9 parts a minute
    rocket-silo-chests the same on chests the bot stocks: as many of each item as make the stacks even out (100 processing
                       units, 2 x 50 low density structures, 5 x 20 rocket fuel: 10 parts a round)

  Direction of an inserter = the side it takes from. Fluid boxes (2.1): a machine's inputs are on the side it faces, a
  chemical plant's a tile either side of the middle, an assembling machine's in the middle.
*/
'use strict';
const { Grid, write, N, E, S, W } = require('./make-blue-science.js');

// ---- rows: pipe y 0; machines 1-3 (facing north, to the pipe); inserters 4; the belt 5; and the same mirrored to y 10.
//   columns: rocket fuel 0-2, inserter 3, solid fuel 4-6, inserter 7, rocket fuel 8-10; the pipes meet at x 11, under the belt
function rocketFuelLine() {
  const g = new Grid();
  for (let x = 0; x <= 11; x++) g.put('pipe', x, 0, 1, 1);     // the first piece (0, 0) is where the line of light oil joins
  for (const [y, machine, facing, out] of [[0, 1, 0, 4], [10, 7, S, 6]]) {
    if (y) for (let x = 0; x <= 11; x++) g.put('pipe', x, y, 1, 1);
    g.put('assembling-machine-2', 0, machine, 3, 3, facing, { recipe: 'rocket-fuel' });
    g.put('chemical-plant', 4, machine, 3, 3, facing, { recipe: 'solid-fuel-from-light-oil' });
    g.put('assembling-machine-2', 8, machine, 3, 3, facing, { recipe: 'rocket-fuel' });
    g.inserter(3, machine + 1, E);                             // solid fuel, 0.5 a second each way
    g.inserter(7, machine + 1, W);
    for (const x of [1, 9]) g.inserter(x, out, y ? S : N);     // rocket fuel onto the belt
    for (const x of [3, 7]) g.pole(x, out);
  }
  g.belt(0, 5, 11, 5, E);                                      // the whole width: a copy after it goes on with it
  for (const y of [1, 2, 3, 7, 8, 9]) g.put('pipe', 11, y, 1, 1);
  g.put('pipe-to-ground', 11, 4, 1, 1, N);                     // (its open end is on the side it faces)
  g.put('pipe-to-ground', 11, 6, 1, 1, S);
  return write('rocket-fuel-line', 'Rocket fuel: two chemical plants on light oil, each putting solid fuel straight into two rocket fuel machines; one pipe, rocket fuel on a belt that goes on',
    'rocket-fuel', g);
}

// ---- the pump faces east, a pipe between it and the machine (right against it a pump gave no water); bricks and ore west
function concretePlant() {
  const g = new Grid();
  g.put('assembling-machine-2', 2, 2, 3, 3, E, { recipe: 'concrete' });
  g.put('offshore-pump', 6, 3, 1, 1, E);
  g.put('pipe', 5, 3, 1, 1);
  g.chest(0, 2);                                               // bricks (the entry's `stocks` says which chest holds what)
  g.chest(0, 3);                                               // iron ore
  g.inserter(1, 2, W);
  g.inserter(1, 3, W);
  g.inserter(3, 1, S);                                         // concrete out, 0.75 a second
  g.put('iron-chest', 3, 0, 1, 1, 0, { bar: 10 });             // ten stacks: the 1000 of a silo
  g.pole(2, 1);
  return write('concrete-plant', 'Concrete on the shore: an offshore pump, bricks and iron ore from a chest each, concrete into a chest',
    'concrete', g);
}

function rocketSilo() {
  const g = new Grid();
  for (const x of [1, 4, 7]) {                                 // the entry's `takes`, in this order
    g.belt(x, 0, x, 1, S);
    g.inserter(x, 2, N, 'fast-inserter');
  }
  g.put('rocket-silo', 0, 3, 9, 9);
  for (const x of [3, 6]) g.pole(x, 2);
  return write('rocket-silo', 'Rocket silo: processing units, low density structures and rocket fuel by a belt each', 'rocket-silo', g);
}

function rocketSiloChests() {
  const g = new Grid();
  for (let x = 0; x < 8; x++) g.chest(x, 1);                   // the entry's `stocks`: 1 of processing units, 2 of structures, 5 of fuel
  for (let x = 0; x < 8; x++) g.inserter(x, 2, N, x < 3 ? 'fast-inserter' : 'inserter');
  g.put('rocket-silo', 0, 3, 9, 9);
  for (const [x, y] of [[2, 0], [5, 0], [8, 2]]) g.pole(x, y); // (the last reaches the silo)
  return write('rocket-silo-chests', 'Rocket silo on chests: one of processing units, two of low density structures, five of rocket fuel (a stack each: ten parts)',
    'rocket-silo', g);
}

const strings = { 'rocket-fuel-line': rocketFuelLine(), 'concrete-plant': concretePlant(), 'rocket-silo': rocketSilo(), 'rocket-silo-chests': rocketSiloChests() };
for (const [key, text] of Object.entries(strings)) console.log(process.argv.includes('--lua') ? `  ["${key}"] = "${text}",` : key + '\n' + text + '\n');
