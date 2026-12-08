#!/usr/bin/env node
/*
  The pair of blueprints that belong together, made from the smaller ones (Node, no dependencies):

    node tools/make-smelter-pair.js

  - blueprints/src/drill-pair-merged.json: two of drill-column-belt side by side, their belts joined by a
    splitter into one end (needs logistics researched);
  - blueprints/src/furnace-line24.json: furnace-block-merged twice as long, 24 stone furnaces: what that
    end's one lane (7.5 ore/s: the head side-loads) keeps busy.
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
  write('drill-pair-merged', 'Two electric drill columns joined by a splitter into one ore belt', 'electric-mining-drill', list);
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
  for (let y = top; y <= last; y++) entity(list, 'transport-belt', 1.5, y, SOUTH);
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
  write('furnace-line24', '24 stone furnaces either side of an ore belt, all plates on one belt', 'stone-furnace', list);
}

drills();
furnaces();
