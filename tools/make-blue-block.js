#!/usr/bin/env node
/*
  BlueScienceBlock: engines and chemical science in one blueprint (Node, no dependencies), in place of EngineLine and
  BlueScienceLine2 (tools/make-blue-science.js):

    node tools/make-blue-block.js          writes blueprints/src/blue-science-block.json, prints the string
    node tools/make-blue-block.js --lua    prints only `["name"] = "string",` for blueprints/library.lua

  One gear machine (G) and one pipe machine (P) side by side; an engine machine above the seam between them and one below it
  each reach both, and each hands its engines straight into a chemical science machine (K) beside it. No item made here
  touches a belt.

      . . . . p i K K K     E  engine machine, steel (s) from a chest
      . E E E u i K K K     K  chemical science machine, sulfur (u) from a chest, packs into a chest (p)
      . E E E o L K K K     i  inserter   L  long-handed inserter   o  pole
      . E E E i s L . .
      > > > > > > > > >     iron plates
      > v L L ^ > > > >     advanced circuits; under the two inserters that hand gears and pipes up (v .. ^)
      . . L . o L . . o
      G G G P P P L . .
      G G G P P P . . .
      G G G P P P K K K
      . . i i u i K K K
      . E E E o L K K K
      . E E E . . i . .
      . E E E i s p . .

  Iron runs north of the circuits, as they leave AdvCircuitLine: the other way round the two lines between the blocks cross, and
  the planner finds no way for them (seeds 1 and 950356627). Both belts go on straight past the block, so copies stack at a
  pitch of 9; the pole at the east side reaches the next one's.
  Direction of an inserter = the side it takes from.
*/
'use strict';
const { Grid, write, N, E, S, W } = require('./make-blue-science.js');

function blueScienceBlock() {
  const g = new Grid();
  // the belts first: their heads are the first of the string's entities
  g.belt(0, 4, 8, 4, E);                         // iron plates
  g.belt(0, 5, 0, 5, E);                         // advanced circuits
  g.put('underground-belt', 1, 5, 1, 1, E, { type: 'input' });
  g.put('underground-belt', 4, 5, 1, 1, E, { type: 'output' });
  g.belt(5, 5, 8, 5, E);
  g.machine(0, 7, 'iron-gear-wheel');
  g.machine(3, 7, 'pipe');
  g.long(2, 6, N);                               // iron over the circuit belt
  g.long(5, 6, N);
  // the engine and science machines below
  g.machine(1, 11, 'engine-unit');
  g.inserter(2, 10, N);                          // gears
  g.inserter(3, 10, N);                          // pipes
  g.chest(5, 13);                                // steel
  g.inserter(4, 13, E);
  g.machine(6, 9, 'chemical-science-pack');
  g.long(5, 11, W);                              // engines, machine to machine
  g.long(6, 7, N);                               // advanced circuits
  g.chest(4, 10);                                // sulfur
  g.inserter(5, 10, W);
  g.inserter(6, 12, N);                          // packs
  g.chest(6, 13);
  // and above the belts
  g.machine(1, 1, 'engine-unit');
  g.long(2, 5, S);                               // gears over the iron belt
  g.long(3, 5, S);                               // pipes
  g.chest(5, 3);                                 // steel
  g.inserter(4, 3, E);
  g.machine(6, 0, 'chemical-science-pack');
  g.long(5, 2, W);                               // engines
  g.long(6, 3, S);                               // advanced circuits over the iron belt
  g.chest(4, 1);                                 // sulfur
  g.inserter(5, 1, W);
  g.inserter(5, 0, E);                           // packs
  g.chest(4, 0);
  for (const [x, y] of [[4, 11], [4, 6], [4, 2], [8, 6]]) g.pole(x, y);
  return g;
}

const text = write('blue-science-block', 'Blue science block: a gear and a pipe machine between two engine machines, each engine machine puts its engines straight into a science machine; iron and advanced circuits on belts that go on, steel and sulfur from chests, packs into chests',
  'chemical-science-pack', blueScienceBlock());
console.log(process.argv.includes('--lua') ? `  ["blue-science-block"] = "${text}",` : 'blue-science-block\n' + text);
