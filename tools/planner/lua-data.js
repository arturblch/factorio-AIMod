/*
  The mod's Lua data files read outside the game (Node, no dependencies): parseLua, the blueprint strings and the
  entries of blueprints/library.lua. Used by build-data.js and tools/make-order.js.
*/
'use strict';
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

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

// The entries of blueprints/library.lua, {name: entry}, as Blueprints.library (blueprints.js) takes them.
function readLibrary(root) {
  const library = parseLua(fs.readFileSync(path.join(root, 'blueprints', 'library.lua'), 'utf8'));
  const blueprints = {};
  for (const entry of Object.values(library.entries).filter(e => typeof e === 'object' && e.name)) {
    const keys = Array.isArray(entry.blueprint) ? entry.blueprint : [entry.blueprint];
    const asList = v => v == null ? [] : Array.isArray(v) ? v : [v];
    blueprints[entry.name] = {
      name: entry.name, source: keys.join(', '), resource: entry.resource || null, product: entry.product || null,
      sends: asList(entry.sends), takes: asList(entry.takes), carries: asList(entry.carries), passes: asList(entry.passes), lanes: entry.lanes || null, stocks: entry.stocks || null,
      fluid_in: entry.fluid_in || null, fluid_out: entry.fluid_out || null, joins: entry.joins || null, port_of: entry.port_of || null,
      shared: entry.shared || null, fed_by: entry.fed_by || null, takes_from: entry.takes_from || null, keeps: asList(entry.keeps),
      tail: entry.tail || null, anchor: entry.anchor || null, // a power row's tail (Plan:append)
      reserve: entry.reserve || null, bay_of: entry.bay_of || null, // a bay beside a line (Plan:bayOf)
      lab: !!entry.lab,  // labs, planned and put where the bot has the packs near (Plan:origin)
      carried: !!entry.carried,  // a row that later ones carry on (Plan:place_line)
      partial: entry.partial ? entry.partial.min_drills || 1 : 0,
      layouts: keys.map(k => decode(library.blueprints[k] || k)),
    };
  }
  return blueprints;
}

module.exports = { parseLua, decode, readLibrary };
