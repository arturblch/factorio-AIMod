#!/usr/bin/env node
/*
  Writes tests/opening.lua: what the opening test checks, taken from a
  speedrun replay - the burner drills (by ore) and stone furnaces standing at
  each minute of the burner opening, and the minute each final count stood.
    node tools/speedrun-opening.js [<actions.jsonl>]
  <actions.jsonl> is the replay's action log, which the mod no longer carries:
  by default the one in ..\factorio-AIMod-backup-2026-11-30 (Zaspar's 1:59).
  The opening ends where the replay puts its first boiler.
*/
'use strict';
const fs = require('fs');
const path = require('path');

const MOD = path.resolve(__dirname, '..');
const log = process.argv[2] ||
  path.join(MOD, '..', 'factorio-AIMod-backup-2026-11-30', 'tools', 'chain', 'speedruns', 'zaspar-1-59-actions.jsonl');
const KEYS = ['iron', 'copper', 'coal', 'stone', 'furnaces'];
const ORES = { 'iron-ore': 'iron', 'copper-ore': 'copper', coal: 'coal', stone: 'stone' };

const events = fs.readFileSync(log, 'utf8').split('\n').filter(Boolean).map(line => JSON.parse(line));
const end = events.find(e => e.k === 'build' && e.n === 'boiler').t;
const standing = new Map(); // position -> key
const history = [];         // {t, counts} after every change
const counts = () => {
  const c = Object.fromEntries(KEYS.map(k => [k, 0]));
  for (const key of standing.values()) c[key]++;
  return c;
};
for (const e of events) {
  if (e.t >= end) break;
  if (!e.p) continue;
  const at = e.p.map(v => Math.round(v * 2) / 2).join(',');
  const key = e.n === 'burner-mining-drill' ? ORES[e.o] : e.n === 'stone-furnace' ? 'furnaces' : null;
  if (e.k === 'build' && key) standing.set(at, key);
  else if (e.k === 'pick' && key && standing.has(at)) standing.delete(at);
  else continue;
  history.push({ t: e.t, counts: counts() });
}
const goal = history[history.length - 1].counts;
const reached = Object.fromEntries(KEYS.map(k => [k, history.find(h => h.counts[k] >= goal[k]).t / 3600]));
const table = c => '{' + KEYS.map(k => `${k}=${c[k]}`).join(', ') + '}';
const minutes = [];
for (let minute = 1; minute <= Math.floor(end / 3600); minute++) {
  const last = history.filter(h => h.t <= minute * 3600).pop();
  minutes.push(`    [${minute}] = ${table(last ? last.counts : counts())},`);
}

const lua = `-- Written by tools/speedrun-opening.js from ${path.basename(log)}: the burner
-- opening of a speedrun, which ends with its first boiler at minute ${(end / 3600).toFixed(1)}.
-- What the opening test (tests/scenario_test.lua, an order with
-- \`check = "opening"\`) checks and when it stops.
--  - counted: burner mining drills by the ore under them, and stone furnaces,
--    standing (and, in brackets in the log, with fuel);
--  - at: the speedrun's counts at each minute, printed beside the bot's;
--  - goal: the counts at the end of the opening; \`reached\` the speedrun's
--    minute for each;
--  - stop: the run PASSES the moment every goal count stands; it FAILS at
--    \`limit_minutes\`, after \`stall_minutes\` with no counted building added,
--    when the bot gives up a module, dies, or storage can't be saved.
return {
  keys = {${KEYS.map(k => `"${k}"`).join(', ')}},
  at = {
${minutes.join('\n')}
  },
  goal = ${table(goal)},
  reached = {${KEYS.map(k => `${k}=${reached[k].toFixed(1)}`).join(', ')}},
  stop = {limit_minutes = 15, stall_minutes = 3},
};
`;
fs.writeFileSync(path.join(MOD, 'tests', 'opening.lua'), lua);
console.log(lua);
