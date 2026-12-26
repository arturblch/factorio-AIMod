#!/usr/bin/env node
/*
  The power rows with two steam engines a boiler, made from a tile grid like the science blueprints (Node, no
  dependencies):

    node tools/make-power-rows.js          writes blueprints/src/steam-power-{row8,tail8}.json, prints the strings
    node tools/make-power-rows.js --lua    prints only `["name"] = "string",` lines for blueprints/library.lua

  A boiler gives 1.8 MW of steam, an engine makes 0.9 MW of it: with one engine a boiler (steam-power-row4) the boilers
  work at half. Four boilers and eight engines are 7.2 MW on the same pump, the same stretch of shore and the same coal
  belt, five tiles deeper.

    steam-power-row8   an offshore pump at the east end, four boilers, a burner inserter under each off a coal belt that
                       runs west; over each boiler an engine, a pipe and the second engine
    steam-power-tail8  the same with no pump and one belt more in front, carrying on a standing row at its free end. The last boiler of the string
                       (east) is that end, not built (`anchor = 1` in the library)

  The tile between the two engines holds the poles: a small pole reaches 2.5 tiles, the engines of neighbouring boilers
  stand wall to wall, so a pole at the far end (as in row4) would reach the outer engine only. The poles of row4 and of
  steam-power-row stand on the same line (its engines are the inner ones here), so either tail carries on either row.
*/
'use strict';
const { Grid, write, N, E, S, W } = require('./make-blue-science.js');

// ---- rows: outer engines y 0-4, pipes and poles 5, inner engines 6-10, boilers 11-12, inserters 13, belt 14
const BOILERS = [9, 6, 3, 0];                // west tile of each, from the pump on
function row(tail) {
  const g = new Grid();
  for (const x of BOILERS) g.put('boiler', x, 11, 3, 2);
  for (const x of BOILERS) g.put('steam-engine', x, 6, 3, 5);
  for (const x of BOILERS) g.put('pipe', x + 1, 5, 1, 1);
  for (const x of BOILERS) g.put('steam-engine', x, 0, 3, 5);
  if (!tail) g.put('offshore-pump', 12, 12, 1, 1, E);
  for (const x of [9, 3]) g.pole(x, 5);
  for (const x of BOILERS) g.inserter(x + 1, 13, S, 'burner-inserter');
  // coal; the last tile is past the last inserter: ground kept, not built (`reserve = 1` in the library), so that the end
  // hands on to nothing. A tail lays it first, as the belt that joins the row's to its own
  g.belt(tail ? 12 : 11, 14, 0, 14, W);
  if (tail) g.put('boiler', 12, 11, 3, 2);   // the row's end
  return g;
}

const strings = {
  'steam-power-row8': write('steam-power-row8', 'Steam power row: four boilers and eight engines on one pump, 7.2 MW, coal by belt', 'steam-engine', row(false)),
  'steam-power-tail8': write('steam-power-tail8', 'Steam power tail: four boilers and eight engines carrying on a row (the east boiler is the row\'s end)', 'steam-engine', row(true)),
};
for (const [key, text] of Object.entries(strings)) console.log(process.argv.includes('--lua') ? `  ["${key}"] = "${text}",` : key + '\n' + text + '\n');
