#!/usr/bin/env node
/*
  Lubricant for utility science: a refinery on advanced processing by the crude tank, and the water it takes from a port on
  the shore (Node, no dependencies):

    node tools/make-lubricant.js          writes blueprints/src/water-port.json and lubricant-refinery.json, prints the strings
    node tools/make-lubricant.js --lua    prints only `["name"] = "string",` lines for blueprints/library.lua
    node tools/make-lubricant.js --draw   draws them

  water-port           5 x 3 on the shore: a tank, one pipe, an offshore pump facing east (a pump right against a machine gave
                       it no water, `SulfurPlant`). The rule connect_pipes takes the water on from the tank.
  lubricant-refinery   14 x 9: one refinery, a chemical plant that makes lubricant of its heavy oil, a tank each for lubricant,
                       light oil and gas. 25 heavy oil every 5 s; the plant would take twice that.

     x 0-2 the tank of light oil    x 1-3 lubricant    x 4-6 the plant    x 5-7 gas    x 8-12 the refinery    x 13 crude, water

  Machines and tanks stand opening to opening, so only two fluids have a pipe at all: the heavy oil one (x 7) between the
  refinery and the plant, the light oil a pair under the plant. No two fluids meet, and nothing of the block is in the way of what
  comes from outside: every tank keeps two openings free, crude and water come to a pipe each on the east side.
  Openings from the machine's centre, as the game has them (get_fluid_box_pipe_connections): refinery facing west: crude (3,-1),
  water (3,1), gas (-3,-2), light (-3,0), heavy (-3,2); plant facing east: oil (2,1), water (2,-1), the product (-2,-1) and (-2,1);
  a tank facing north (-1,-2) (2,1) (1,2) (-2,-1), facing east (1,-2) (2,-1) (-1,2) (-2,1).
*/
'use strict';
const { Grid, write, E, W } = require('./make-blue-science.js');

function waterPort() {
  const g = new Grid();
  g.put('storage-tank', 0, 0, 3, 3, 0);        // 1
  g.put('pipe', 3, 2, 1, 1);
  g.put('offshore-pump', 4, 2, 1, 1, E);
  return g;
}

// (the number of a building is what `fluid_in_at` and `joins` of the library name)
function refinery() {
  const g = new Grid();
  g.pole(1, 0);                                                           // 1: the bot looks for a spot from the first pole, so it stands at a corner
  g.put('oil-refinery', 8, 2, 5, 5, W, { recipe: 'advanced-oil-processing' });
  g.put('storage-tank', 1, 6, 3, 3, E);                                   // 3: lubricant, the first tank listed (`fluid_out`)
  g.put('chemical-plant', 4, 4, 3, 3, E, { recipe: 'lubricant' });        // its water opening faces the light oil's pipe end, which joins on the east only
  g.put('pipe', 7, 6, 1, 1);                                              // heavy oil
  g.put('storage-tank', 5, 0, 3, 3, 0);                                   // 6: gas (`joins`)
  g.put('pipe-to-ground', 7, 4, 1, 1, E); g.put('pipe-to-ground', 3, 4, 1, 1, W); // light oil, under the plant
  g.put('storage-tank', 0, 2, 3, 3, 0);                                   // 9: light oil
  g.pole(7, 3);
  g.put('pipe', 13, 3, 1, 1);                                             // 11: crude oil (`fluid_in_at`)
  g.put('pipe', 13, 5, 1, 1);                                             // 12: water (`joins`)
  return g;
}

function draw(g) {
  const MARK = { 'oil-refinery': 'R', 'chemical-plant': 'C', 'storage-tank': 'T', pipe: '+', 'small-electric-pole': 'p', 'offshore-pump': 'O' };
  const rows = [];
  let w = 0;
  for (const [at, name] of g.taken) { const [x, y] = at.split(',').map(Number); (rows[y] = rows[y] || [])[x] = MARK[name] || '?'; w = Math.max(w, x + 1); }
  for (const e of g.list) if (e.name === 'pipe-to-ground') rows[e.position.y - 0.5][e.position.x - 0.5] = { 0: '^', 4: '>', 8: 'v', 12: '<' }[e.direction || 0];
  return Array.from(rows, r => Array.from({ length: w }, (_, x) => (r || [])[x] || '.').join('')).join('\n');
}

if (process.argv.includes('--draw')) {
  for (const g of [waterPort(), refinery()]) console.log(draw(g) + '\n' + g.list.length + ' entities\n');
  return;
}
const strings = {
  'water-port': write('water-port', 'Water port: an offshore pump and a pipe into a tank, for what stands inland', 'water', waterPort()),
  'lubricant-refinery': write('lubricant-refinery', 'Lubricant: a refinery on advanced processing, a chemical plant on its heavy oil, a tank each for lubricant, light oil and gas', 'lubricant', refinery()),
};
for (const [key, text] of Object.entries(strings)) console.log(process.argv.includes('--lua') ? `  ["${key}"] = "${text}",` : key + '\n' + text + '\n');
