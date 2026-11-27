#!/usr/bin/env node
'use strict';
/*
  Imports the game data the chain model needs from Factorio's own dump
  (`factorio --dump-data` writes script-output/data-raw-dump.json, every
  prototype after the data stage) into tools/chain/factorio-2.1.json:
  recipes, technologies and the numbers of the machines, nothing more.

    node tools/chain/import.js <data-raw-dump.json> [out.json]

  To make the dump without touching the game's own settings, run the game
  with a config of its own (as tools/run-headless.ps1 does) and only `base`
  enabled in its mod-list.json:
    factorio --config <tmp>/config.ini --mod-directory <tmp>/mods --dump-data
  where config.ini says read-data=__PATH__executable__/../../data and
  write-data=<tmp>/data. Taken from Steam Factorio 2.1.24, base only.
*/
const fs = require('fs');
const path = require('path');

const [, , dumpPath, outArg] = process.argv;
if (!dumpPath) { console.error('usage: node tools/chain/import.js <data-raw-dump.json> [out.json]'); process.exit(2); }
const out = outArg || path.join(__dirname, 'factorio-2.1.json');
const d = JSON.parse(fs.readFileSync(dumpPath, 'utf8'));

// an empty Lua table is dumped as {}, not []
const list = (x) => Array.isArray(x) ? x : [];

// "150kW" -> 150 (kW)
function kw(text) {
  if (typeof text !== 'string') return null;
  const m = /^([\d.]+)\s*([kMG]?)W$/.exec(text);
  if (!m) return null;
  return Number(m[1]) * ({'': 0.001, k: 1, M: 1000, G: 1e6})[m[2]];
}

const recipes = {};
for (const r of Object.values(d.recipe)) {
  const category = (list(r.categories)[0]) || r.category || 'crafting';
  if (category === 'parameters' || r.parameter) continue;
  const amount = (x) => x.amount !== undefined ? x.amount : ((x.amount_min || 0) + (x.amount_max || 0)) / 2;
  recipes[r.name] = {
    category,
    time: r.energy_required !== undefined ? r.energy_required : 0.5,
    enabled: r.enabled !== false,
    ingredients: list(r.ingredients).map(x => ({name: x.name, amount: amount(x), fluid: x.type === 'fluid' || undefined})),
    results: list(r.results).map(x => ({name: x.name, amount: amount(x) * (x.probability !== undefined ? x.probability : 1),
      fluid: x.type === 'fluid' || undefined})),
    main: r.main_product || undefined,
  };
}

const technologies = {};
for (const t of Object.values(d.technology)) {
  const unit = t.unit;
  const tech = {prerequisites: list(t.prerequisites),
    unlocks: list(t.effects).filter(e => e.type === 'unlock-recipe').map(e => e.recipe)};
  if (unit) {
    if (unit.count_formula) tech.infinite = true;
    tech.count = unit.count;
    tech.time = unit.time;
    tech.packs = {};
    for (const [pack, n] of unit.ingredients) tech.packs[pack] = n;
  }
  const trig = t.research_trigger;
  if (trig) {
    if (trig.type === 'craft-item') tech.trigger = {item: trig.item, count: trig.count || 1};
    else if (trig.type === 'mine-entity') tech.trigger = {mine: trig.entities || [trig.entity]};
    else if (trig.type === 'build-entity') tech.trigger = {build: trig.entity};
    else tech.trigger = {other: trig.type};
  }
  technologies[t.name] = tech;
}

const machines = {};
const take = (type, name, fields) => {
  const e = d[type] && d[type][name];
  if (!e) return;
  const m = {type};
  for (const f of fields) if (e[f] !== undefined) m[f] = e[f];
  for (const f of ['energy_usage', 'active_energy_usage', 'max_power_output']) if (m[f] !== undefined) m[f] = kw(m[f]);
  if (e.energy_source) m.energy = e.energy_source.type;
  machines[name] = m;
};
for (const name of Object.keys(d['assembling-machine'] || {})) {
  take('assembling-machine', name, ['crafting_speed', 'energy_usage', 'crafting_categories']);
}
for (const name of Object.keys(d.furnace || {})) take('furnace', name, ['crafting_speed', 'energy_usage', 'crafting_categories']);
for (const name of Object.keys(d['rocket-silo'] || {})) {
  take('rocket-silo', name, ['crafting_speed', 'energy_usage', 'active_energy_usage', 'crafting_categories', 'rocket_parts_required']);
}
for (const name of Object.keys(d['mining-drill'] || {})) take('mining-drill', name, ['mining_speed', 'energy_usage', 'resource_categories']);
for (const name of Object.keys(d.lab || {})) take('lab', name, ['researching_speed', 'energy_usage', 'inputs']);
for (const name of Object.keys(d['offshore-pump'] || {})) take('offshore-pump', name, ['pumping_speed', 'energy_usage']);
for (const name of Object.keys(d.boiler || {})) take('boiler', name, ['energy_consumption']);
for (const name of Object.keys(d.generator || {})) take('generator', name, ['max_power_output', 'fluid_usage_per_tick']);

const resources = {};
for (const r of Object.values(d.resource || {})) {
  resources[r.name] = {category: r.category || 'basic-solid', mining_time: r.minable && r.minable.mining_time,
    infinite: r.infinite || undefined};
}

const result = {source: 'Factorio data-raw-dump, base only', recipes, technologies, machines, resources};
fs.writeFileSync(out, JSON.stringify(result));
console.log('recipes ' + Object.keys(recipes).length + ', technologies ' + Object.keys(technologies).length +
  ', machines ' + Object.keys(machines).length + ' -> ' + out + ' (' + fs.statSync(out).size + ' bytes)');
