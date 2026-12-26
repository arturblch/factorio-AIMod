#!/usr/bin/env node
/*
  A chemical plant making plastic that leaves on a belt (Node, no dependencies):

    node tools/make-plastic-line.js          writes blueprints/src/plastic-line.json, plastic-line2.json and plastic-plant-belt.json, prints the strings
    node tools/make-plastic-line.js --lua    prints only the `["name"] = "string",` lines for blueprints/library.lua

  A plant makes 2 plastic a second of 1 coal and 20 petroleum gas (one refinery on basic processing gives 9 a second). Rows:
  coal on belt y 0, plastic on belt y 1, both the whole width and on; inserters y 2; the plant y 3-5, its gas side south, on a
  row of pipe y 6, the whole width too. So a copy put straight east of it is joined by both belts and the pipe, four tiles more
  for each plant; the bot puts no block with a fluid within two tiles of a pipe that stands (BuildBlueprintTask:touchesPipes),
  so two plants at once are plastic-line2. The coal comes over the plastic by a long-handed inserter (1.2 of the 1 a second), the plastic leaves by a
  fast one (2.31 of the 2). One chest of two open slots (200 plastic) off the plastic belt is the bot's.
  plastic-plant-belt (2026-12-26) is plastic-plant, tile for tile, with a second way out: an inserter (50 a minute) puts plastic on a belt that
  leaves west, beside the long-handed one into the bot's chest (72), 122 of the 120 the plant makes: the chest gets what it got.
  West, as the coal comes to its head from the south and the east: a belt that left south had no way past it on two maps of four.
  Direction of an inserter = the side it takes from.
*/
'use strict';
const { Grid, write, N, E, S, W } = require('./make-blue-science.js');

// `plants` cells of four tiles, west to east; the chest is by the last one, on the belt with the plastic of all
function plasticLine(plants, file, label) {
  const g = new Grid(), right = 4 * plants - 1;
  g.belt(0, 0, right, 0, E);                 // coal: first, a head takes the first item it can
  g.belt(0, 1, right, 1, E);                 // plastic
  for (let x = 0; x <= right; x += 4) {
    g.put('chemical-plant', x, 3, 3, 3, S, { recipe: 'plastic-bar' });
    g.long(x, 2, N);
    g.pole(x + 1, 2);
    g.inserter(x + 2, 2, S, 'fast-inserter');
  }
  g.inserter(right, 2, N);
  g.put('wooden-chest', right, 3, 1, 1, 0, { bar: 2 });
  for (let x = 0; x <= right; x++) g.put('pipe', x, 6, 1, 1);
  return write(file, label, 'plastic-bar', g);
}

function plasticPlantBelt() {
  const g = new Grid();
  g.put('chemical-plant', 3, 0, 3, 3, E, { recipe: 'plastic-bar' });
  for (let y = 0; y < 3; y++) g.put('pipe', 6, y, 1, 1);
  g.long(2, 1, E);
  g.put('wooden-chest', 0, 1, 1, 1, 0, { bar: 6 });
  g.long(7, 1, E);                           // coal
  g.pole(1, 2);
  g.pole(8, 1);
  g.belt(9, 4, 9, 2, N);
  g.belt(9, 1, 9, 1, W);
  g.inserter(2, 0, E);                       // plastic, onto the belt that leaves
  g.belt(1, 0, 0, 0, W);
  return write('plastic-plant-belt', 'Plastic plant: a chemical plant between a pipe of gas and a belt of coal, its plastic into a chest for the bot and onto a belt that leaves',
    'plastic-bar', g);
}

const strings = {
  'plastic-line': plasticLine(1, 'plastic-line', 'Plastic line: a chemical plant between a pipe of gas and two belts that go on, coal and plastic; a chest off the plastic'),
  'plastic-line2': plasticLine(2, 'plastic-line2', 'Plastic line of two chemical plants between a pipe of gas and two belts that go on, coal and plastic; a chest off the plastic'),
  'plastic-plant-belt': plasticPlantBelt(),
};
for (const [key, text] of Object.entries(strings)) console.log(process.argv.includes('--lua') ? `  ["${key}"] = "${text}",` : key + '\n' + text + '\n');
