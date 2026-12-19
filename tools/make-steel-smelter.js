#!/usr/bin/env node
/*
  The steel smelter: iron ore in, steel on a belt, its furnaces its own (Node, no dependencies):

    node tools/make-steel-smelter.js          writes blueprints/src/steel-smelter.json and puts its string into
                                              blueprints/library.lua (`steel-smelter`)
    node tools/make-steel-smelter.js --lua    prints the library line instead

  (user, 2026-12-18: the steel does not take plates off the iron line any more: it smelts its own ore. And, as in the
  speedrun's furnace wall (Zaspar 1:59, the steel column beside an iron column: plates on the belt between them, the
  steel onto a belt of its own), the steel goes onto a belt.)

  Tiles, west to east (x), six furnace pairs going south:
      -9 steel belt S | -8 inserter | -7,-6 steel furnace B | -5 inserter | -4 plate belt P | -3 inserter |
      -2,-1 iron furnace A | 0 inserter | 1 ore belt
  The iron furnaces A and the steel furnaces B stand level, from row 5 (rows 3 and 4 hold the coal's inserter at the head of
  P). A's inserter drops its plates on P at its first tile, B's inserter takes them off P at its second tile: one tile
  downstream, so every B has plates upstream.
  A stone furnace makes 0.3125 plates a second (3.2 s) and a steel furnace takes 0.3125 plates a second (5 plates in
  16 s): six pairs, 0.375 steel a second, 1.9 ore a second (four electric drills).

  Lanes: A's inserters stand east of P and drop on its west lane; one inserter at the head, west of P, drops coal on the
  east lane (a belt with a lane of coal, a lane of plates: the steel furnaces' inserters take both off it). The ore belt
  carries ore on its east lane (side-loaded at the head) and coal on its west lane (as in furnace-line24).

  Coal comes in on one belt, west of the head row, and a splitter makes two of it:
    - row 2, east to the end beside the ore head (`sends` coal: the next block's head), an inserter on it putting
      coal on the ore belt's west lane;
    - row 3, a short belt whose end an inserter takes coal off onto the top of P.
  The steel runs down S and ends in a chest (inserter at the end, like coal-column): the bot takes it from the chest, and a
  line that wants steel by belt can be given S later. No belt has an open end: each last tile faces the inserter beside it.

  The order of the entities matters to the parser (util/blueprint_string.lua): the coal end first (`sends` coal takes the
  first end carrying it), the ore head before the coal head (a head takes the first item it can).
  12 tiles wide, 17 tall with the chest.
*/
'use strict';
const fs = require('fs');
const path = require('path');
const { encode } = require('./blueprint.js');

const SRC = path.join(__dirname, '..', 'blueprints', 'src');
const LIBRARY = path.join(__dirname, '..', 'blueprints', 'library.lua');
const NORTH = 0, EAST = 4, SOUTH = 8, WEST = 12;
const PAIRS = 6;

const list = [];
function add(name, x, y, direction) {
  const e = { name, position: { x, y }, entity_number: list.length + 1 };
  if (direction !== undefined && direction !== NORTH) e.direction = direction;
  list.push(e);
}
// (tile coordinates: a tile's centre is tile + 0.5)
const c = t => t + 0.5;

const aTop = 5, bTop = 5; // first row of the first iron furnace, of the first steel furnace
const pTop = 3;           // first row of the plate belt: the coal goes on it there
const aLast = aTop + 2 * (PAIRS - 1), bLast = bTop + 2 * (PAIRS - 1); // the rows of the last furnaces' first tiles

// the end the coal leaves by, first in the string
add('transport-belt', c(-3), c(2), NORTH);
// the ore head: ore side-loads from the east (its east lane); the west feeder is left for coal
add('transport-belt', c(2), c(2), WEST);
add('transport-belt', c(1), c(2), SOUTH);
// the ore belt (its last tile turns into the inserter beside it)
for (let y = pTop; y <= aLast; y++) add('transport-belt', c(1), c(y), y < aLast ? SOUTH : WEST);
// the plate belt P: from the first iron furnace to the last steel furnace's inserter
for (let y = pTop; y <= bLast + 1; y++) add('transport-belt', c(-4), c(y), y < bLast + 1 ? SOUTH : WEST);
// the steel belt S, then the inserter and the chest at its end
for (let y = bTop; y <= bLast + 1; y++) add('transport-belt', c(-9), c(y), SOUTH);
for (let i = 0; i < PAIRS; i++) {
  const a = aTop + 2 * i, b = bTop + 2 * i;
  add('stone-furnace', -1, a + 1);       // iron: ore to plates (tiles -2, -1)
  add('inserter', c(0), c(a), EAST);     // ore (and coal) off the ore belt into the iron furnace
  add('inserter', c(-3), c(a), EAST);    // its plates onto P
  add('stone-furnace', -6, b + 1);       // steel: plates to steel (tiles -7, -6)
  add('inserter', c(-5), c(b + 1), EAST); // plates and coal off P into the steel furnace, one tile below A's drop
  add('inserter', c(-8), c(b), EAST);    // its steel onto S
}
add('inserter', c(-9), c(bLast + 2), NORTH);   // the end of S into the chest
add('wooden-chest', c(-9), c(bLast + 3));
// poles: by the ore inserters, by those between the furnaces and P, by those of S (each on the second tile of its pair)
for (let y = aTop + 1; y <= aLast + 1; y += 4) { add('small-electric-pole', c(0), c(y)); add('small-electric-pole', c(-3), c(y)); }
add('small-electric-pole', c(-3), c(4));   // the head: the coal inserters of rows 2 and 3
for (let y = bTop + 1; y <= bLast + 1; y += 4) add('small-electric-pole', c(-8), c(y));
add('small-electric-pole', c(-8), c(bLast + 1)); // the chest's inserter
// the coal on the ore belt's west lane, and on P's east lane
add('inserter', c(-2), c(2), WEST);
add('transport-belt', c(-1), c(2), EAST);
add('transport-belt', c(0), c(2), EAST);
add('inserter', c(-5), c(3), WEST);              // coal off the end of the short belt onto the top of P
// the coal line: in from the west, the splitter (tile -8, rows 2 and 3), the first output east along row 2 to the end,
// the second one tile on to the inserter above; the head is last
for (const x of [-7, -6, -5, -4]) add('transport-belt', c(x), c(2), EAST);
add('transport-belt', c(-7), c(3), EAST);
add('transport-belt', c(-6), c(3), EAST);
add('splitter', c(-8), 3.0, EAST);
add('transport-belt', c(-9), c(2), EAST);

const object = { blueprint: { label: 'Steel smelter: six stone furnaces on iron ore into six steel furnaces by a belt of plates, steel on a belt to a chest, coal on two belts',
  item: 'blueprint', icons: [{ signal: { name: 'steel-plate' }, index: 1 }], entities: list } };
fs.writeFileSync(path.join(SRC, 'steel-smelter.json'), JSON.stringify(object, null, 1) + '\n');
const text = encode(JSON.parse(JSON.stringify(object)));
const line = `  ["steel-smelter"] = "${text}",`;
if (process.argv.includes('--lua')) {
  console.log(line);
} else {
  let lib = fs.readFileSync(LIBRARY, 'utf8');
  const crlf = lib.includes('\r\n');
  if (crlf) lib = lib.replace(/\r\n/g, '\n');
  const have = /^  \["steel-smelter"\] = ".*",$/m;
  if (have.test(lib)) {
    lib = lib.replace(have, () => line);
  } else {
    const after = /^  \["furnace-line24-cu"\] = ".*",$/m.exec(lib) || /^  \["furnace-line24"\] = ".*",$/m.exec(lib);
    if (!after) throw new Error('library.lua has no furnace-line24 to put the string after');
    lib = lib.slice(0, after.index + after[0].length) + '\n' + line + lib.slice(after.index + after[0].length);
  }
  fs.writeFileSync(LIBRARY, crlf ? lib.replace(/\n/g, '\r\n') : lib);
  console.log('steel-smelter ' + text.length + ' characters, ' + list.length + ' entities');
}
