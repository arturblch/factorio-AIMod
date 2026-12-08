#!/usr/bin/env node
/*
  Data for the base planner (tools/planner/index.html), outside the game (Node, no dependencies).

    node tools/planner/build-data.js [maps.json] [plan]

  maps.json: the maps of build-maps.js ({seed: {box, ore, water}}, the ore and water around the landing
  of -Record runs), default tools/planner/speedrun/maps.json (seeds 1, 4, 42, 950356627). plan: a plan of
  blueprints/orders.lua, default "replay".
  Writes tools/planner/data.js (window.PLANNER_DATA): the maps, the blueprints of blueprints/library.lua
  as tiles, the plan's stages, with what STAGES.md says of each, and the recipes the assemblers of the
  blueprints make (speedrun/numbers.json) for what they take off a belt.
*/
'use strict';
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

const ROOT = path.join(__dirname, '..', '..');
const [mapArg, planArg] = process.argv.slice(2);
const PLAN = planArg || 'replay';
const MAPS = mapArg || path.join(__dirname, 'speedrun', 'maps.json');

// ---- a reader for the Lua data files: `local NAME = <table>` and `return <table>`, nothing else
function parseLua(text) {
  let i = 0;
  const locals = {};
  function skip() {
    for (;;) {
      while (i < text.length && /\s/.test(text[i])) i++;
      if (text.startsWith('--[[', i)) { const e = text.indexOf(']]', i); i = e < 0 ? text.length : e + 2; }
      else if (text.startsWith('--', i)) { const e = text.indexOf('\n', i); i = e < 0 ? text.length : e + 1; }
      else return;
    }
  }
  function ident() { skip(); const m = /^[A-Za-z_][A-Za-z0-9_]*/.exec(text.slice(i, i + 200)); if (!m) return null; i += m[0].length; return m[0]; }
  function expect(c) { skip(); if (text[i] !== c) throw new Error(`expected ${c} at ${i}: ${text.slice(i, i + 40)}`); i++; }
  function value() {
    skip();
    const c = text[i];
    if (c === '{') return table();
    if (c === '"' || c === "'") {
      let s = ''; i++;
      while (text[i] !== c) { if (text[i] === '\\') { i++; s += ({ n: '\n', t: '\t' })[text[i]] || text[i]; } else s += text[i]; i++; }
      i++; return s;
    }
    const num = /^-?\d+(\.\d+)?/.exec(text.slice(i, i + 40));
    if (num) { i += num[0].length; return Number(num[0]); }
    const id = ident();
    if (id === 'true') return true;
    if (id === 'false') return false;
    if (id === 'nil') return null;
    if (id in locals) return locals[id];
    throw new Error('unknown name ' + id);
  }
  function table() {
    expect('{');
    const arr = [], obj = {};
    let named = false;
    for (;;) {
      skip();
      if (text[i] === '}') { i++; break; }
      if (text[i] === '[') { i++; const k = value(); expect(']'); expect('='); obj[k] = value(); named = true; }
      else {
        const save = i, id = ident();
        skip();
        if (id && text[i] === '=' && text[i + 1] !== '=') { i++; obj[id] = value(); named = true; }
        else { i = save; arr.push(value()); }
      }
      skip();
      if (text[i] === ',' || text[i] === ';') i++;
    }
    if (!named) return arr;
    arr.forEach((v, k) => { obj[k + 1] = v; });
    return obj;
  }
  for (;;) {
    skip();
    if (i >= text.length) return null;
    if (text[i] === ';') { i++; continue; }
    const word = ident();
    if (word === 'local') { const name = ident(); expect('='); locals[name] = value(); }
    else if (word === 'return') return value();
    else throw new Error('unexpected ' + word);
  }
}

// ---- blueprints as tiles
const SIZES = {
  'burner-mining-drill': [2, 2], 'electric-mining-drill': [3, 3], 'stone-furnace': [2, 2], 'steel-furnace': [2, 2],
  'electric-furnace': [3, 3], 'assembling-machine-1': [3, 3], 'assembling-machine-2': [3, 3], 'lab': [3, 3],
  'boiler': [3, 2], 'steam-engine': [3, 5], 'offshore-pump': [1, 1], 'radar': [3, 3], 'splitter': [2, 1],
};
const ONE = /inserter|chest|belt|pole|pipe/;
const MINING_RADIUS = { 'burner-mining-drill': 0.99, 'electric-mining-drill': 2.49 };
const DIR = { 0: [0, -1], 4: [1, 0], 8: [0, 1], 12: [-1, 0] };
const unknown = new Set();

function kind(n) {
  if (n === 'burner-mining-drill') return 'bdrill';
  if (n === 'electric-mining-drill') return 'edrill';
  if (/furnace/.test(n)) return 'furnace';
  if (/^assembling-machine/.test(n)) return 'asm';
  if (n === 'lab') return 'lab';
  if (n === 'boiler') return 'boiler';
  if (n === 'steam-engine') return 'engine';
  if (n === 'offshore-pump') return 'pump';
  if (/underground/.test(n)) return 'ubelt';
  if (/belt|splitter/.test(n)) return 'belt';
  if (/inserter/.test(n)) return 'ins';
  if (/pole/.test(n)) return 'pole';
  if (/chest/.test(n)) return 'chest';
  if (/pipe/.test(n)) return 'pipe';
  return 'other';
}

function decode(str) {
  return JSON.parse(zlib.inflateSync(Buffer.from(str.trim().slice(1), 'base64')).toString('utf8'));
}

// The tiles of one blueprint string, the top left one at 0, 0 (as util/blueprint_string.lua has it):
// buildings {k, n, x, y, w, h, d, mine:[x0,y0,x1,y1]}, water tiles in front of a pump, belt ports.
function shape(str, spec) {
  const bp = decode(str).blueprint;
  const parts = [];
  for (const e of bp.entities) {
    const d = e.direction || 0;
    let [w, h] = SIZES[e.name] || [1, 1];
    if (!SIZES[e.name] && !ONE.test(e.name)) unknown.add(e.name);
    if (d === 4 || d === 12) [w, h] = [h, w];
    const x0 = Math.round(e.position.x - w / 2), y0 = Math.round(e.position.y - h / 2);
    const p = { k: kind(e.name), n: e.name, x: x0, y: y0, w, h, d };
    if (e.recipe) p.r = e.recipe;
    const r = MINING_RADIUS[e.name];
    if (r) p.mine = [Math.floor(e.position.x - r), Math.floor(e.position.y - r), Math.ceil(e.position.x + r) - 1, Math.ceil(e.position.y + r) - 1];
    if (e.name === 'offshore-pump') {
      // the game: its own tile on ground, water in front of it (approximated: the two tiles ahead)
      const [dx, dy] = DIR[d];
      p.water = [[x0 + dx, y0 + dy], [x0 + 2 * dx, y0 + 2 * dy]];
    }
    parts.push(p);
  }
  // shared: the burner buildings last in the string are another blueprint's (RedScienceAtColumn)
  if (spec.shared) {
    let k = parts.length;
    while (k > 0 && /bdrill|furnace/.test(parts[k - 1].k)) parts[--k].shared = true;
  }
  let mx = Infinity, my = Infinity;
  for (const p of parts) {
    mx = Math.min(mx, p.x); my = Math.min(my, p.y);
    if (p.mine) { mx = Math.min(mx, p.mine[0]); my = Math.min(my, p.mine[1]); }
    for (const [x, y] of p.water || []) { mx = Math.min(mx, x); my = Math.min(my, y); }
  }
  let W = 0, H = 0;
  for (const p of parts) {
    p.x -= mx; p.y -= my;
    if (p.mine) p.mine = [p.mine[0] - mx, p.mine[1] - my, p.mine[2] - mx, p.mine[3] - my];
    if (p.water) p.water = p.water.map(([x, y]) => [x - mx, y - my]);
    W = Math.max(W, p.x + p.w, p.mine ? p.mine[2] + 1 : 0); H = Math.max(H, p.y + p.h, p.mine ? p.mine[3] + 1 : 0);
    for (const [x, y] of p.water || []) { W = Math.max(W, x + 1); H = Math.max(H, y + 1); }
  }
  // belt ports: an end with nothing in front, a head that nothing feeds
  const at = new Map();
  for (const p of parts) for (let x = p.x; x < p.x + p.w; x++) for (let y = p.y; y < p.y + p.h; y++) at.set(x + ',' + y, p);
  const belts = parts.filter(p => p.k === 'belt');
  const ports = { out: [], in: [] };
  for (const b of belts) {
    const [dx, dy] = DIR[b.d];
    if (!at.has((b.x + dx) + ',' + (b.y + dy))) ports.out.push([b.x, b.y, b.d]);
    const fed = belts.some(o => o !== b && o.x + DIR[o.d][0] === b.x && o.y + DIR[o.d][1] === b.y);
    if (!fed) ports.in.push([b.x, b.y, b.d]);
  }
  return { label: bp.label || '', w: W, h: H, parts, ports };
}

const library = parseLua(fs.readFileSync(path.join(ROOT, 'blueprints', 'library.lua'), 'utf8'));
const blueprints = {};
for (const entry of Object.values(library.entries).filter(e => typeof e === 'object' && e.name)) {
  const keys = Array.isArray(entry.blueprint) ? entry.blueprint : [entry.blueprint];
  const variants = keys.map(k => shape(library.blueprints[k] || k, entry));
  const asList = v => v == null ? [] : Array.isArray(v) ? v : [v];
  blueprints[entry.name] = {
    name: entry.name, source: keys.join(', '), resource: entry.resource || null, product: entry.product || null,
    sends: asList(entry.sends), takes: asList(entry.takes), shared: entry.shared || null, fed_by: entry.fed_by || null,
    partial: entry.partial ? entry.partial.min_drills || 1 : 0, variants,
  };
}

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
    const id = s.id || `${section.milestone}/${place + 1}`;
    stages.push({
      id, own: !s.id, build: s.build || [], fill: s.fill || [], fill_max: s.fill_max || null, remove: s.remove || [], research: s.research || [],
      optional: !!s.optional, at: s.at || null, needs: s.needs || null, replay: described[s.id] || null,
    });
  });
  sections.push({ milestone: section.milestone, stages });
}
const missing = new Set();
for (const s of sections) for (const st of s.stages) for (const n of [...st.build, ...st.fill]) if (!blueprints[n]) missing.add(n);
if (missing.size) console.warn('not in the library:', [...missing].join(', '));
if (unknown.size) console.warn('sizes unknown, taken as 1x1:', [...unknown].join(', '));

// ---- the maps (build-maps.js: ore and water as runs along rows, [y, x0, length])
const maps = JSON.parse(fs.readFileSync(MAPS, 'utf8'));
for (const m of Object.values(maps)) delete m.counts;

// ---- what the assemblers of the blueprints make: the recipe's time and ingredients, the machine's speed
const numbers = JSON.parse(fs.readFileSync(path.join(__dirname, 'speedrun', 'numbers.json'), 'utf8'));
const recipes = {}, speeds = {};
for (const bp of Object.values(blueprints)) for (const v of bp.variants) for (const p of v.parts) {
  if (p.r && numbers.recipes[p.r]) recipes[p.r] = { energy: numbers.recipes[p.r].energy, ingredients: numbers.recipes[p.r].ingredients, results: numbers.recipes[p.r].results };
  if (p.r && numbers.machines[p.n]) speeds[p.n] = numbers.machines[p.n].speed;
}

// the replay's buildings at each milestone (blueprints/milestones.lua: `need`)
const milestones = Object.values(parseLua(fs.readFileSync(path.join(ROOT, 'blueprints', 'milestones.lua'), 'utf8')))
  .map(m => ({ tech: m.tech, minute: m.minute, need: m.need }));

const out = path.join(__dirname, 'data.js');
const data = { made: new Date().toISOString().slice(0, 10), plan: PLAN, seed: maps['950356627'] ? '950356627' : Object.keys(maps)[0], source: path.relative(ROOT, MAPS), maps, blueprints, sections, milestones, recipes, speeds };
fs.writeFileSync(out, '// written by tools/planner/build-data.js; don\'t edit\nwindow.PLANNER_DATA = ' + JSON.stringify(data) + ';\n');
console.log(`${path.relative(ROOT, out)}: maps ${Object.keys(maps).join(', ')}, ${Object.keys(blueprints).length} blueprints, ${Object.keys(recipes).length} recipes, ` +
  `${sections.reduce((n, s) => n + s.stages.length, 0)} stages, ${(fs.statSync(out).size / 1024).toFixed(0)} KB`);
