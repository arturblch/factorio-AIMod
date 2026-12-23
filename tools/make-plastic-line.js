#!/usr/bin/env node
/*
  A chemical plant making plastic that leaves on a belt (Node, no dependencies):

    node tools/make-plastic-line.js          writes blueprints/src/plastic-line.json and plastic-line2.json, prints the strings
    node tools/make-plastic-line.js --lua    prints only the `["name"] = "string",` lines for blueprints/library.lua

  A plant makes 2 plastic a second of 1 coal and 20 petroleum gas (one refinery on basic processing gives 9 a second). Rows:
  coal on belt y 0, plastic on belt y 1, both the whole width and on; inserters y 2; the plant y 3-5, its gas side south, on a
  row of pipe y 6, the whole width too. So a copy put straight east of it is joined by both belts and the pipe, four tiles more
  for each plant; the bot puts no block with a fluid within two tiles of a pipe that stands (BuildBlueprintTask:touchesPipes),
  so two plants at once are plastic-line2. The coal comes over the plastic by a long-handed inserter (1.2 of the 1 a second), the plastic leaves by a
  fast one (2.31 of the 2). One chest of two open slots (200 plastic) off the plastic belt is the bot's.
  Direction of an inserter = the side it takes from.
*/
'use strict';
const { Grid, write, N, E, S } = require('./make-blue-science.js');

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

const strings = {
  'plastic-line': plasticLine(1, 'plastic-line', 'Plastic line: a chemical plant between a pipe of gas and two belts that go on, coal and plastic; a chest off the plastic'),
  'plastic-line2': plasticLine(2, 'plastic-line2', 'Plastic line of two chemical plants between a pipe of gas and two belts that go on, coal and plastic; a chest off the plastic'),
};
for (const [key, text] of Object.entries(strings)) console.log(process.argv.includes('--lua') ? `  ["${key}"] = "${text}",` : key + '\n' + text + '\n');
