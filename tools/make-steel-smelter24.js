#!/usr/bin/env node
/*
  The big steel smelter: iron ore in, steel out on a belt (Node, no dependencies):

    node tools/make-steel-smelter24.js          writes blueprints/src/steel-smelter24.json, prints the string
    node tools/make-steel-smelter24.js --lua    prints only the `["name"] = "string",` line for blueprints/library.lua

  24 stone furnaces make plates, 24 make steel of them: 7.5 ore a second (a whole lane, 15 electric drills) into 1.5 steel,
  90 a minute. It is steel-smelter's half twice, mirrored about one steel belt, each half twelve pairs long. West to east (x):
      0 ore belt | 1 inserter | 2,3 iron furnace | 4 inserter | 5 plate belt | 6 inserter | 7,8 steel furnace | 9 inserter |
      10 steel belt | and the same back to the ore belt at 20
  One block and not two halves: one end of a drill pair goes to one head, and one splitter inside gives each half half the
  ore, so no lane has to run full (3.75 of 7.5 a second on either ore belt). The steel of the two halves lies on a lane each.

  Lanes, as in steel-smelter: an ore belt has ore on its inner lane (side-loaded in row 2) and coal on its outer one (an
  inserter drops it on the belt above); a plate belt has plates on one lane (the iron furnaces' inserters) and coal on the other.

  The head, rows 0-2, all three ports on the north edge: coal in at x 2, ore in at x 10, coal out at x 18.
    - ore: a splitter under its head, then along row 2 to either side, underground past the plate belts and the coal's inserters
    - coal: east along row 1, a splitter whose second output ends at the first plate belt's inserter; underground past the ore's
      head along row 0; the same splitter for the second plate belt; the end, beside the second ore belt
  The steel leaves south at x 10, row 27; an inserter beside that tile fills one chest of four open slots (400 steel) for the bot.

  The order of the entities matters to the parser: the coal end first, the ore head before the coal head.
  Direction of an inserter = the side it takes from. 21 tiles wide, 28 tall.
*/
'use strict';
const { Grid, write, N, E, S, W } = require('./make-blue-science.js');
const PAIRS = 12, TOP = 3, RIGHT = 20;

function steelSmelter24() {
  const g = new Grid(), last = TOP + 2 * (PAIRS - 1);
  const under = (x, y, type, direction) => g.put('underground-belt', x, y, 1, 1, direction, { type });
  g.belt(18, 0, 18, 0, N);                   // the coal's end, first in the string
  g.belt(10, 0, 10, 0, S);                   // the ore's head
  g.put('splitter', 9, 1, 2, 1, S);
  g.belt(9, 2, 9, 2, W); under(8, 2, 'input', W); under(3, 2, 'output', W); g.belt(2, 2, 1, 2, W);
  g.belt(10, 2, 11, 2, E); under(12, 2, 'input', E); under(17, 2, 'output', E); g.belt(18, 2, 19, 2, E);
  // the coal: in, first splitter, under the ore's head, second splitter, out
  g.belt(2, 0, 2, 0, S);
  g.belt(2, 1, 5, 1, E);
  g.put('splitter', 6, 0, 1, 2, E);
  g.belt(7, 1, 7, 1, S); g.belt(7, 2, 7, 2, W);
  under(7, 0, 'input', E); under(11, 0, 'output', E);
  g.put('splitter', 12, 0, 1, 2, E);
  g.belt(13, 1, 13, 1, S); g.belt(13, 2, 13, 2, E);
  g.belt(13, 0, 17, 0, E);
  g.belt(0, 1, 0, 1, S); g.inserter(1, 1, E);              // onto the top of the ore belts
  g.belt(20, 0, 20, 1, S); g.inserter(19, 0, W);
  g.inserter(6, 2, E); g.inserter(14, 2, W);               // onto the top of the plate belts
  g.pole(1, 0); g.pole(19, 1);
  g.belt(10, TOP, 10, last + 2, S);                        // steel
  for (const [x, a, b] of [[t => t, E, W], [t => RIGHT - t, W, E]]) { // a: the outer side is `b`, the inner `a`
    const furnace = (t, y) => g.put('stone-furnace', Math.min(x(t), x(t + 1)), y, 2, 2);
    g.belt(x(0), 2, x(0), last - 1, S); g.belt(x(0), last, x(0), last, a);
    g.belt(x(5), 2, x(5), last, S); g.belt(x(5), last + 1, x(5), last + 1, a);
    for (let y = TOP; y <= last; y += 2) {
      furnace(2, y); furnace(7, y);
      g.inserter(x(1), y, b);                              // ore and coal into the iron furnace
      g.inserter(x(4), y, b);                              // its plates onto their belt
      g.inserter(x(6), y + 1, b);                          // plates and coal into the steel furnace, a tile downstream
      g.inserter(x(9), y, b);                              // its steel onto the middle belt
    }
    for (let y = TOP + 1; y <= last; y += 4) { g.pole(x(1), y); g.pole(x(4), y); }
  }
  for (let y = TOP + 1; y <= last; y += 4) g.pole(9, y);   // reaches the inserters of x 9 and 11
  g.pole(9, last + 2);
  g.inserter(11, last + 2, W);
  g.put('wooden-chest', 12, last + 2, 1, 1, 0, { bar: 4 });
  return write('steel-smelter24', 'Steel smelter: 24 stone furnaces on iron ore, their plates by belt into 24 more, the steel on one belt that goes on and a chest beside its end',
    'steel-plate', g);
}

const text = steelSmelter24();
console.log(process.argv.includes('--lua') ? `  ["steel-smelter24"] = "${text}",` : 'steel-smelter24\n' + text);
