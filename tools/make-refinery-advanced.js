#!/usr/bin/env node
/*
  Advanced oil processing: three refineries, their tanks, cracking and lubricant in one block (Node, no dependencies):

    node tools/make-refinery-advanced.js          writes blueprints/src/refinery-advanced*.json, prints the strings
    node tools/make-refinery-advanced.js --lua    prints only `["name"] = "string",` lines for blueprints/library.lua
    node tools/make-refinery-advanced.js --draw   draws the block

    refinery-advanced    3 refineries, 1 heavy and 1 light cracking plant, 1 lubricant plant, 3 tanks
    refinery-advanced3   the same with 3 light cracking plants, on the ground the first keeps for them: with 1, the light
                         oil fills up when only gas is taken
    refinery-staged      the first's tiles in the order (and with the recipe) to build them in two goes: the last
                         STAGED buildings are the ground kept (`reserve`), before them one refinery on basic processing

  19 x 18 tiles. No product shares a pipe with another, no pump, no circuit. Every fluid has a column of its own, and
  the plant that turns one into the next stands between the two columns, inputs west, outputs east:

    x 0-1  water, for the plants        x 2   heavy oil      x 3-5   heavy cracking, lubricant, tanks of heavy and light
    x 6    light oil                    x 7-9 light cracking, the tank of gas
    x 10   gas                          x 11  the refineries' outputs: gas on its column, light down x 11, heavy under all
    x 12-16 refineries, one every 5 rows   x 17 crude oil      x 18 water, for the refineries

  Where two would touch, one of them goes under ground. Ports (the tile outside takes a pipe): crude oil north x 17,
  water south x 18, light oil north x 6, petroleum gas north and south x 10, lubricant south x 6.

  Fluid boxes as the game has them (2.1.28, get_fluid_box_pipe_connections), direction 12, from the machine's centre:
  refinery: crude (3,-1), water (3,1), gas (-3,-2), light (-3,0), heavy (-3,2); chemical plant: water (-2,1), oil
  (-2,-1), the product at both (2,-1) and (2,1); a tank facing north: (-1,-2) (2,1) (1,2) (-2,-1), facing east the mirror
  of it. A pipe-to-ground's direction is the side it joins above ground.
*/
'use strict';
const { Grid, write, N, E, S, W } = require('./make-blue-science.js');

const DX = 2; // the columns below are counted from the heavy oil's

function build(light, staged) {
  const parts = [];
  const add = (start, ...args) => parts.push({ start, args });
  const put = (start, name, x, y, size, direction, extra) => add(start, name, x + DX, y, size, size, direction, extra);
  const pipe = (start, x, y0, y1 = y0) => { for (let y = y0; y <= y1; y++) put(start, 'pipe', x, y, 1); };
  const ground = (start, x, y, side) => put(start, 'pipe-to-ground', x, y, 1, side);
  // under rows (or columns) from one tile to the other, each end open away from the other
  const down = (start, x, y0, y1) => { ground(start, x, y0, N); ground(start, x, y1, S); };
  const west = (start, y, x0, x1) => { ground(start, x0, y, E); ground(start, x1, y, W); };
  const F = true, R = false; // built in the first go of `refinery-staged`, or the rest

  put(F, 'storage-tank', 5, 13, 3, 0);                          // gas: the first tank listed is the `fluid_out` one
  pipe(F, 15, 0, 1);                                            // crude oil: its port is building 2 (`fluid_in_at`)
  // refineries
  for (let i = 0; i < 3; i++) {
    const y = 5 * i, first = i === 0;
    put(first ? F : R, 'oil-refinery', 10, y, 5, W, { recipe: staged && first ? 'basic-oil-processing' : 'advanced-oil-processing' });
    put(first ? F : R, 'small-electric-pole', 15, y + 4, 1);
    pipe(first ? F : R, 9, y);                                  // gas, onto its column
    pipe(R, 9, y + 2);                                          // light, down its own
    west(R, y + 4, 9, 1);                                       // heavy, under everything to its column
    pipe(R, 15, y + 3); pipe(R, 16, y + 3);                     // water
    if (i > 0) { pipe(R, 15, y + 1); }
    if (i < 2) {
      down(R, 15, y + 2, y + 5);                                // crude past the water port
      down(R, 16, y + 4, y + 7);                                // water past the crude port
      down(R, 9, y + 3, y + 6);                                 // light past heavy and gas
    }
  }
  // gas column, under the light oil's rows
  pipe(F, 8, 0); down(F, 8, 1, 3); pipe(F, 8, 4, 5); down(F, 8, 6, 8); pipe(F, 8, 9, 10); down(F, 8, 11, 13); pipe(F, 8, 14, 17);
  // light: under the gas column to its own, which goes under the water of the plants
  west(R, 12, 8, 5);
  pipe(R, 4, 0); down(R, 4, 1, 3); pipe(R, 4, 4); down(R, 4, 5, 7); pipe(R, 4, 8); down(R, 4, 9, 11); pipe(R, 4, 12);
  put(R, 'storage-tank', 1, 0, 3, E);
  // heavy
  pipe(R, 0, 4, 10); down(R, 0, 11, 13); pipe(R, 0, 14, 15);
  put(R, 'storage-tank', 1, 5, 3, 0);
  put(R, 'chemical-plant', 1, 10, 3, W, { recipe: 'heavy-oil-cracking' });
  put(R, 'chemical-plant', 1, 15, 3, W, { recipe: 'lubricant' });
  pipe(R, 4, 17);
  // light cracking, from the south
  const rows = [8, 4, 0].slice(0, light);
  for (const y of rows) {
    put(R, 'chemical-plant', 5, y, 3, W, { recipe: 'light-oil-cracking' });
    west(R, y + 2, 4, -1);
  }
  // water: from the refineries' column under the block to the plants'
  pipe(R, 16, 14, 17);
  west(R, 16, 15, 10); west(R, 16, 9, -1);
  pipe(R, 0, 12); pipe(R, -1, 12);
  const joins = [16, 12, ...rows.map(y => y + 2)];              // rows of the column that something joins
  pipe(R, -2, 16);
  for (let i = 1; i < joins.length; i++) {
    const [a, b] = [joins[i], joins[i - 1]];
    if (b - a > 2) down(R, -2, a + 1, b - 1); else pipe(R, -2, a + 1, b - 1);
    pipe(R, -2, a);
  }
  for (const [x, y] of [[9, 13], [3, 13], [6, 11], [6, 7], ...(light > 2 ? [[6, 3]] : [])]) put(R, 'small-electric-pole', x, y, 1);

  const g = new Grid();
  const order = staged ? [...parts.filter(p => p.start), ...parts.filter(p => !p.start)] : parts;
  for (const p of order) g.put(...p.args);
  return { grid: g, rest: parts.filter(p => !p.start).length };
}

function draw(g) {
  const MARK = { 'oil-refinery': 'R', 'chemical-plant': 'C', 'storage-tank': 'T', pipe: '+', 'small-electric-pole': 'p' };
  const rows = [];
  for (const [at, name] of g.taken) { const [x, y] = at.split(',').map(Number); (rows[y] = rows[y] || [])[x] = MARK[name] || '?'; }
  for (const e of g.list) if (e.name === 'pipe-to-ground') rows[e.position.y - 0.5][e.position.x - 0.5] = { 0: '^', 4: '>', 8: 'v', 12: '<' }[e.direction || 0];
  return rows.map(r => Array.from({ length: 19 }, (_, x) => r[x] || '.').join('')).join('\n');
}

const one = build(1, false), three = build(3, false), staged = build(1, true);
if (process.argv.includes('--draw')) {
  for (const b of [one, three]) console.log(draw(b.grid) + '\n' + b.grid.list.length + ' entities\n');
  return;
}
const TEXT = 'Advanced oil: three refineries, a tank for each product, heavy cracking, light cracking';
const strings = {
  'refinery-advanced': write('refinery-advanced', TEXT + ' and lubricant; every fluid on pipes of its own', 'oil-refinery', one.grid),
  'refinery-advanced3': write('refinery-advanced3', TEXT + ' (three plants) and lubricant; every fluid on pipes of its own', 'oil-refinery', three.grid),
  'refinery-staged': write('refinery-staged', 'Advanced oil in two goes: one refinery on basic processing and its gas tank, then the rest', 'oil-refinery', staged.grid),
};
for (const [key, text] of Object.entries(strings)) console.log(process.argv.includes('--lua') ? `  ["${key}"] = "${text}",` : key + '\n' + text + '\n');
if (!process.argv.includes('--lua')) console.log('refinery-staged: reserve = ' + staged.rest);
