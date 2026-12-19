#!/usr/bin/env node
/*
  The copper furnace blocks with their plates leaving in the middle of the block (Node, no dependencies):

    node tools/make-copper-lines.js           writes blueprints/src/*-cu.json, puts their strings into blueprints/library.lua and
                                              gives them to CopperFurnaceLine and CopperFurnacesMerged
    node tools/make-copper-lines.js --off     the same, but those two entries go back to the blueprints with the output at the east edge

  furnace-line24 and furnace-block-merged (iron and copper alike) end their plate belt at the east edge of the block,
  x = 6.5, on the last row. Here the last row is laid the other way about, so that the plates leave at x = OUT (0.5, the
  fifth tile of eleven): the west belt keeps running east to it, the east belt turns west along the row to it, and both
  side-load the one belt that goes south at OUT. Nothing else changes (the same buildings and tiles, 11 wide, as tall).

  Why (tools/planner/align.js, 2026-12-17): a consumer of iron and copper plates (RedScienceLine, PreGreenScience) has
  its two heads 6 tiles apart, iron on the west. With the iron blocks' output at their east edge (x = 10 of 11) and a
  copper block against the east side of one (gap 1), the copper output at x = 4 stands 6 tiles on from the iron's: the
  heads of such a consumer meet both lines. Copper blocks are the library's `furnace-line24-cu` (CopperFurnaceLine) and
  `furnace-block-merged-cu` (CopperFurnacesMerged); the iron ones are as before.
*/
'use strict';
const fs = require('fs');
const path = require('path');
const { encode } = require('./blueprint.js');

const SRC = path.join(__dirname, '..', 'blueprints', 'src');
const LIBRARY = path.join(__dirname, '..', 'blueprints', 'library.lua');
const EAST = 4, SOUTH = 8, WEST = 12;
const OUT = 0.5, WEST_X = -3.5, EAST_X = 6.5;

function moved(file, label) {
  const object = JSON.parse(fs.readFileSync(path.join(SRC, file + '.json'), 'utf8'));
  const belts = object.blueprint.entities.filter(e => e.name === 'transport-belt');
  const row = belts.filter(e => e.position.x === EAST_X).reduce((a, e) => Math.max(a, e.position.y), -Infinity);
  const last = belts.filter(e => e.position.x === EAST_X && e.position.y === row)[0];
  if (!last || last.direction !== SOUTH) throw new Error(file + ': the plate belt no longer ends going south at x = ' + EAST_X);
  let n = 0;
  for (const e of belts) {
    if (e.position.y !== row || e.position.x < WEST_X || e.position.x > EAST_X) continue;
    const x = e.position.x;
    const want = x < OUT ? EAST : x === OUT ? SOUTH : WEST;
    e.direction = want;
    n++;
  }
  if (n !== EAST_X - WEST_X + 1) throw new Error(file + ': the last row has ' + n + ' belts, not ' + (EAST_X - WEST_X + 1));
  object.blueprint.label = label;
  fs.writeFileSync(path.join(SRC, file + '-cu.json'), JSON.stringify(object, null, 1) + '\n');
  return encode(JSON.parse(JSON.stringify(object)));
}

const made = {
  'furnace-line24-cu': moved('furnace-line24', '24 stone furnaces either side of an ore belt, all plates on one belt, which leaves in the middle of the last row'),
  'furnace-block-merged-cu': moved('furnace-block-merged', '12 stone furnaces either side of an ore belt, all plates on one belt, which leaves in the middle of the last row'),
};

let lib = fs.readFileSync(LIBRARY, 'utf8');
for (const [name, text] of Object.entries(made)) {
  const line = `  ["${name}"] = "${text}",`;
  const have = new RegExp('^  \\["' + name + '"\\] = ".*",$', 'm');
  if (have.test(lib)) lib = lib.replace(have, () => line);
  else {
    const base = name.replace(/-cu$/, '');
    const at = new RegExp('^  \\["' + base + '"\\] = ".*",$', 'm').exec(lib);
    if (!at) throw new Error('library.lua has no ' + base);
    lib = lib.slice(0, at.index + at[0].length) + '\n' + line + lib.slice(at.index + at[0].length);
  }
  console.log(name + ' ' + text.length + ' characters');
}
const off = process.argv.includes('--off');
for (const [entry, from, cu] of [['CopperFurnacesMerged', 'furnace-block-merged', 'furnace-block-merged-cu'], ['CopperFurnaceLine', 'furnace-line24', 'furnace-line24-cu']]) {
  const to = off ? from : cu;
  const re = new RegExp('(\\{name="' + entry + '", blueprint=")(' + from + '|' + cu + ')(")');
  if (!re.test(lib)) throw new Error('library.lua has no entry ' + entry);
  lib = lib.replace(re, (_, a, b, c) => a + to + c);
}
fs.writeFileSync(LIBRARY, lib);
