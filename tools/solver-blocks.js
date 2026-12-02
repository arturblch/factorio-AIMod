#!/usr/bin/env node
/*
  The blocks of factorio_solver's replay scenario, found in the speedrun base
  they were taken from:
    node tools/solver-blocks.js <entities.json> <out dir>
  <entities.json> is tools/save-entities.ps1's dump of the save. Machines are
  put into blocks the way factorio_solver's calibrate.py does (categorise),
  each block's machines are split into clusters (machines within GAP tiles of
  one another), and the largest cluster is cut out with what stands within
  MARGIN tiles of it - inserters, belts, pipes, poles - but no other block's
  machines. Writes <out dir>/<block>.json (blueprint JSON, for
  tools/blueprint.js encode) and <out dir>/blocks.json (the numbers).
*/
'use strict';
const fs = require('fs');
const path = require('path');

const GAP = 5;    // tiles between two machines' edges still in one cluster
const MARGIN = 3; // tiles around a cluster that belong to it
const VERSION = Number((2n << 48n) + (1n << 32n) + (24n << 16n));

// factorio_solver/calibrate.py: MINES, SMELTERS, ASSEMBLY
const MINES = { 'iron-ore': 'iron_mine', 'copper-ore': 'copper_mine', stone: 'stone_mine', coal: 'coal_mine' };
const SMELTERS = { 'iron-plate': 'iron_smelter', 'copper-plate': 'copper_smelter', 'stone-brick': 'brick_furnace',
  'steel-plate': 'steel_furnace' };
const ASSEMBLY = {
  belt_mall: ['transport-belt', 'iron-gear-wheel', 'inserter', 'fast-transport-belt', 'pipe'],
  green_circuits: ['electronic-circuit'], cable: ['copper-cable'], red_circuits: ['advanced-circuit'],
  blue_circuits: ['processing-unit', 'sulfuric-acid'], plastic: ['plastic-bar'], sulfur: ['sulfur'],
  low_density: ['low-density-structure'], rocket_fuel: ['rocket-fuel'], solid_fuel: ['solid-fuel-from-light-oil'],
  science_red: ['automation-science-pack'], science_green: ['logistic-science-pack'],
  science_blue: ['chemical-science-pack', 'engine-unit'],
  science_purple: ['production-science-pack', 'electric-furnace', 'rail', 'iron-stick', 'productivity-module'],
  science_yellow: ['utility-science-pack', 'flying-robot-frame', 'electric-engine-unit', 'battery'],
};
// half the width of the machines that make up blocks
const HALF = { 'burner-mining-drill': 1, 'electric-mining-drill': 1.5, 'stone-furnace': 1, 'steel-furnace': 1,
  'electric-furnace': 1.5, 'assembling-machine-1': 1.5, 'assembling-machine-2': 1.5, 'assembling-machine-3': 1.5,
  'chemical-plant': 1.5, 'oil-refinery': 2.5, pumpjack: 1.5, lab: 1.5, boiler: 1.5, 'steam-engine': 2.5,
  'offshore-pump': 1, 'rocket-silo': 4.5, beacon: 1.5 };

function categorise(e) {
  if (e.n.endsWith('mining-drill')) return MINES[e.m] || 'other';
  if (e.n.endsWith('furnace')) return SMELTERS[e.r] || 'other';
  if (e.n === 'pumpjack' || e.n === 'oil-refinery') return 'oil_refinery';
  if (e.n === 'boiler' || e.n === 'steam-engine' || e.n === 'offshore-pump') return 'power_plant';
  if (e.n === 'lab') return 'labs';
  if (e.n === 'rocket-silo' || e.n === 'beacon') return 'rocket_silo';
  if (e.n.startsWith('assembling-machine') || e.n === 'chemical-plant') {
    if (e.r && e.r.endsWith('oil-cracking')) return 'oil_refinery';
    const found = Object.entries(ASSEMBLY).find(([, recipes]) => recipes.includes(e.r));
    return found ? found[0] : 'other';
  }
  return null; // no machine: part of whatever block it stands by
}

function touches(a, b) {
  const reach = HALF[a.n] + HALF[b.n] + GAP;
  return Math.abs(a.x - b.x) <= reach && Math.abs(a.y - b.y) <= reach;
}

function clusters(machines) {
  const left = new Set(machines), result = [];
  while (left.size) {
    const first = left.values().next().value;
    left.delete(first);
    const cluster = [first];
    for (let i = 0; i < cluster.length; i++) {
      for (const other of left) {
        if (touches(cluster[i], other)) { cluster.push(other); left.delete(other); }
      }
    }
    result.push(cluster);
  }
  return result.sort((a, b) => b.length - a.length);
}

function cut(cluster, entities) {
  const box = {
    left: Math.min(...cluster.map(e => e.x - HALF[e.n])) - MARGIN,
    right: Math.max(...cluster.map(e => e.x + HALF[e.n])) + MARGIN,
    top: Math.min(...cluster.map(e => e.y - HALF[e.n])) - MARGIN,
    bottom: Math.max(...cluster.map(e => e.y + HALF[e.n])) + MARGIN,
  };
  const inside = e => e.x >= box.left && e.x <= box.right && e.y >= box.top && e.y <= box.bottom;
  const own = new Set(cluster);
  return entities.filter(e => own.has(e) || (!e.block && inside(e)));
}

function blueprint(name, entities) {
  const cx = Math.floor(Math.min(...entities.map(e => e.x))), cy = Math.floor(Math.min(...entities.map(e => e.y)));
  return {
    blueprint: {
      item: 'blueprint', label: name, version: VERSION,
      entities: entities.map((e, i) => {
        const out = { entity_number: i + 1, name: e.n, position: { x: e.x - cx, y: e.y - cy } };
        if (e.d) out.direction = e.d;
        if (e.r && e.t === 'assembling-machine') out.recipe = e.r;
        if (e.u) out.type = e.u;
        return out;
      }),
    },
  };
}

function main() {
  const [dump, out] = process.argv.slice(2);
  if (!out) throw new Error('usage: solver-blocks.js <entities.json> <out dir>');
  const entities = JSON.parse(fs.readFileSync(dump, 'utf8'));
  for (const e of entities) e.block = categorise(e);
  fs.mkdirSync(out, { recursive: true });
  const blocks = {};
  const names = [...new Set(entities.map(e => e.block).filter(Boolean))].sort();
  for (const name of names) {
    const machines = entities.filter(e => e.block === name);
    const found = clusters(machines);
    const part = cut(found[0], entities);
    const count = list => list.reduce((c, e) => (c[e.n] = (c[e.n] || 0) + 1, c), {});
    blocks[name] = {
      machines: count(machines), clusters: found.map(c => c.length), cut: count(part),
      recipes: [...new Set(machines.map(e => e.r).filter(Boolean))].sort(),
      resource: name.endsWith('_mine') ? Object.keys(MINES).find(ore => MINES[ore] === name) : undefined,
    };
    fs.writeFileSync(path.join(out, `${name}.json`), JSON.stringify(blueprint(name, part)));
  }
  const infra = entities.filter(e => !e.block).reduce((c, e) => (c[e.n] = (c[e.n] || 0) + 1, c), {});
  fs.writeFileSync(path.join(out, 'blocks.json'), JSON.stringify({ blocks, infra }, null, 1));
  for (const [name, b] of Object.entries(blocks)) {
    const total = Object.values(b.machines).reduce((a, n) => a + n, 0);
    console.log(`${name}: ${total} machines in ${b.clusters.length} clusters (largest ${b.clusters[0]}), cut ` +
      `${Object.values(b.cut).reduce((a, n) => a + n, 0)} entities`);
  }
  console.log('infrastructure:', Object.entries(infra).sort((a, b) => b[1] - a[1]).map(([n, c]) => `${n} ${c}`).join(', '));
}

main();
