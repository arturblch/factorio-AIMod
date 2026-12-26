#!/usr/bin/env node
/*
  Data for the base planner (tools/planner/index.html), outside the game (Node, no dependencies).

    node tools/planner/build-data.js [maps.json] [plan]

  maps.json: the maps of build-maps.js ({seed: {box, ore, water, blocked, game}}, the ground the game's plan
  was made on and that plan, from -Record runs), default tools/planner/speedrun/maps.json (seeds 1, 4, 42, 950356627). plan: a plan of
  blueprints/orders.lua, default "base".
  Writes tools/planner/data.js (window.PLANNER_DATA): the maps, the blueprints of blueprints/library.lua
  as the entities of their strings (blueprints.js makes tiles of them), the plan's stages, with what STAGES.md says of each, and the recipes the assemblers of the
  blueprints make (speedrun/numbers.json) for what they take off a belt.
*/
'use strict';
const fs = require('fs');
const path = require('path');
const { parseLua, readLibrary } = require('./lua-data.js');

const ROOT = path.join(__dirname, '..', '..');
const [mapArg, planArg] = process.argv.slice(2);
const PLAN = planArg || 'base';
const MAPS = mapArg || path.join(__dirname, 'speedrun', 'maps.json');

const blueprints = readLibrary(ROOT);

// ---- the plan's stages
const orders = parseLua(fs.readFileSync(path.join(ROOT, 'blueprints', 'orders.lua'), 'utf8'));
if (!orders[PLAN]) throw new Error('no plan ' + PLAN + ' in blueprints/orders.lua; there are ' + Object.keys(orders).join(', '));
const described = {};
for (const line of fs.readFileSync(path.join(ROOT, 'STAGES.md'), 'utf8').split('\n')) {
  const m = /^\| (R\d+) \| ([^|]*) \| ([^|]*) \| ([^|]*) \|([^|]*)\|/.exec(line);
  if (!m) continue;
  described[m[1]] = { time: m[2].trim(), kind: m[3].trim().replace(/\*/g, ''), what: m[4].trim().replace(/\*\*|`/g, '') };
  // a research stage's packs: "packs: 745 automation, 685 logistic; until 44:27"
  const packs = /packs: ([^;]*)/.exec(m[5]);
  if (packs) described[m[1]].packs = Object.fromEntries(packs[1].split(',').map(s => s.trim().split(' ')).map(([n, k]) => [k, Number(n)]));
}
const sections = [];
for (const section of Object.values(orders[PLAN])) {
  const stages = [];
  Object.values(section.stages).forEach((s, place) => {
    const id = s.key || s.id || `${section.milestone}/${place + 1}`;
    stages.push({
      id, own: !s.id, build: s.build || [], fill: s.fill || [], fill_max: s.fill_max || null, remove: s.remove || [], research: s.research || [],
      reserve: s.reserve || [], optional: !!s.optional, on_top: !!s.on_top, at: s.at || null, needs: s.needs || null, replay: described[s.id] || null,
    });
  });
  sections.push({ milestone: section.milestone, stages });
}
const missing = new Set();
for (const s of sections) for (const st of s.stages) for (const n of [...st.build, ...st.fill]) if (!blueprints[n]) missing.add(n);
if (missing.size) console.warn('not in the library:', [...missing].join(', '));

// ---- the maps (build-maps.js: ore and water as runs along rows, [y, x0, length])
const maps = JSON.parse(fs.readFileSync(MAPS, 'utf8'));
for (const m of Object.values(maps)) delete m.counts;

// ---- what the assemblers of the blueprints make: the recipe's time, ingredients and results
const numbers = JSON.parse(fs.readFileSync(path.join(__dirname, 'speedrun', 'numbers.json'), 'utf8'));
const recipes = {}, speeds = {};
for (const bp of Object.values(blueprints)) for (const layout of bp.layouts) for (const e of layout.entities) {
  if (e.recipe && numbers.recipes[e.recipe]) recipes[e.recipe] = { energy: numbers.recipes[e.recipe].energy, ingredients: numbers.recipes[e.recipe].ingredients, results: numbers.recipes[e.recipe].results };
  if (e.recipe && numbers.machines[e.name]) speeds[e.name] = numbers.machines[e.name].speed;
}

// the replay's buildings at each milestone (blueprints/milestones.lua: `need`)
const milestones = Object.values(parseLua(fs.readFileSync(path.join(ROOT, 'blueprints', 'milestones.lua'), 'utf8')))
  .map(m => ({ tech: m.tech, minute: m.minute, need: m.need }));

const out = path.join(__dirname, 'data.js');
const data = { made: new Date().toISOString().slice(0, 10), plan: PLAN, seed: maps['950356627'] ? '950356627' : Object.keys(maps)[0], source: path.relative(ROOT, MAPS), maps, blueprints, sections, milestones, recipes, speeds };
fs.writeFileSync(out, '// written by tools/planner/build-data.js; don\'t edit\nwindow.PLANNER_DATA = ' + JSON.stringify(data) + ';\n');
console.log(`${path.relative(ROOT, out)}: maps ${Object.keys(maps).join(', ')}, ${Object.keys(blueprints).length} blueprints, ${Object.keys(recipes).length} recipes, ` +
  `${sections.reduce((n, s) => n + s.stages.length, 0)} stages, ${(fs.statSync(out).size / 1024).toFixed(0)} KB`);
