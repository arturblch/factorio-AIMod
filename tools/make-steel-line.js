#!/usr/bin/env node
/*
  The iron furnace line with a bay for its steel furnaces (Node, no dependencies):

    node tools/make-steel-line.js          writes blueprints/src/furnace-line24-bay.json, prints its string
    node tools/make-steel-line.js --lua    prints the library line

  blueprints/src/furnace-line24.json (made by tools/make-smelter-pair.js) with its plate belt, which leaves it going
  south at x = 6.5, run on for 12 tiles past six stone furnaces beside it, an inserter taking plates off the belt into
  each (they make steel as soon as steel-processing is researched), none taking the steel out: it stays for the bot, which
  fuels them (no coal belt reaches them). The furnaces, their inserters and poles come last in the string.

  Two library entries read the one string (blueprints/library.lua):
  - IronFurnaceLineBay `reserve = 15`: the line and its belt; the last 15 buildings are kept as ground (`reserved`),
    not built. The plan keeps the ground free (Floorplan.shape), so the steel furnaces have their place beside the
    line and the belts to its consumers go round it.
  - SteelBay `bay_of = "IronFurnaceLineBay"`: only those 15 (the host's `reserve`, the count is written once), built at the stage of the steel, on the spot the
    line has in the plan (the same frame: the same corner). They take plates off the belt that stands.
  Six furnaces (user, 2026-12-17: three looked too few): 0.375 steel a second, 1.9 plates of the line's 7.5. Four lost a coal belt on
  seed 950356627, six did not (eight lost a head); the planner's verdict with six is the same as with three on all four maps.
*/
'use strict';
const fs = require('fs');
const path = require('path');
const { encode } = require('./blueprint.js');

const SRC = path.join(__dirname, '..', 'blueprints', 'src');
const EAST = 4, SOUTH = 8;
const FURNACES = 6;

const line = JSON.parse(fs.readFileSync(path.join(SRC, 'furnace-line24.json'), 'utf8')).blueprint;
const entities = line.entities.map(e => JSON.parse(JSON.stringify(e)));
function add(name, x, y, direction) {
  const e = { name, position: { x, y }, entity_number: entities.length + 1 };
  if (direction) e.direction = direction;
  entities.push(e);
}

// the line's plate belt ends at (6.5, 27.5) going south: go on past the furnaces (built with the line)
const last = entities.filter(e => e.name === 'transport-belt' && e.position.x === 6.5).reduce((a, e) => Math.max(a, e.position.y), 0);
if (last !== 27.5) throw new Error('the plate belt of furnace-line24 no longer ends at (6.5, 27.5): ' + last);
const bottom = 28.5 + 2 * FURNACES - 1;
for (let y = 28.5; y <= bottom; y++) add('transport-belt', 6.5, y, SOUTH);
// the bay, last: furnaces (centre y: tiles y - 1 and y), the inserters off the belt (east of them) into them, poles
const before = entities.length;
for (let i = 0; i < FURNACES; i++) add('stone-furnace', 4, 29 + 2 * i);
for (let i = 0; i < FURNACES; i++) add('inserter', 5.5, 28.5 + 2 * i, EAST);
for (let i = 0; i < FURNACES; i += 2) add('small-electric-pole', 5.5, 29.5 + 2 * i);
const bay = entities.length - before;

const object = { blueprint: { label: line.label.replace(/, all plates on one belt$/, '') + ', its plates run on past a bay of six steel furnaces', item: 'blueprint',
  icons: [{ signal: { name: 'steel-plate' }, index: 1 }], entities } };
fs.writeFileSync(path.join(SRC, 'furnace-line24-bay.json'), JSON.stringify(object, null, 1) + '\n');
const text = encode(JSON.parse(JSON.stringify(object)));
console.error('bay buildings (reserve / keep in library.lua): ' + bay);
console.log(process.argv.includes('--lua') ? '  ["furnace-line24-bay"] = "' + text + '",' : 'furnace-line24-bay\n' + text);
