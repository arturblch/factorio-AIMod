#!/usr/bin/env node
/*
  The red and green science columns, the block that makes their inserters and belts, and the lab column
  (Node, no dependencies), after the speedrun's science blocks (Zaspar 1:59, .claude/runs/replay-blocks/):
  one machine making an intermediate for many science machines, not one beside each.

    node tools/make-science-columns.js          writes blueprints/src/*.json, prints the strings
    node tools/make-science-columns.js --lua    prints only `["name"] = "string",` lines for blueprints/library.lua

  Belts run south (top to bottom). A segment takes its belts at the top and sends them on at the bottom, straight,
  so copies of one segment named one after another in a stage's `build` stack (Floorplan.stack_step), and the
  belt of packs of one copy goes on into the next.

    red-science-head      one gear machine on the iron belt, which goes on; gears onto a belt of their own
                          (two inserters in, two out: 1.66 gears a second, the 1.0 of ten red machines)
    red-science-segment   two red machines on a copper belt and a gear belt, packs onto a belt (0.2 a second)
    inserter-block        what twelve green machines use: two cable machines into one circuit machine, two gear
                          machines, an inserter machine and a belt machine, on the iron and copper belts, which go
                          on; inserters and transport belts onto a belt each (1.0 a second each at full work)
    green-science-segment two green machines on a transport belt belt and an inserter belt, packs onto a belt
                          (0.167 a second)
    lab-column            four labs, two either side of a red pack belt and a green pack belt

  Rates (assembling machine 1, speed 0.5): gear 1/s, cable 2/s, circuit 1/s, inserter 1/s, transport belt 2/s,
  red pack 0.1/s, green pack 1/12 s. An inserter moves about 0.83 items a second, a fast one 2.3, a long one 1.2:
  a flow above 0.8 gets a fast inserter or two.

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
  machine(x, y, recipe, name = 'assembling-machine-1') { this.put(name, x, y, 3, 3, 0, { recipe }); }
  lab(x, y) { this.put('lab', x, y, 3, 3, 0); }
  inserter(x, y, from, name = 'inserter') { this.put(name, x, y, 1, 1, from); }
  fast(x, y, from) { this.inserter(x, y, from, 'fast-inserter'); }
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
  // every inserter and machine within a pole's supply (5x5), every pole wired to another (7.5 tiles)
  checkPower(label) {
    const poles = this.list.filter(e => e.name === 'small-electric-pole');
    const covered = (x0, y0, x1, y1) => poles.some(p => {
      const px = p.position.x - 0.5, py = p.position.y - 0.5;
      return px + 2 >= x0 && px - 2 <= x1 && py + 2 >= y0 && py - 2 <= y1;
    });
    for (const e of this.list) {
      const powered = /inserter$/.test(e.name) && e.name !== 'burner-inserter' || /assembling|lab/.test(e.name);
      if (!powered) continue;
      const s = /assembling|lab/.test(e.name) ? 3 : 1;
      const x0 = e.position.x - s / 2, y0 = e.position.y - s / 2;
      if (!covered(x0, y0, x0 + s - 1, y0 + s - 1)) throw new Error(`${label}: ${e.name} at ${e.position.x},${e.position.y} has no pole`);
    }
    if (poles.length > 1) for (const p of poles) {
      const near = poles.some(q => q !== p && Math.hypot(q.position.x - p.position.x, q.position.y - p.position.y) <= 7.5);
      if (!near) throw new Error(`${label}: pole at ${p.position.x},${p.position.y} wired to none`);
    }
  }
}

function write(file, label, icon, grid) {
  grid.checkPower(file);
  const object = { blueprint: { label, item: 'blueprint', icons: [{ signal: { name: icon }, index: 1 }], entities: grid.list } };
  fs.writeFileSync(path.join(SRC, file + '.json'), JSON.stringify(object, null, 1) + '\n');
  return encode(JSON.parse(JSON.stringify(object)));
}

// ---- the head of the red column, as a segment with a gear machine on top: x0 copper (goes on), x1 gears (go on),
//   rows 0-2 the gear machine (x2 inserters out onto the gear belt, x6 inserters in off the iron belt at x7, which ends
//   there), rows 3-8 two red machines as in a segment, their packs onto the belt at x7 (goes on). Its ends are the heads
//   of a segment: the segments stand straight on it (the plan joins them in line). The red machines are what makes
//   the copper belt a head (a head is a belt something here takes its item off)
function redScienceHead() {
  const g = new Grid();
  g.belt(0, 0, 0, 8, S);                     // copper plates
  g.belt(1, 0, 1, 8, S);                     // gears
  g.machine(3, 0, 'iron-gear-wheel');
  g.inserter(2, 0, E);                       // two out: 1.66 gears a second at most, the 0.8 of eight red machines
  g.inserter(2, 1, E);
  g.inserter(6, 0, E);                       // two in
  g.inserter(6, 1, E);
  g.belt(7, 0, 7, 1, S);                     // iron plates, ends here, against the pole below it
  for (const y of [3, 6]) {
    g.machine(3, y, 'automation-science-pack');
    g.long(2, y, W);                         // copper, over the gear belt
    g.inserter(2, y + 1, W);                 // gears
    g.inserter(6, y + 1, W);                 // packs out
  }
  g.belt(7, 3, 7, 8, S);                     // red packs, on to the segments
  g.pole(2, 2); g.pole(7, 2); g.pole(2, 5); g.pole(6, 5);   // (7, 2): the iron belt runs out into no free tile
  return write('red-science-head', 'Red science head: a gear machine on the iron belt and two red machines; the copper, gear and pack belts go on into the segments',
    'iron-gear-wheel', g);
}

// ---- two red machines: x0 copper, x1 gears, x2 inserters (long over the gear belt for copper), x3-5 machines,
//   x6 inserters out, x7 the pack belt; 6 rows, so copies stack
function redScienceSegment() {
  const g = new Grid();
  g.belt(7, 0, 7, 5, S);                     // red packs, on to the labs (the first belt: the library's `passes` takes the first free head)
  g.belt(0, 0, 0, 5, S);                     // copper plates
  g.belt(1, 0, 1, 5, S);                     // gears
  for (const y of [0, 3]) {
    g.machine(3, y, 'automation-science-pack');
    g.long(2, y, W);                         // copper, over the gear belt
    g.inserter(2, y + 1, W);                 // gears
    g.inserter(6, y + 1, W);                 // packs out
  }
  g.pole(2, 2);
  g.pole(6, 2);
  return write('red-science-segment', 'Red science segment: two red machines on a copper belt and a gear belt that go on, packs onto a belt that goes on; copies stack',
    'automation-science-pack', g);
}

// ---- two green machines beside the red pack belt, which passes through (it comes from the lab column of the red
//   stage above and goes on to the lab columns below): x0 red packs, x1 green packs, x2 inserters out, x3-5 machines,
//   x6 inserters in, x7 the inserter block's belt: inserters on one lane, transport belts on the other
function greenScienceSegment() {
  const g = new Grid();
  g.belt(0, 0, 0, 5, S);                     // red packs, through (the first belt: the library's `passes` takes the first free head)
  g.belt(1, 0, 1, 5, S);                     // green packs
  for (const y of [0, 3]) {
    g.machine(3, y, 'logistic-science-pack');
    g.inserter(2, y + 1, E);                 // packs out
    g.inserter(6, y, E);                     // inserters and transport belts (a machine takes what it lacks)
    g.inserter(6, y + 1, E);
  }
  g.belt(7, 0, 7, 5, S);                     // inserters and transport belts, a lane each
  g.pole(2, 2);
  g.pole(6, 2);
  return write('green-science-segment', 'Green science segment: two green machines on a belt of inserters and transport belts that goes on, packs onto a belt that goes on beside the red pack belt passing through; copies stack',
    'logistic-science-pack', g);
}

// ---- inserters and transport belts for twelve green machines (1.0 a second each)
//   x0 iron belt (goes on), x1 inserters, column A x2-4: gear B, belt machine, gear A, inserter machine, circuit;
//   x5 inserters; x6 the transport belts (rows 1-4, north, onto the next belt from the side at row 0: its west lane,
//   the left), x7 the product belt (rows 0-14, north; the inserters come on its east lane, the right), column B
//   x6-8 below them: two cable machines either side of the circuit machine's east side; x9 inserters, x10 copper belt
//   (goes on). The product belt leaves at the top, beside the plate heads, to the green column.
function inserterBlock() {
  const g = new Grid();
  const H = 21;
  g.belt(0, 0, 0, H - 1, S);                 // iron plates
  g.belt(10, 0, 10, H - 1, S);               // copper plates
  g.machine(2, 0, 'iron-gear-wheel');        // gear B: for the belt machine (0.5 gears a second)
  g.machine(2, 4, 'transport-belt');
  g.machine(2, 8, 'iron-gear-wheel');        // gear A: for the inserter machine (1.0 a second)
  g.machine(2, 12, 'inserter');
  g.machine(2, 16, 'electronic-circuit');
  g.machine(6, 15, 'copper-cable');          // cable 1 (1.5 a second of its 2)
  g.machine(6, 18, 'copper-cable');          // cable 2
  // iron in
  g.fast(1, 0, W);                           // gear B, 1 plate a second
  g.inserter(1, 4, W);                       // belt machine, 0.5
  g.fast(1, 8, W);                           // gear A, 2 plates a second
  g.inserter(1, 9, W);
  g.fast(1, 12, W);                          // inserter machine, 1
  g.fast(1, 16, W);                          // circuit machine, 1
  // between the machines
  g.inserter(3, 3, N);                       // gears B -> belt machine
  g.fast(3, 11, N);                          // gears A -> inserter machine
  g.fast(3, 15, S);                          // circuits -> inserter machine
  g.fast(5, 16, E);                          // cable 1 -> circuit machine
  g.fast(5, 18, E);                          // cable 2 -> circuit machine
  // copper in
  g.fast(9, 16, E);
  g.fast(9, 19, E);
  // out
  g.fast(5, 4, W);                           // transport belts (2 a craft) onto their belt
  g.belt(6, 4, 6, 1, N);
  g.belt(6, 0, 6, 0, E);                     // onto the product belt from the side
  g.long(5, 13, W);                          // inserters onto theirs, over the transport belt column
  g.belt(7, 14, 7, 0, N);
  for (const [x, y] of [[1, 2], [1, 6], [1, 10], [1, 14], [1, 18], [5, 6], [5, 14], [5, 20], [9, 18]]) g.pole(x, y);
  return write('inserter-block', 'Inserter block: cable, circuit, gear, inserter and belt machines on iron and copper belts that go on; inserters and transport belts onto one belt, a lane each',
    'inserter', g);
}

// ---- four labs, two either side of the pack belts: x0-2 labs, x3 inserters, x4 red packs, x5 green packs,
//   x6 inserters, x7-9 labs; 6 rows, so copies stack
function labColumn() {
  const g = new Grid();
  g.belt(4, 0, 4, 5, S);                     // red packs
  g.belt(5, 0, 5, 5, S);                     // green packs
  for (const y of [0, 3]) {
    g.lab(0, y);
    g.inserter(3, y, E);                     // red, the near belt
    g.long(3, y + 1, E);                     // green, the far one
    g.lab(7, y);
    g.inserter(6, y, W);                     // green, near
    g.long(6, y + 1, W);                     // red, far
  }
  g.pole(3, 2);
  g.pole(6, 2);
  return write('lab-column', 'Lab column: four labs either side of a red and a green pack belt that go on; copies stack',
    'lab', g);
}

// ---- four labs either side of the red pack belt alone, for the red column before there are green packs (a head of
//   green packs on a lab column built then would be planned before anything sends them, and get no belt): x0-2 labs,
//   x3 inserters, x4 red packs (go on to the lab column of the green stage), x5 inserters, x6-8 labs
function labColumnRed() {
  const g = new Grid();
  g.belt(4, 0, 4, 5, S);
  for (const y of [0, 3]) {
    g.lab(0, y);
    g.inserter(3, y + 1, E);
    g.lab(6, y);
    g.inserter(5, y + 1, W);
  }
  g.pole(3, 2);
  g.pole(5, 2);
  return write('lab-column-red', 'Lab column for red packs: four labs either side of a red pack belt that goes on',
    'lab', g);
}

const strings = {
  'red-science-head': redScienceHead(),
  'red-science-segment': redScienceSegment(),
  'green-science-segment': greenScienceSegment(),
  'inserter-block': inserterBlock(),
  'lab-column': labColumn(),
  'lab-column-red': labColumnRed(),
};
if (process.argv.includes('--lua')) {
  for (const [key, text] of Object.entries(strings)) console.log(`  ["${key}"] = "${text}",`);
} else {
  for (const [key, text] of Object.entries(strings)) console.log(key + '\n' + text + '\n');
}
