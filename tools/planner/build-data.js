#!/usr/bin/env node
/*
  Data for the base planner (tools/planner/index.html), outside the game (Node, no dependencies).

    node tools/planner/build-data.js [maps.json] [plan]

  maps.json: the maps of build-maps.js ({seed: {box, ore, water, blocked, game}}, the ground the game's plan
  was made on and that plan, from -Record runs), default tools/planner/speedrun/maps.json (seeds 1, 4, 42, 950356627). plan: a plan of
  blueprints/orders.lua, default "replay".
  Writes tools/planner/data.js (window.PLANNER_DATA): the maps, the blueprints of blueprints/library.lua
  as the entities of their strings (blueprints.js makes tiles of them), the plan's stages, with what STAGES.md says of each, and the recipes the assemblers of the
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

// ---- blueprint strings: their entities as they are; blueprints.js makes tiles of them as the mod does
function decode(str) {
  const bp = JSON.parse(zlib.inflateSync(Buffer.from(str.trim().slice(1), 'base64')).toString('utf8')).blueprint;
  const entities = [...bp.entities].sort((a, b) => a.entity_number - b.entity_number).map(e => ({
    name: e.name, x: e.position.x, y: e.position.y, ...(e.direction ? { d: e.direction } : {}),
    ...(e.recipe ? { recipe: e.recipe } : {}), ...(e.type ? { type: e.type } : {}), ...(e.bar ? { bar: e.bar } : {}),
  }));
  return { label: bp.label || '', entities };
}

const library = parseLua(fs.readFileSync(path.join(ROOT, 'blueprints', 'library.lua'), 'utf8'));
const blueprints = {};
for (const entry of Object.values(library.entries).filter(e => typeof e === 'object' && e.name)) {
  const keys = Array.isArray(entry.blueprint) ? entry.blueprint : [entry.blueprint];
  const asList = v => v == null ? [] : Array.isArray(v) ? v : [v];
  blueprints[entry.name] = {
    name: entry.name, source: keys.join(', '), resource: entry.resource || null, product: entry.product || null,
    sends: asList(entry.sends), takes: asList(entry.takes), carries: asList(entry.carries), passes: asList(entry.passes), lanes: entry.lanes || null,
    shared: entry.shared || null, fed_by: entry.fed_by || null, keeps: asList(entry.keeps),
    tail: entry.tail || null, anchor: entry.anchor || null, // a power row's tail (Plan:append)
    reserve: entry.reserve || null, bay_of: entry.bay_of || null, // a bay beside a line (Plan:bayOf)
    lab: !!entry.lab,  // labs, planned and put where the bot has the packs near (Plan:origin)
    carried: !!entry.carried,  // a row that later ones carry on (Plan:place_line)
    partial: entry.partial ? entry.partial.min_drills || 1 : 0,
    layouts: keys.map(k => decode(library.blueprints[k] || k)),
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
      reserve: s.reserve || [], optional: !!s.optional, at: s.at || null, needs: s.needs || null, replay: described[s.id] || null,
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
