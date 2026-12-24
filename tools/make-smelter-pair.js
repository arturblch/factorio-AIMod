#!/usr/bin/env node
/*
  The pair of blueprints that belong together, made from the smaller ones (Node, no dependencies):

    node tools/make-smelter-pair.js

  - blueprints/src/drill-pair-merged.json: two of drill-column-belt side by side, their belts joined by a
    splitter into one end (needs logistics researched);
  - blueprints/src/furnace-line24.json: furnace-block-merged twice as long, 24 stone furnaces: what that
    end's one lane (7.5 ore/s: the head side-loads) keeps busy;
  - blueprints/src/steel-furnace-line24.json: furnace-line24 for iron plates, mirrored, its coal out of a chest;
  - the coal row of both furnace blocks (blueprints/src/furnace-block-merged.json is made by hand otherwise).
  Prints their blueprint strings for blueprints/library.lua.
*/
'use strict';
const fs = require('fs');
const path = require('path');
const { encode } = require('./blueprint.js');

const SRC = path.join(__dirname, '..', 'blueprints', 'src');
const NORTH = 0, EAST = 4, SOUTH = 8, WEST = 12;

function entity(list, name, x, y, direction) {
  const e = { name, position: { x, y }, entity_number: list.length + 1 };
  if (direction !== undefined && direction !== NORTH) e.direction = direction;
  list.push(e);
}

function write(file, label, icon, entities) {
  const object = { blueprint: { label, item: 'blueprint', icons: [{ signal: { name: icon }, index: 1 }], entities } };
  fs.writeFileSync(path.join(SRC, file + '.json'), JSON.stringify(object, null, 1) + '\n');
  console.log(file + '\n' + encode(JSON.parse(JSON.stringify(object))) + '\n');
}

// ---- the drills: column A as it is (its belt at x = 3.5), column B seven tiles east, the merger under them
function drills() {
  const column = JSON.parse(fs.readFileSync(path.join(SRC, 'drill-column-belt.json'), 'utf8')).blueprint.entities;
  const list = [];
  const B = 7;
  for (const dx of [0, B]) {
    for (const e of column) {
      // (column B's belt stops a tile early: its last one turns west)
      if (dx === B && e.name === 'transport-belt' && e.position.y === 15.5) continue;
      entity(list, e.name, e.position.x + dx, e.position.y, e.direction);
    }
  }
  // B's belt west to beside A's, then both south into the splitter; one end under its west side
  for (let x = 3.5 + B; x > 4.5; x--) entity(list, 'transport-belt', x, 15.5, WEST);
  entity(list, 'transport-belt', 4.5, 15.5, SOUTH);
  entity(list, 'splitter', 4, 16.5, SOUTH);
  entity(list, 'transport-belt', 3.5, 17.5, SOUTH);
  // nothing laid under the splitter's other side, or half the ore would go onto it
  entity(list, 'small-electric-pole', 4.5, 17.5);
  write('drill-pair-merged', 'Two electric drill columns joined by a splitter into one ore belt', 'electric-mining-drill', list);
}

// ---- coal for the furnaces, on the free tiles of the head's row (the block no taller for it): in from the west
// and off north to the next block; an inserter takes it off that belt into the west feeder, whose lane of the
// ore belt the furnaces' inserters take it from (0.83 a second: 24 furnaces burn 0.54). The end is listed first:
// `sends` coal takes the first end carrying it. The head is listed
// last, after the ore's: a head takes the first item it can, and the coal head's belt reaches the ore inserters.
const COAL_END = ['transport-belt', -2.5, 2.5, NORTH];
const COAL_IN = [['inserter', -1.5, 2.5, WEST], ['transport-belt', -0.5, 2.5, EAST],
  ['transport-belt', -3.5, 2.5, EAST]];

function withCoal(entities) {
  const [, x, y] = COAL_END;
  if (entities.some(e => e.position.x === x && e.position.y === y)) return entities;
  const list = [];
  entity(list, ...COAL_END);
  for (const e of entities) entity(list, e.name, e.position.x, e.position.y, e.direction);
  for (const part of COAL_IN) entity(list, ...part);
  return list;
}

function block() {
  const file = path.join(SRC, 'furnace-block-merged.json');
  const object = JSON.parse(fs.readFileSync(file, 'utf8'));
  object.blueprint.entities = withCoal(object.blueprint.entities);
  fs.writeFileSync(file, JSON.stringify(object, null, 1) + '\n');
  console.log('furnace-block-merged\n' + encode(object) + '\n');
}

// ---- the furnaces: furnace-block-merged with 12 furnaces a side
function furnaces() {
  const list = [];
  const ROWS = 12; // furnaces a side
  const top = 3.5, last = top + 2 * ROWS - 2; // the first and the last inserter row
  const round = last + 2; // the row of the belt round the south end
  // the head: ore side-loads from the east (its east lane), the west feeder is left for coal
  entity(list, 'transport-belt', 2.5, 2.5, WEST);
  entity(list, 'transport-belt', 0.5, 2.5, EAST);
  entity(list, 'transport-belt', 1.5, 2.5, SOUTH);
  // (the last turned into the inserter beside it: a line laid past an open end would get what it carries)
  for (let y = top; y <= last; y++) entity(list, 'transport-belt', 1.5, y, y < last ? SOUTH : EAST);
  for (let i = 0; i < ROWS; i++) {
    const row = top + 2 * i;
    entity(list, 'stone-furnace', 4, row + 0.5);
    entity(list, 'stone-furnace', -1, row + 0.5);
    entity(list, 'inserter', 2.5, row, WEST);   // ore into the east furnace
    entity(list, 'inserter', 5.5, row, WEST);   // its plates onto the plate belt
    entity(list, 'inserter', 0.5, row, EAST);   // ore into the west furnace
    entity(list, 'inserter', -2.5, row, EAST);  // its plates onto the belt going round
  }
  for (let y = 4.5; y <= last; y += 4) {
    for (const x of [-2.5, 2.5, 5.5]) entity(list, 'small-electric-pole', x, y);
  }
  // the plate belt, south to its end; the west one down and round onto it
  for (let y = top; y <= round; y++) entity(list, 'transport-belt', 6.5, y, SOUTH);
  for (let y = top; y < round; y++) entity(list, 'transport-belt', -3.5, y, SOUTH);
  for (let x = -3.5; x <= 5.5; x++) entity(list, 'transport-belt', x, round, EAST);
  const line = withCoal(list);
  write('furnace-line24', '24 stone furnaces either side of an ore belt, all plates on one belt', 'stone-furnace', line);
  return line;
}

// ---- the same for steel: a chest the bot stocks in place of the coal's end, no coal belts, so no head or end for coal;
// mirrored east to west, for the iron comes in from the other side than the ore does
function steelFurnaces(line) {
  const coal = [COAL_END, COAL_IN[2]];
  const kept = line.filter(e => !coal.some(([, x, y]) => e.position.x === x && e.position.y === y));
  if (kept.length !== line.length - 2) throw new Error('the coal belts of furnace-line24 are not where they were');
  const list = [];
  for (const e of kept) entity(list, e.name, 3 - e.position.x, e.position.y, (16 - (e.direction || NORTH)) % 16);
  entity(list, 'iron-chest', 3 - COAL_END[1], COAL_END[2]);
  write('steel-furnace-line24', '24 stone furnaces either side of an iron plate belt, coal out of a chest, all steel on one belt',
    'steel-plate', list);
}

drills();
steelFurnaces(furnaces());
block();
