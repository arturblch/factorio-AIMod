#!/usr/bin/env node
/*
  The blueprints for production (purple) science, made from a tile grid like those of blue science (Node, no dependencies):

    node tools/make-production-science.js          writes blueprints/src/*.json, prints the strings
    node tools/make-production-science.js --lua    prints only `["name"] = "string",` lines for blueprints/library.lua

  Three packs take 30 rails, one electric furnace and one productivity module, 21 s. A machine (assembling machine 2) makes
  0.107 packs a second of 1.07 rails and 0.036 furnaces and modules a second: the rails are far too many for the bot or a
  belt shared with anything, the modules (2 a minute) few enough for a chest. So the rails and the furnaces are made beside
  the pack machines and put straight into them, and the modules are a blueprint of their own.

    production-science-line  two pack machines (0.214 a second, 12.9 a minute) under one rail machine, which stands between two
                             furnace machines: each pack machine reaches under both. Steel, stone with bricks (a lane
                             each, as in the replay) and advanced circuits on belts that go on past it; modules and the
                             iron plates of the sticks from chests the bot stocks, packs into a chest. A second it takes 1.79
                             steel, 1.07 stone, 0.71 bricks, 0.54 iron plates, 0.36 advanced circuits
    module-line              two module machines (0.1 a second; the line above takes 0.071) under one circuit machine, a cable
                             machine beside it; iron and copper plates and advanced circuits on belts that go on, modules
                             into a chest each. A splitter at the head of the circuits gives the machines a belt of their own
                             and at most half while the other half is taken: the end is for the electric furnaces above
    brick-smelter            four stone furnaces (1.25 bricks a second) on a belt of stone, their coal out of a chest: the bricks and
                             the stone the furnaces leave go out on one belt, a lane each, as the science line takes them.
                             Behind one column of nine electric drills (4.5 stone a second) it feeds 1.75 science lines

  Direction of an inserter = the side it takes from.
*/
'use strict';
const { Grid, write, N, E, S, W } = require('./make-blue-science.js');

// ---- rows: belts y 0 (steel) and 1 (stone, bricks); inserters 2; furnace, rail, furnace machine 3-5; inserters 6; the
//   pack machines 7-9, with the sticks' belt between them and one of advanced circuits on either side; inserters 10;
//   chests and the stick machine 11-13; inserters 14; the chest of iron plates y 15; belt y 16 (advanced circuits)
function productionScienceLine() {
  const g = new Grid(), right = 10;
  g.belt(0, 0, right, 0, E);                 // steel
  g.belt(0, 1, right, 1, E);                 // stone and bricks
  g.belt(0, 16, right, 16, E);               // advanced circuits
  g.machine(4, 3, 'rail');
  g.long(4, 2, N);                           // steel over the stone belt: 1.07 a second, two of them to spare
  g.long(6, 2, N);
  g.inserter(5, 2, N, 'fast-inserter');      // stone, 1.07 a second
  g.machine(4, 11, 'iron-stick');
  g.inserter(5, 14, S);                      // iron plates into the stick machine, out of a chest the bot stocks: no iron
  g.chest(5, 15);                            //   gets to the end of the line the steel comes from (seed 4, minute 245)
  g.inserter(5, 10, S, 'fast-inserter');     // sticks onto their belt, up between the pack machines: 1.07 a second
  g.belt(5, 9, 5, 7, N);
  g.inserter(5, 6, S, 'fast-inserter');      // and into the rail machine
  // one side, and the other mirrored: `x` of a tile, `m` of the west tile of a machine
  for (const [x, m] of [[a => a, a => a], [a => right - a, a => right - 2 - a]]) {
    g.machine(m(0), 3, 'electric-furnace');
    g.long(x(1), 2, N);                      // steel into the furnace machine
    g.inserter(x(2), 2, N);                  // bricks into it
    g.long(x(1), 14, S);                     // advanced circuits over the chest's row onto a belt up to it
    g.belt(x(1), 12, x(1), 7, N);
    g.inserter(x(1), 6, S);
    g.machine(m(2), 7, 'production-science-pack');
    g.inserter(x(2), 6, N);                  // electric furnaces down
    g.inserter(x(4), 6, N, 'fast-inserter'); // rails down, 1.07 a second
    g.chest(x(2), 11);                       // modules, stocked by the bot
    g.inserter(x(2), 10, S);
    g.inserter(x(3), 10, N);                 // packs out into a chest the bot empties
    g.chest(x(3), 11);
    for (const [px, py] of [[3, 2], [3, 6], [4, 10], [3, 14]]) g.pole(x(px), py);
  }
  return write('production-science-line', 'Production science: two pack machines under a rail machine and two electric furnace machines; steel, stone and bricks, advanced circuits on belts that go on, modules and iron plates from chests, packs into chests',
    'production-science-pack', g);
}

// ---- belts y 0 (iron) and 1 (copper), inserters 2, circuit and cable machine 3-5, inserters 6, module machines 7-9,
//   inserters 10, advanced circuits on belt y 11, split at x 1: on along y 11 with nothing taken off it, and along y 12 to the two
//   module machines, over the first belt. A pack takes as many circuits in its furnace as in its module, and with one belt past
//   both the machines, first on it, took them all (seed 4, minutes 280-300: 385 of them, the furnaces 10). A side that is full
//   leaves all to the other. The modules go into chests at y 12, at either end of the machines' belt
function moduleLine() {
  const g = new Grid();
  g.belt(0, 0, 8, 0, E);                     // iron plates
  g.belt(0, 1, 8, 1, E);                     // copper plates
  g.belt(0, 11, 0, 11, E);                   // advanced circuits
  g.put('splitter', 1, 11, 1, 2, E);
  g.belt(2, 11, 9, 11, E);                   // on, past the machines (before their belt: the parser's end is the first); a tile
                                             //   further than the plates: led north from x 9 the line took the copper off its end
  g.belt(2, 12, 4, 12, E);                   // the machines' own, up against a chest: no open end
  g.machine(2, 3, 'electronic-circuit');
  g.machine(6, 3, 'copper-cable');
  g.long(3, 2, N);                           // iron over the copper belt into the circuit machine
  g.inserter(7, 2, N);                       // copper into the cable machine
  g.inserter(5, 4, E, 'fast-inserter');      // cable into the circuit machine: 1.5 a second at full work
  for (const [m, down, into, out] of [[0, 2, 2, 0], [4, 4, 4, 5]]) {
    g.machine(m, 7, 'productivity-module');
    g.inserter(down, 6, N);                  // circuits down
    g.long(into, 10, S);                     // advanced circuits off their belt, over the one that goes on
    g.long(out, 10, N);                      // modules over it into a chest the bot empties
    g.chest(out, 12);
  }
  for (const [x, y] of [[5, 2], [3, 6], [3, 10], [1, 10]]) g.pole(x, y); // (the last for the inserter at x 0)
  return write('module-line', 'Productivity modules: a cable and a circuit machine on iron and copper belts, two module machines under them on their half of the advanced circuits; all belts go on, modules into chests',
    'productivity-module', g);
}

// ---- columns, west to east, all belts south: x 0 bricks, 1 stone, 2 inserters, 3-4 furnaces, 5 inserters, 6 coal from its chest. The bricks
//   go over the stone belt onto the west lane of theirs (an inserter drops on the far lane), which is the right one going
//   south; the stone belt runs into its side from the east below the last furnace, so the stone lies on the left lane.
//   It joins only there: a belt the furnaces drop on is no head for the parser (line_wants). The stone belt comes
//   first in the list: a head takes the first item it can, and the furnaces want both
function brickSmelter() {
  const g = new Grid(), rows = [1, 4, 6, 9];
  g.belt(1, 0, 1, 10, S);                    // stone
  g.belt(1, 11, 1, 11, W);                   // what the furnaces leave of it, into the side of the bricks' belt
  g.belt(0, 2, 0, 12, S);                    // bricks, then both
  g.chest(6, 0);                             // coal, stocked by the bot (5.4 a minute at full work)
  g.inserter(6, 1, N);
  g.belt(6, 2, 6, 8, S);
  g.belt(6, 9, 6, 9, W);                     // (turned into the inserter beside it: no open end)
  g.pole(5, 1);
  for (const y of rows) {
    g.put('stone-furnace', 3, y, 2, 2);
    g.inserter(2, y, W);                     // stone in
    g.long(2, y + 1, E);                     // bricks out, over the stone belt
    g.inserter(5, y === rows[0] ? y + 1 : y, E);   // coal in
  }
  for (const y of [3, 8]) g.pole(3, y);
  return write('brick-smelter', 'Brick smelter: four stone furnaces on a belt of stone, coal out of a chest; bricks (right lane) and the stone left over (left lane) out on one belt',
    'stone-brick', g);
}

const strings = { 'production-science-line': productionScienceLine(), 'module-line': moduleLine(), 'brick-smelter': brickSmelter() };
for (const [key, text] of Object.entries(strings)) console.log(process.argv.includes('--lua') ? `  ["${key}"] = "${text}",` : key + '\n' + text + '\n');
