#!/usr/bin/env node
/*
  The numbers of the game's prototypes the planner needs, outside the game:
    node tools/prototype-numbers.js <data-raw-dump.json> <out.json>
  <data-raw-dump.json> is what `factorio --dump-data` writes (to script-output/ of its write-data folder; no mod
  runs, so no AIMod): `factorio --config <ini> --mod-directory <mods with only base> --dump-data`.
  Writes recipes (energy, ingredients, results, categories), the crafting machines (speed, size, power) and drills
  (mining speed), resources (mining time, product), the plain belt speeds, the electric inserters (power) and the technologies (prerequisites, recipes
  unlocked, packs, seconds of one lab, trigger; `locked`: the recipes that need one).
*/
'use strict';
const fs = require('fs');
const [dumpPath, outPath] = process.argv.slice(2);
if (!outPath) throw new Error('usage: prototype-numbers.js <data-raw-dump.json> <out.json>');
const raw = JSON.parse(fs.readFileSync(dumpPath, 'utf8'));

function amounts(list) {
  const out = {};
  for (const x of Array.isArray(list) ? list : []) {
    const name = x.name || x[0];
    let amount = x.amount !== undefined ? x.amount : (x.amount_min !== undefined ? (x.amount_min + x.amount_max) / 2 : x[1]);
    if (x.probability !== undefined) amount *= x.probability;
    if (x.type === 'fluid' || x.fluidbox_index !== undefined && x.type === 'fluid') continue;
    if (amount) out[name] = (out[name] || 0) + amount;
  }
  return out;
}
function fluids(list) {
  const out = {};
  for (const x of Array.isArray(list) ? list : []) if (x.type === 'fluid') out[x.name] = (out[x.name] || 0) + (x.amount || 0);
  return out;
}
const power = s => { // "90kW" -> watts
  const m = /^([\d.]+)\s*([kMG]?)W?$/.exec(String(s || '0'));
  return m ? Number(m[1]) * ({ '': 1, k: 1e3, M: 1e6, G: 1e9 }[m[2]]) : 0;
};

const recipes = {};
for (const [name, r] of Object.entries(raw.recipe)) {
  if (name === 'recipe-unknown' || name.startsWith('parameter-')) continue; // placeholders, no ingredients
  const ingredients = r.ingredients || (r.normal && r.normal.ingredients) || [];
  const results = r.results || (r.result ? [{ name: r.result, amount: r.result_count || 1 }] : []);
  recipes[name] = {
    energy: r.energy_required === undefined ? 0.5 : r.energy_required,
    categories: r.categories || [r.category || 'crafting'],
    ingredients: amounts(ingredients), results: amounts(results),
    fluid_in: fluids(ingredients), fluid_out: fluids(results),
  };
}
const machines = {};
for (const type of ['assembling-machine', 'furnace', 'lab', 'chemical-plant' /* a plain crafting-machine type */, 'rocket-silo']) {
  for (const [name, m] of Object.entries(raw[type] || {})) {
    const box = m.collision_box || [[-1, -1], [1, 1]];
    machines[name] = { type, speed: m.crafting_speed || m.researching_speed || 1, categories: m.crafting_categories || (type === 'lab' ? ['research'] : []),
      w: Math.round(box[1][0] - box[0][0] + 0.2), h: Math.round(box[1][1] - box[0][1] + 0.2), power: power(m.energy_usage),
      fuel: !!(m.energy_source && m.energy_source.type === 'burner') };
  }
}
const drills = {};
for (const [name, m] of Object.entries(raw['mining-drill'] || {})) {
  const box = m.collision_box || [[-1, -1], [1, 1]];
  drills[name] = { speed: m.mining_speed, w: Math.round(box[1][0] - box[0][0] + 0.2), power: power(m.energy_usage),
    fuel: !!(m.energy_source && m.energy_source.type === 'burner'), radius: m.resource_searching_radius };
}
const resources = {};
for (const [name, r] of Object.entries(raw.resource || {})) {
  const mp = r.minable || {};
  const result = mp.result || (mp.results && mp.results[0] && mp.results[0].name);
  resources[name] = { time: mp.mining_time, result };
}
const belts = {};
for (const type of ['transport-belt', 'underground-belt', 'splitter']) {
  for (const [name, b] of Object.entries(raw[type] || {})) belts[name] = { type, speed: b.speed, items_per_second: b.speed * 60 * 8 /* 2 lanes x 4 items per tile at speed tiles/tick */ };
}
// (an inserter's draw while it swings: LuaEntityPrototype.get_max_energy_usage gives the same)
const joules = s => power(String(s || '0J').replace(/J$/, 'W')), inserters = {};
for (const [name, i] of Object.entries(raw.inserter || {})) if (i.energy_source && i.energy_source.type === 'electric')
  inserters[name] = { power: 60 * (joules(i.energy_per_movement) * i.extension_speed + joules(i.energy_per_rotation) * i.rotation_speed) };
const boilers = {}, engines = {};
for (const [name, b] of Object.entries(raw.boiler || {})) boilers[name] = { power: power(b.energy_consumption) };
for (const [name, g] of Object.entries(raw.generator || {})) engines[name] = { fluid_usage: g.fluid_usage_per_tick * 60, power: g.max_power_output ? power(g.max_power_output) : null };
// what each technology waits for, what it unlocks and what it takes (tools/make-order.js)
const technologies = {};
for (const [name, t] of Object.entries(raw.technology || {})) {
  if (t.enabled === false || t.hidden) continue;
  technologies[name] = {
    prerequisites: [...(t.prerequisites || [])].sort(),
    unlocks: (Array.isArray(t.effects) ? t.effects : []).filter(e => e.type === 'unlock-recipe').map(e => e.recipe),
    ...(t.unit ? { packs: Object.fromEntries(t.unit.ingredients.map(i => [i[0], i[1] * (t.unit.count || 0)])),
      lab_seconds: (t.unit.count || 0) * t.unit.time } : {}),
    ...(t.research_trigger ? { trigger: t.research_trigger.type } : {}),
  };
}
const locked = Object.entries(raw.recipe).filter(([, r]) => r.enabled === false).map(([name]) => name);
fs.writeFileSync(outPath, JSON.stringify({ recipes, machines, drills, resources, belts, inserters, boilers, engines, technologies, locked }));
console.log(`${Object.keys(recipes).length} recipes, ${Object.keys(machines).length} machines, ${Object.keys(drills).length} drills`);
