#!/usr/bin/env node
/*
  The build order from the goals: what the base has to consist of to give the packs a minute asked for, worked back from
  each goal (design), and a topological sort of the building and the research (makeOrder). docs/build-order.md says why
  it is done this way.

    node tools/make-order.js                   write blueprints/orders.lua from blueprints/base.lua
    node tools/make-order.js --check           exit code 1 when orders.lua is not what base.lua and the library give
    node tools/make-order.js --selftest        the units chosen for the goals, and the sort on bases broken one way
    node tools/make-order.js --explain [stage] the order, each stage with what it goes after and why
    node tools/make-order.js --blocks          what makes each item, phase by phase, and where it falls short
    node tools/make-order.js --rate [n]        what the base needs, phase by phase, to give n packs a minute (without n: the
                                               goal's rate, the replay's over that leg where it has none), against what stands: short, needed only by a
                                               later phase, or by none
    node tools/make-order.js --swap Old=New    what changes when a blueprint is swapped for another of the library
    node tools/make-order.js --upgrade Block:from=to@phase
                                               what changes when the machines of a standing block are replaced on
                                               their tiles (stone-furnace=steel-furnace): the mod can't do it yet,
                                               so this only tells, --swap likewise; nothing is written

  Nodes are the stages of base.lua. An edge is worked out, never written: a stage goes after
    tech      the research that unlocks its buildings and recipes
    on        the blueprint it stands on or is fed by (`shared`, `fed_by`)
    flow      the makers of what it takes: by belt or pipe as many as cover the demand so far, by hand one
    material  the maker of what it is built of that can't be crafted by hand (plates, steel, plastic)
    power     as many engines as cover the draw so far
    labs, packs  a research: labs, and a machine making each pack it takes
    replaces  the blueprints it takes down
    line      the block before it on the same belts (`lines` of base.lua)
    after, tech  what base.lua says by hand (by_hand there: a belt it does not wait for)
  The wanted order of base.lua is kept wherever no edge is against it: a stage is taken in that order, and what it goes
  after is put before it, only then. A loop (coal drills want power, boilers want coal) is broken where a flow
  goes by hand meanwhile, and told; a loop of the other edges is an error.
*/
'use strict';
const fs = require('fs');
const path = require('path');
const { parseLua, readLibrary } = require('./planner/lua-data.js');
const Blueprints = require('./planner/blueprints.js');

const ROOT = path.join(__dirname, '..');
const read = (...p) => fs.readFileSync(path.join(ROOT, ...p), 'utf8');
const N = JSON.parse(read('tools', 'planner', 'speedrun', 'numbers.json'));
const LIBRARY = readLibrary(ROOT);
const MILESTONES = Object.values(parseLua(read('blueprints', 'milestones.lua')));
const COAL_J = 4e6, ENGINE_KW = 900;
// How far a flow may run over what is made before another maker has to stand first. Short of that the machines only run
// that much slower, which costs less than waiting for a whole block.
const OVER = 1.15;
// Engines for so many times what the goal's rate draws. By the machines' full work, as it was counted until 2026-12-23, there
// stood four times what a game drew (6.7 of 26.1 MW at minute 134, seed 4: most machines stand with full output). The game
// drew 0.9-2.1 MW more than the rate says (minutes 93-134), and a block just built fills its belts at full work.
const POWER_OVER = 2;
const PUMP = 1200;   // water a second of an offshore pump
const list = v => v == null ? [] : Array.isArray(v) ? v : [v];
const EPS = 1e-9;

// ------------------------------------------------------------ technologies
const TECH = N.technologies, LOCKED = new Set(N.locked), UNLOCKS = {};
for (const [name, t] of Object.entries(TECH)) for (const r of t.unlocks) (UNLOCKS[r] = UNLOCKS[r] || []).push(name);
function ancestors(name, seen = new Set()) {
  if (!seen.has(name)) { seen.add(name); TECH[name].prerequisites.forEach(p => ancestors(p, seen)); }
  return seen;
}
// (the bot does these itself when it needs what they unlock: crafting so many of an item)
const byCrafting = t => !!TECH[t].trigger && TECH[t].trigger !== 'mine-entity';
function unlocking(recipe) {
  if (!LOCKED.has(recipe)) return null;
  const from = UNLOCKS[recipe] || [];
  if (!from.length) throw new Error('no technology unlocks ' + recipe);
  return from.length === 1 ? from[0] : [...from].sort((a, b) => ancestors(a).size - ancestors(b).size || (a < b ? -1 : 1))[0];
}

// ------------------------------------------------------------ blueprints: what one takes, gives, draws and is made of
const PACKS = new Set(Object.values(TECH).flatMap(t => Object.keys(t.packs || {})));
const byHand = recipe => N.recipes[recipe].categories.includes('crafting');   // (the character's one category)
const MACHINES = { ...N.machines };
const parsed = Blueprints.library(LIBRARY, N.recipes);

// Why stage `s` can't be placed last by the plan of the base (`on_top`, Plan:place_on_top of util/floorplan.lua), or null
function notOnTop(s) {
  if (s.fill || s.reserve || s.reserve_for || s.kept_from) return 'it fills or keeps ground';
  for (const name of list(s.build)) {
    const e = LIBRARY[name] || {};
    if ([e.takes, e.sends, e.carries].some(v => list(v).includes('coal'))) return name + ' has coal on a belt, and the coal lines are laid before';
    // (a shore block that makes no power, as AcidPlant, is placed like a power row but nothing hangs on it)
    const shore = e.resource === 'water' && !blockOf(name).power;
    if (e.lab || e.shared || (e.resource && !e.partial && !shore)) return name + ' is no drill column, belt-fed or shore block';
  }
  return null;
}

// `change`: {from, to}: the block with its machines replaced on their tiles
function blockOf(name, change) {
  const entry = LIBRARY[name], bp = parsed.get(name, null);
  if (!bp) throw new Error(`no blueprint ${name}: ${parsed.problems.filter(p => p.startsWith(name + ' ')).join('; ') || 'not in the library'}`);
  const makes = {}, wants = {}, fluids = new Set(), stock = new Set(), techs = new Set(), cost = {};
  const crafts = [], runs = [], either = [];   // (runs: every machine at full work, for --rate; either: recipes several technologies unlock)
  let draw = 0, boilers = 0, engines = 0, labs = 0;
  const add = (map, item, n) => { map[item] = (map[item] || 0) + n; };
  const types = bp.buildings.map(b => change && b.type === change.from ? change.to : b.type);
  const counted = t => types.filter(x => x === t).length;
  const smelts = i => /-ore$/.test(i || '') || (i === 'stone' && bp.buildings.some(b => (MACHINES[b.type] || {}).type === 'furnace'));
  const ore = list(entry.takes).find(smelts) || (smelts(entry.resource) ? entry.resource : null);
  const plate = ore && (ore === 'stone' ? 'stone-brick' : ore.replace('-ore', '-plate'));
  const per = ore ? N.recipes[plate].ingredients[ore] : 1;   // (two stones a brick)
  const steel = entry.product === 'steel-plate' || list(entry.sends).includes('steel-plate');
  let smelting = 0;
  const effort = m => m.fuel ? { coal: m.power / COAL_J, kw: 0 } : { coal: 0, kw: m.power / 1000 };
  bp.buildings.forEach((b, i) => {
    const type = types[i];
    if (N.recipes[type]) add(cost, type, 1);
    const tech = N.recipes[type] && unlocking(type);
    if (tech) techs.add(tech);
    if (N.drills[type]) {
      const d = N.drills[type];
      // (what a well gives depends on the well)
      add(makes, entry.resource, entry.resource === 'crude-oil' ? Infinity : d.speed / N.resources[entry.resource].time);
      if (d.fuel) add(wants, 'coal', d.power / COAL_J); else draw += d.power / 1000;
      if (entry.resource !== 'crude-oil') runs.push({ rate: d.speed / N.resources[entry.resource].time, takes: {}, gives: { [entry.resource]: 1 }, ...effort(d) });
    } else if (type === 'lab') {
      labs++; draw += MACHINES.lab.power / 1000;
    } else if (MACHINES[type]) {
      const m = MACHINES[type];
      if (m.fuel) add(wants, 'coal', m.power / COAL_J); else draw += m.power / 1000;
      if (m.type === 'furnace') {
        smelting += m.speed;
        // (steel on ore: half of the furnaces make its plates, so one of the block's makes half as much)
        if (steel) runs.push({ rate: m.speed * 0.3125 / (ore ? 10 : 5), takes: { [ore || 'iron-plate']: 5 }, gives: { 'steel-plate': 1 }, ...effort(m) });
        else if (plate) runs.push({ rate: m.speed * 0.3125, takes: { [ore]: per }, gives: { [plate]: 1 }, ...effort(m) });
      }
      else if (b.recipe) {
        const r = N.recipes[b.recipe], rate = m.speed / r.energy, t = unlocking(b.recipe);
        if (t && UNLOCKS[b.recipe].length > 1) either.push(b.recipe); else if (t) techs.add(t);
        for (const f of [...Object.keys(r.fluid_in), ...Object.keys(r.fluid_out)]) fluids.add(f);
        crafts.push({ rate, takes: { ...r.ingredients, ...r.fluid_in }, gives: { ...r.results, ...r.fluid_out }, share: 1 });
        runs.push({ rate, takes: { ...r.ingredients, ...r.fluid_in }, gives: { ...r.results, ...r.fluid_out }, ...effort(m) });
      }
    } else if (N.boilers[type]) { boilers++; add(wants, 'coal', N.boilers[type].power / COAL_J); }
    else if (N.engines[type]) engines++;
    else if (N.inserters[type]) draw += N.inserters[type].power / 1000;
  });
  // (iron sticks come with the railway the rails beside them need: no cheaper technology is researched for them)
  for (const recipe of either) if (![...techs].some(t => UNLOCKS[recipe].some(u => ancestors(t).has(u)))) techs.add(unlocking(recipe));
  // (a machine whose product stays inside runs only as much as the machines after it take)
  const sends = new Set(list(entry.sends)), takes = new Set([...list(entry.takes), ...list(entry.carries)]);
  const inside = item => crafts.reduce((n, c) => n + (c.takes[item] || 0) * c.rate * c.share, 0);
  const full = item => crafts.reduce((n, c) => n + (c.gives[item] || 0) * c.rate, 0);
  for (let pass = 0; pass < 8; pass++) for (const c of crafts) {
    const items = Object.keys(c.gives);
    if (items.every(i => !sends.has(i) && entry.product !== i && crafts.some(o => o.takes[i]))) c.share = Math.min(1, Math.max(...items.map(i => inside(i) / full(i))));
  }
  for (const c of crafts) {
    for (const [item, n] of Object.entries(c.takes)) add(wants, item, n * c.rate * c.share);
    for (const [item, n] of Object.entries(c.gives)) add(makes, item, n * c.rate * c.share);
  }
  if (smelting) {
    const speed = smelting * 0.3125;
    if (steel && ore) { add(makes, 'steel-plate', speed / 2 / 5); add(wants, ore, speed / 2); }   // (half on ore, half on its plates)
    else if (steel) { add(makes, 'steel-plate', speed / 5); add(wants, 'iron-plate', speed); }
    else {
      const smelted = list(entry.takes).includes(ore) ? speed : Math.min(speed, (makes[ore] || 0) / per);
      add(makes, plate, smelted);
      if (makes[ore]) delete makes[ore]; else add(wants, ore, smelted * per);
    }
  }
  if (bp.buildings.some(b => b.type === 'offshore-pump')) {
    delete wants.water;
    if (entry.fluid_out === 'water') { makes.water = PUMP; fluids.add('water'); }
  }
  const gives = [], asks = [];
  for (const [item, n] of Object.entries(makes)) {
    const left = n - (wants[item] || 0);
    if (left <= EPS) continue;
    const carriers = [];
    if (sends.has(item)) carriers.push('belt');
    if (fluids.has(item) || item === 'crude-oil') carriers.push('pipe');
    else if (entry.product === item || (!sends.has(item) && !wants[item])) carriers.push('hand');
    if (carriers.length) gives.push({ item, rate: left, carriers });
  }
  // (machines that only fill a chest for the bot stand still once it is full: they need their feeders, but no share of
  // the flow is counted for them)
  const made = gives.filter(g => bp.buildings.some(b => b.recipe && N.recipes[b.recipe].results[g.item]));
  const idle = made.length > 0 && made.every(g => g.carriers[0] === 'hand' && !PACKS.has(g.item));
  for (const item of new Set([...Object.keys(wants), ...takes])) {
    if (makes[item] || (item === 'water' && entry.resource === 'water')) continue;
    if (!takes.has(item) && !wants[item]) continue;
    const by = takes.has(item) ? 'belt' : fluids.has(item) ? 'pipe' : 'hand';
    asks.push({ item, rate: idle && item !== 'coal' ? 0 : wants[item] || 0, by });
  }
  return { name, gives, asks, runs, techs, cost, draw, fed_by: entry.fed_by || null, power: Math.min(boilers * 1800, engines * ENGINE_KW), labs,
    on: [entry.shared ? Object.values(LIBRARY).filter(e => !e.shared && e.resource === entry.shared && e.source === 'furnace-column4').map(e => e.name) : null,
      entry.fed_by ? [entry.fed_by] : null].filter(Boolean) };
}

// What a list of items is made of that can't be crafted by hand and is not simply mined: plates, steel, plastic...
const MINED = new Set(['wood', 'stone', 'coal', 'iron-ore', 'copper-ore', 'water']);
function materials(cost, out = {}, seen = 0) {
  for (const [item, n] of Object.entries(cost)) {
    if (MINED.has(item)) continue;
    const r = N.recipes[item];
    if (!r || !byHand(item) || Object.keys(r.fluid_in).length || seen > 12) { out[item] = (out[item] || 0) + n; continue; }
    const crafts = n / r.results[item];
    materials(Object.fromEntries(Object.entries(r.ingredients).map(([i, k]) => [i, k * crafts])), out, seen + 1);
  }
  return out;
}

// ------------------------------------------------------------ the sort
// a stage that would have to stand before itself
class Loop extends Error {}

// `choosing`: the units of the kit are still being picked (design), so a stage may name one in `after` that is not there yet
function makeOrder(plan, { swap = {}, upgrade = null, choosing = false } = {}) {
  const real = name => swap[name] || name;
  const cache = new Map();
  const block = name => { if (!cache.has(name)) cache.set(name, blockOf(real(name))); return cache.get(name); };
  const phases = plan.map((p, i) => ({ milestone: p.milestone, index: i, power: p.power, stages: Object.values(p.stages).map(s => ({ ...s, phase: i, key: s.key || s.id })) }));
  if (upgrade) {
    const p = phases.find(q => q.milestone === upgrade.phase);
    if (!p) throw new Error('no phase ' + upgrade.phase);
    p.stages.push({ key: `upgrade of ${upgrade.block}`, phase: p.index, upgrade });
  }
  const stages = phases.flatMap(p => p.stages), byKey = new Map();
  for (const s of stages) {
    if (!s.key) throw new Error(`a stage of ${phases[s.phase].milestone} has neither id nor key`);
    if (byKey.has(s.key)) throw new Error('two stages named ' + s.key);
    byKey.set(s.key, s);
    if (s.on_top && notOnTop(s)) throw new Error(`${s.key} can't be on_top: ${notOnTop(s)}`);
    s.entries = [...list(s.build), ...list(s.fill)];
  }

  // the entries of a stage as the sort sees them; an upgrade's: one for every block it changes, the difference it makes
  const nets = s => {
    if (!s.upgrade) return s.entries.map(name => ({ name, ...block(name) }));
    const { block: name, from, to } = s.upgrade, now = blockOf(real(name)), then = blockOf(real(name), { from, to });
    const size = m => N.machines[m] || Blueprints.ENTITY[m];
    if (!size(from) || !size(to)) throw new Error(`unknown machine ${size(from) ? to : from}`);
    if (size(from).w !== size(to).w || size(from).h !== size(to).h) throw new Error(`${to} does not stand on the tiles of ${from}: a new block (replaces), not an upgrade`);
    const n = parsed.get(real(name), null).buildings.filter(b => b.type === from).length;
    if (!n) throw new Error(`${name} has no ${from}`);
    const copies = stages.filter(o => o !== s && o.phase <= s.phase).flatMap(o => o.entries).filter(e => e === name).length;
    const rate = (l, item) => (l.find(x => x.item === item) || { rate: 0 }).rate;
    return Array.from({ length: copies }, () => ({ name: s.key, labs: 0, on: [[name]], cost: { [to]: n }, draw: then.draw - now.draw, power: 0,
      techs: new Set([unlocking(to)].filter(Boolean)),
      gives: then.gives.map(g => ({ ...g, rate: g.rate - rate(now.gives, g.item) })).filter(g => g.rate > EPS),
      asks: then.asks.map(a => ({ ...a, rate: a.rate - rate(now.asks, a.item) })).filter(a => a.rate > EPS) }));
  };
  for (const s of stages) s.nets = nets(s);

  // ---- the research: each technology in the first phase that needs it, those nothing needs at the end
  const wished = MILESTONES.flatMap(m => m.research), placed = new Set(), wantedBy = {};
  const rank = t => { const i = wished.indexOf(t); return i < 0 ? wished.length : i; };
  for (const p of phases) {
    const need = new Set();
    const want = (t, who) => { for (const a of ancestors(t)) if (!placed.has(a)) { need.add(a); (wantedBy[a] = wantedBy[a] || new Set()).add(who); } };
    for (const s of p.stages) {
      for (const e of s.nets) for (const t of e.techs) want(t, e.name);
      for (const t of Object.keys(s.tech || {})) want(t, s.key);
    }
    want(p.milestone, 'the milestone');
    p.research = [];
    const visit = t => {
      if (!need.has(t) || placed.has(t)) return;
      placed.add(t);
      [...TECH[t].prerequisites].sort((a, b) => rank(a) - rank(b)).forEach(visit);
      p.research.push(t);
    };
    [...need].sort((a, b) => rank(a) - rank(b) || (a < b ? -1 : 1)).forEach(visit);
  }
  for (const p of phases) {
    const m = MILESTONES.find(x => x.tech === p.milestone);
    p.spare = (m ? m.research : []).filter(t => !placed.has(t));
    const own = p.stages.filter(s => s.research);
    if (own.length > 1) throw new Error(`${p.milestone}: one research stage a phase`);
    if (own.length) own[0].techs = p.research;
  }
  const phaseOf = Object.fromEntries(phases.flatMap(p => p.research.map(t => [t, p.index])));

  // ---- the building
  const order = [], done = new Set(), stack = [], alive = [], notes = [];
  const note = (s, text) => notes.push({ stage: s.key, text });
  const has = (e, item, by) => e.gives.some(g => g.item === item && (by === 'any' || g.carriers.includes(by)));
  // what the entries of `all` ask for of `item` (by one carrier, or all): boilers burn for what is drawn, not for all they could
  const askedOf = (all, item, by) => {
    if (item === 'power') return all.reduce((n, a) => n + a.draw, 0);
    const made = all.reduce((n, a) => n + a.power, 0), load = made ? Math.min(1, all.reduce((n, a) => n + a.draw, 0) / made) : 1;
    return all.reduce((n, a) => n + a.asks.filter(x => x.item === item && (!by || x.used === by)).reduce((m, x) => m + x.rate * (a.power && item === 'coal' ? load : 1), 0), 0);
  };
  const rateOf = (e, item) => item === 'power' ? e.power : (e.gives.find(g => g.item === item) || { rate: 0 }).rate;
  const depend = (s, on, why) => { if (on !== s) { if (!s.deps.has(on.key)) s.deps.set(on.key, new Set()); s.deps.get(on.key).add(why); } };

  // Places `o`, or leaves everything as it was when it can't go here for a loop: one of several makers of an item may
  // itself wait for the stage that asks (more pumpjacks for the plastic whose research waits for the first one)
  function attempt(o) {
    const before = [order.length, stack.length, alive.slice(), notes.length];
    try { return place(o); } catch (e) {
      if (!(e instanceof Loop)) throw e;
      o.loop = e;
      for (const x of order.splice(before[0])) done.delete(x);
      stack.length = before[1];
      alive.splice(0, alive.length, ...before[2]);
      notes.length = before[3];
      return false;
    }
  }

  function place(s) {
    if (done.has(s)) return true;
    if (stack.includes(s)) return false;
    stack.push(s);
    s.deps = new Map();
    s.researched = new Set();
    const hard = (o, reason) => {
      if (!o) return;
      if (o.phase > s.phase) throw new Error(`${s.key} goes after ${o.key} (${reason}), which is in a later phase (${phases[o.phase].milestone})`);
      if (!place(o)) throw new Loop(`a loop: ${[...stack.slice(stack.indexOf(o)), o].map(x => x.key).join(' -> ')} (${reason})`);
      depend(s, o, reason);
    };
    // (the stage of the phase that researches `t` goes before; the technology itself is waited for in the game)
    function research(t) {
      s.researched.add(t);
      const at = phases[phaseOf[t]], node = at && at.stages.find(o => o.techs);
      if (node && node !== s && !done.has(node)) hard(node, 'research ' + t);
    }
    for (const [key, reason] of Object.entries(s.after || {})) {
      if (choosing && !byKey.has(key)) continue;
      if (!byKey.has(key)) throw new Error(`${s.key}: after ${key}, which is no stage`);
      hard(byKey.get(key), 'after: ' + reason);
    }
    for (const t of Object.keys(s.tech || {})) research(t);
    const open = phases.slice(0, s.phase + 1).flatMap(p => p.stages);
    // what stands when an entry of this stage is built: what others built, less what it takes down, and its own
    // entries before (which nothing pulled in ahead of this stage may count on)
    const mine = [];
    const old = new Set(s.replaces || []);
    const standing = () => [...alive.filter(a => !old.has(a.name)), ...mine];
    // the makers of `item` standing, enough of them for all that is asked so far and `rate` more; else the next one first
    function supply(item, by, rate, reason) {
      const gives = e => item === 'power' ? e.power > 0 : has(e, item, by);
      const makers = () => standing().filter(gives);
      const used = () => askedOf(standing(), item, by);
      let looped = null;
      for (;;) {
        const now = makers(), total = now.reduce((n, a) => n + rateOf(a, item), 0), asked = used() + rate;
        if (now.length && total * OVER + EPS >= asked) break;
        // (the first stage is the start of the game: it takes what the bot finds, nothing goes before it)
        const next = s === stages[0] ? [] : open.filter(o => !done.has(o) && o !== s && !stack.includes(o) && o.nets.some(gives));
        if (next.some(attempt)) continue;
        if (next.length && !now.length) throw next[0].loop;
        looped = s !== stages[0] && open.find(o => !done.has(o) && o !== s && stack.includes(o) && o.nets.some(gives)) || null;
        if (now.length) {
          if (looped) note(s, `${item}: ${looped.key} brings the rest and goes after it`);
        }
        break;
      }
      const now = makers();
      let sum = 0;
      const asked = used() + rate;
      for (const a of now) { depend(s, a.stage, reason); sum += rateOf(a, item); if (sum * OVER + EPS >= asked) break; }
      return now.length > 0;
    }
    if (s.techs) {
      const packs = new Set(s.techs.flatMap(t => Object.keys(TECH[t].packs || {})));
      s.labs = 1;
      const lab = [...order, ...open.filter(o => !done.has(o))].find(o => o.nets.some(e => e.labs));
      hard(lab, 'labs');
      for (const pack of [...packs].sort()) if (!supply(pack, 'any', 0, 'packs: ' + pack)) note(s, `${pack} crafted by hand: no machine makes it yet`);
      for (const t of s.techs) for (const a of ancestors(t)) if (TECH[a].trigger === 'mine-entity') s.researched.add(a);
      if (s.researched.size) supply('crude-oil', 'pipe', 0, 'its mining researches oil-processing');
    }
    for (const name of s.replaces || []) {
      const builders = open.filter(o => o !== s && o.entries.includes(name));
      if (!builders.length) throw new Error(`${s.key} replaces ${name}, which no stage before it builds`);
      for (const o of builders) hard(o, 'replaces ' + name);
    }
    s.nets.forEach((e, i) => {
      for (const t of e.techs) if (!byCrafting(t)) research(t);
      for (const names of e.on) {
        const host = [...standing()].reverse().find(a => names.includes(a.name));
        if (host) depend(s, host.stage, 'stands at ' + host.name);
        else {
          const later = open.find(o => o !== s && !done.has(o) && o.entries.some(n => names.includes(n)));
          if (!later) throw new Error(`${s.key}: ${e.name} stands at ${names.join(' or ')}, which nothing builds before it`);
          hard(later, 'stands at ' + names.join(' or '));
        }
      }
      for (const a of e.asks) {
        let by = a.by, ok = false;
        // (what the blueprint it is fed by sends comes from that one alone)
        if (e.fed_by && has(block(e.fed_by), a.item, 'belt')) { a.used = by; continue; }
        if ((s.by_hand || {})[a.item]) by = 'hand';
        if (by === 'belt') {
          ok = open.some(o => o.nets.some(n => has(n, a.item, 'belt')) && !stack.includes(o)) || standing().some(n => has(n, a.item, 'belt'));
          if (!ok) by = 'hand';
        }
        a.used = by;
        ok = supply(a.item, by, a.rate, `${a.item} by ${by}`);
        if (!ok && by === 'hand') ok = supply(a.item, 'any', 0, `${a.item} by hand`);
        if (!ok) note(s, `${a.item}: nothing makes it yet, by hand`);
        else if (a.by === 'belt' && by === 'hand') note(s, `${a.item}: ${(s.by_hand || {})[a.item] ? 'by hand until its belt comes (' + s.by_hand[a.item] + ')' : 'no belt brings it yet, by hand'}`);
      }
      for (const item of Object.keys(materials(e.cost)).sort()) {
        let ok = false;
        // (a maker that goes after this stage can't be waited for: no loop, the bot has the material by hand)
        try { ok = supply(item, 'any', 0, `built of ${item}`); } catch (e) { if (!(e instanceof Loop)) throw e; }
        if (!ok && order.length) note(s, `${item} to build it: nothing makes it, smelted by hand`);
      }
      if (e.draw > 0) supply('power', null, e.draw, 'power');
      mine.push({ ...e, stage: s });
    });
    const gone = alive.filter(a => old.has(a.name));
    for (const g of gone) alive.splice(alive.indexOf(g), 1);
    alive.push(...mine);
    for (const g of gone) {
      for (const give of g.gives) if (!alive.some(a => has(a, give.item, 'any'))) throw new Error(`${s.key} replaces ${g.name}, and nothing gives its ${give.item} any more`);
      const left = alive.find(a => a.on.some(names => names.includes(g.name) && !alive.some(h => names.includes(h.name))));
      if (left) throw new Error(`${s.key} replaces ${g.name}, but ${left.name} (${left.stage.key}) stands on it`);
    }
    stack.pop();
    done.add(s);
    order.push(s);
    return true;
  }
  const books = [];
  for (const p of phases) {
    for (const s of p.stages) place(s);
    books.push(book(p));
  }

  // what is made and asked for of each item once a phase stands
  function book(p) {
    const rows = {}, row = item => rows[item] = rows[item] || { made: 0, asked: 0, by: {} };
    for (const a of alive) {
      for (const g of a.gives) { const r = row(g.item); r.made += g.rate; r.by[a.name] = (r.by[a.name] || 0) + 1; }
      for (const x of a.asks) row(x.item);
      if (a.power) { const r = row('power (kW)'); r.made += a.power; r.by[a.name] = (r.by[a.name] || 0) + 1; }
    }
    for (const item of Object.keys(rows)) rows[item].asked = askedOf(alive, item === 'power (kW)' ? 'power' : item);
    return { milestone: p.milestone, rows, standing: [...alive] };
  }

  // ---- what a stage has to say of it: the edges no other edge implies
  const reach = new Map();
  for (const s of order) {
    const all = new Set();
    for (const k of s.deps.keys()) { all.add(k); for (const j of reach.get(k)) all.add(j); }
    reach.set(s.key, all);
  }
  for (const s of order) {
    const direct = [...s.deps.keys()].filter(k => !byKey.get(k).techs || (s.after || {})[k] || s.techs);
    // (what a research stage is there for is said by the technologies: it is not through while the labs work on)
    const stagesNeeded = direct.filter(k => !direct.some(j => j !== k && reach.get(j).has(k)))
      .sort((a, b) => order.indexOf(byKey.get(a)) - order.indexOf(byKey.get(b)));
    const techs = [...s.researched].filter(t => ![...s.researched].some(u => u !== t && ancestors(u).has(t))).sort((a, b) => rank(a) - rank(b));
    s.needs = { ...(s.labs ? { labs: 1 } : {}), ...(techs.length ? { researched: techs } : {}), ...(stagesNeeded.length ? { stages: stagesNeeded } : {}),
      ...(s.made ? { made: s.made } : {}) };
  }
  return { phases: phases.map(p => ({ ...p, stages: order.filter(s => s.phase === p.index) })), order, notes, books, wantedBy, byKey };
}

// ------------------------------------------------------------ writing
const word = /^[A-Za-z_][A-Za-z0-9_]*$/;
function lua(v) {
  if (Array.isArray(v)) return '{' + v.map(lua).join(', ') + '}';
  if (v && typeof v === 'object') return '{' + Object.entries(v).map(([k, x]) => `${word.test(k) ? k : `[${JSON.stringify(k)}]`} = ${lua(x)}`).join(', ') + '}';
  return JSON.stringify(v);
}
const HEADER = `-- Written by tools/make-order.js from blueprints/base.lua and the library: don't edit, change base.lua (or the
-- blueprint) and run it again. How the order is found: docs/build-order.md.
--
-- The build order of each plan, a chain of the replay's milestones (blueprints/milestones.lua):
--   {<plan> = {{milestone=, research=, spare=, stages={{id= or key=, build=, research=, needs=, ...}, ...}}, ...}}
--  - research: the technologies the phase needs, each after its prerequisites; spare: those of the replay nothing of
--    ours needs, for labs with nothing else to do (MilestoneGoalTask.research_until)
--  - power: the engines the phase has to have, kW: twice what its goal's rate draws (util/stage_check.lua); none where the
--    phase has no rate: what all its machines draw at full work
--  - proof: what a Condition calls made: after its first blueprint the stage waits until that much is made (StageTask)
--  - needs: a Condition (controllers/condition.lua), all that has to be there first: of the stages left, the first whose
--    needs hold goes next. Every edge of the graph is in it, by itself or through another stage
-- The other fields of a stage: blueprints/CLAUDE.md, "Build order".
`;
function write(plans) {
  let out = HEADER + 'return {\n';
  for (const [name, result] of Object.entries(plans)) {
    out += `  ${name} = {\n`;
    for (const p of result.phases) {
      out += `    {milestone = ${lua(p.milestone)},\n      research = ${lua(p.research)},\n`;
      if (p.spare.length) out += `      spare = ${lua(p.spare)},\n`;
      if (p.power) out += `      power = ${p.power},\n`;
      out += '      stages = {' + (p.stages.length ? '\n' : '');
      for (const s of p.stages) {
        const f = [s.id ? `id = ${lua(s.id)}` : `key = ${lua(s.key)}`];
        if (s.at) f.push(`at = ${s.at}`);
        if (s.replaces) f.push(`remove = ${lua(s.replaces)}`);
        for (const k of ['build', 'fill', 'fill_max', 'optional', 'on_top']) if (s[k]) f.push(`${k} = ${lua(s[k])}`);
        if (s.techs) f.push(`research = ${lua(s.techs)}`);
        if (Object.keys(s.needs).length) f.push(`needs = ${lua(s.needs)}`);
        for (const k of ['reserve', 'expedition', 'proof']) if (s[k]) f.push(`${k} = ${lua(s[k])}`);
        out += `        {${f.join(',\n          ')}},\n`;
      }
      out += (p.stages.length ? '      ' : '') + '}},\n';
    }
    out += '  },\n';
  }
  return out + '};\n';
}

// ------------------------------------------------------------ telling
const num = n => n === Infinity ? '?' : n >= 100 ? n.toFixed(0) : n.toFixed(2);
const sequence = r => r.order.filter(s => !s.upgrade).map(s => s.key);
function short(r) {   // {phase|item: [made, asked]} where more is asked than made
  const out = {};
  for (const b of r.books) for (const [item, x] of Object.entries(b.rows)) if (x.made > 0 && x.asked > x.made * OVER + EPS) out[b.milestone + '|' + item] = [x.made, x.asked];
  return out;
}
function explain(r, only) {
  for (const p of r.phases) {
    if (only && !p.stages.some(s => s.key === only)) continue;
    if (!only) {
      const packs = {};
      for (const t of p.research) for (const [k, n] of Object.entries(TECH[t].packs || {})) packs[k] = (packs[k] || 0) + n;
      console.log(`\n== ${p.milestone}: research ${p.research.join(', ') || '-'} (${Object.entries(packs).map(([k, n]) => n + ' ' + k).join(', ') || 'no packs'})` +
        (p.spare.length ? `\n   nothing needs: ${p.spare.join(', ')}` : ''));
    }
    for (const s of p.stages) {
      if (only && s.key !== only) continue;
      console.log(`${s.key}: ${s.techs ? 'research ' + s.techs.join(', ') : [...new Set(s.nets.map(e => e.name))].join(', ')}`);
      if (s.researched.size) console.log(`    researched ${[...s.researched].join(', ')}`);
      for (const [k, why] of s.deps) console.log(`    after ${k}: ${[...why].join('; ')}`);
      for (const n of new Set(r.notes.filter(x => x.stage === s.key).map(x => x.text))) console.log(`    ! ${n}`);
    }
  }
}
function blocks(r) {
  const items = [...new Set(r.books.flatMap(b => Object.keys(b.rows)))].sort();
  for (const item of items) {
    console.log(item);
    let last = '';
    for (const b of r.books) {
      const x = b.rows[item];
      if (!x) continue;
      const text = `${num(x.made)} made, ${num(x.asked)} asked${x.asked > x.made * OVER + EPS ? '  SHORT' : ''}  ${Object.entries(x.by).map(([n, k]) => n + ' x' + k).join(', ') || 'nothing makes it'}`;
      if (text !== last) console.log(`  ${b.milestone.padEnd(24)} ${text}`);
      last = text;
    }
  }
}
function rates(r, rate, goals) {
  const legs = tempo(r, rate || goals), minute = n => n === Infinity ? '?' : (n * 60).toFixed(n * 60 < 10 ? 1 : 0);
  for (const [i, leg] of legs.entries()) {
    console.log(`\n== ${leg.milestone}: ${Object.entries(leg.packs).map(([k, n]) => minute(n) + ' ' + k).join(', ')} a minute${rate || goals(i) ? '' : " (the replay's rate)"}; ` +
      `the research alone ${(leg.research.top / leg.pace).toFixed(1)} min`);
    const line = (what, need, made, by) => console.log(`  ${what.padEnd(24)} ${need.padStart(6)} of ${made.padStart(6)}  ${by}`);
    const load = (need, made) => made === Infinity ? 'a well gives what the map has' : need > made * 1.05 ? `SHORT, ${(need / made).toFixed(1)} times as much` : `${Math.round(100 * need / made)} %`;
    const count = blocks => Object.entries(blocks.reduce((m, a) => ({ ...m, [a.name]: (m[a.name] || 0) + 1 }), {})).map(([n, k]) => n + ' x' + k).join(', ');
    const labs = leg.labBlocks.reduce((n, a) => n + a.labs, 0), all = leg.standing.reduce((n, a) => n + a.labs, 0);
    line('labs', leg.labs.toFixed(1), String(labs), (labs ? load(leg.labs, labs) : 'none') + (!leg.byBelt ? '  all by hand: no belt brings these packs' : all > labs ? `  and ${all - labs} no belt brings all these packs` : ''));
    for (const item of Object.keys(leg.need).sort()) {
      const made = leg.made(item), power = item === 'power', show = power ? n => (n / 1000).toFixed(1) : minute;
      if (!(leg.need[item] > EPS) || item === 'water' || (!made && !leg.science[item])) continue;
      const building = leg.need[item] - (leg.science[item] || 0);
      line(power ? 'power, MW' : item, show(leg.need[item]), show(made), made ? `${load(leg.need[item], made)}  ${count(leg.makers(item).map(x => x.block))}${building > 0.1 * leg.need[item] && !power ? `, for building ${minute(building)}` : ''}` : 'nothing makes it');
    }
    const told = {};
    for (const x of [...leg.built].sort((a, b) => (a.first === null ? legs.length : a.first) - (b.first === null ? legs.length : b.first))) if (x.first !== i && x.first !== undefined) {
      const when = x.first === null ? '  no phase needs' : `  needed only from ${legs[x.first].milestone} on`;
      (told[when] = told[when] || []).push({ name: `${x.block.stage.key} ${x.block.name}` });
    }
    for (const [when, blocks] of Object.entries(told)) console.log(`${when}: ${count(blocks)}`);
  }
}
function differences(a, b) {
  const x = sequence(a), y = sequence(b);
  console.log(x.join() === y.join() ? 'the order: the same' : `the order was: ${x.join(' ')}\nthe order is:  ${y.join(' ')}`);
  for (const k of y) {
    const p = lua(a.byKey.get(k).needs), q = lua(b.byKey.get(k).needs);
    if (p !== q) console.log(`${k} needs: ${p}\n  now: ${q}`);
  }
  a.phases.forEach((p, i) => {
    const q = b.phases[i];
    if (p.research.join() !== q.research.join()) console.log(`${p.milestone} research: ${p.research.join(', ')}\n  now: ${q.research.join(', ')}`);
  });
  const told = {};
  for (let i = 0; i < a.books.length; i++) for (const item of new Set([...Object.keys(a.books[i].rows), ...Object.keys(b.books[i].rows)])) {
    const p = a.books[i].rows[item] || { made: 0, asked: 0 }, q = b.books[i].rows[item] || { made: 0, asked: 0 };
    const text = `${item}: ${num(p.made)} made, ${num(p.asked)} asked -> ${num(q.made)}, ${num(q.asked)}${q.asked > q.made * OVER + EPS ? '  SHORT' : ''}`;
    if ((num(p.made) !== num(q.made) || num(p.asked) !== num(q.asked)) && told[item] !== text) console.log(`from ${a.books[i].milestone}, ${text}`);
    told[item] = text;
  }
}

// ------------------------------------------------------------ the rate of science, and what it asks of the base
// What a block takes to give `out` ({item: a second}): only the machines on the way to it run, and only as much as that.
function runBlock(block, out) {
  const inside = new Set(block.runs.flatMap(c => Object.keys(c.gives)));
  const full = {};
  for (const c of block.runs) for (const [i, n] of Object.entries(c.gives)) full[i] = (full[i] || 0) + n * c.rate;
  let need = { ...out }, load = [];
  for (let pass = 0; pass < 10; pass++) {
    load = block.runs.map(c => Math.max(...Object.keys(c.gives).map(i => (need[i] || 0) / full[i])));
    need = { ...out };
    block.runs.forEach((c, k) => { for (const [i, n] of Object.entries(c.takes)) need[i] = (need[i] || 0) + n * c.rate * load[k]; });
  }
  const takes = Object.fromEntries(Object.entries(need).filter(([i]) => !inside.has(i) && !(i in out)));
  const sum = key => block.runs.reduce((n, c, k) => n + c[key] * load[k], 0);
  if (sum('coal')) takes.coal = (takes.coal || 0) + sum('coal');
  return { takes, kw: sum('kw') };
}
// The packs of a list of technologies: {count: {pack: n}, top: of the pack most asked for, seconds: of one lab}
function packsOf(techs) {
  const count = {};
  let seconds = 0;
  for (const t of techs) {
    for (const [k, n] of Object.entries(TECH[t].packs || {})) count[k] = (count[k] || 0) + n;
    seconds += TECH[t].lab_seconds || 0;
  }
  return { count, top: Math.max(0, ...Object.values(count)), seconds };
}
// Phase by phase, what `rate` packs a minute of the colour most asked for (the others by their share of the phase's
// research) take of every item, with what the phase's blueprints are built of spread over the replay's minutes for the leg. Not in it: belts,
// poles and pipes between the blocks, what the bot crafts for itself, the labs' speed bonus. A flow a belt brings is
// asked of the makers with a belt alone (a burner furnace feeds nobody but the bot).
// (`rate`: a number for every phase, or a function of its index, as the goals of base.lua give it)
function tempo(r, rate) {
  const legs = r.books.map((b, i) => {
    const m = MILESTONES.findIndex(x => x.tech === b.milestone), before = m > 0 ? MILESTONES[m - 1].minute : 0;
    const minutes = MILESTONES[m].minute - before;
    const research = packsOf(r.phases[i].research), pace = (typeof rate === 'function' ? rate(i) : rate) || packsOf(MILESTONES[m].research).top / minutes;
    const packs = Object.fromEntries(Object.entries(research.count).map(([k, n]) => [k, pace / 60 * n / research.top]));
    const base = { ...packs };   // (and with what the phase builds)
    for (const s of r.phases[i].stages) for (const e of s.nets) for (const [item, n] of Object.entries(materials(e.cost))) base[item] = (base[item] || 0) + n / minutes / 60;
    const labs = research.top ? pace / 60 * research.seconds / research.top : 0;
    const makers = item => {
      const all = b.standing.filter(a => item === 'power' ? a.power : a.gives.some(g => g.item === item));
      const lines = all.filter(a => item !== 'power' && a.gives.some(g => g.item === item && g.carriers.some(c => c !== 'hand')));
      return (lines.length ? lines : all).map(a => ({ block: a, rate: item === 'power' ? a.power : a.gives.find(g => g.item === item).rate }));
    };
    const made = item => makers(item).reduce((n, x) => n + x.rate, 0);
    // (coal wants power wants coal: until it settles)
    const settle = start => {
      let need = { ...start };
      for (let pass = 0; pass < 40; pass++) need = spread(need, start);
      return need;
    };
    const spread = (need, start) => {
      const next = { ...start, power: labs * MACHINES.lab.power / 1000 }, outs = new Map();
      for (const item of Object.keys(need)) {
        const total = made(item);
        if (!total || total === Infinity || item === 'power') continue;
        for (const x of makers(item)) { if (!outs.has(x.block)) outs.set(x.block, {}); outs.get(x.block)[item] = need[item] * x.rate / total; }
      }
      for (const [block, out] of outs) {
        const run = runBlock(block, out);
        next.power += run.kw;
        for (const [i, n] of Object.entries(run.takes)) next[i] = (next[i] || 0) + n;
      }
      next.coal = (next.coal || 0) + (need.power || 0) * 1000 / COAL_J;
      return next;
    };
    const holders = b.standing.filter(a => a.labs), byBelt = holders.filter(a => Object.keys(packs).every(k => a.asks.some(x => x.item === k && x.by === 'belt')));
    return { milestone: b.milestone, pace, minutes, packs, research, labs, need: settle(base), science: settle(packs), makers, made,
      labBlocks: byBelt.length ? byBelt : holders, byBelt: byBelt.length > 0, standing: b.standing, power: b.rows['power (kW)'] || { made: 0, asked: 0 } };
  });
  // the phase that first needs a block: where what stands before it does not do; null: none does; undefined: not to be
  // told (it fills a chest for the bot, it is of burner drills, which do for the bot too, or a well, which gives what the map has)
  const first = (block, from) => {
    let asked = false;
    if (block.runs.some(c => c.coal && !Object.keys(c.takes).length) || block.gives.some(g => g.rate === Infinity)) return undefined;
    for (let q = from; q < legs.length; q++) {
      const leg = legs[q];
      if (!leg.standing.includes(block)) break;
      const items = block.power ? ['power'] : block.gives.map(g => g.item);
      if (block.labs && !block.power) {
        const k = leg.labBlocks.indexOf(block);
        asked = asked || k >= 0;
        if (k >= 0 && leg.labBlocks.slice(0, k).reduce((n, a) => n + a.labs, 0) + EPS < leg.labs) return q;
      }
      for (const item of items) {
        const all = leg.makers(item), k = all.findIndex(x => x.block === block);
        if (k < 0 || !(leg.need[item] > EPS)) continue;
        asked = true;
        if (all.slice(0, k).reduce((n, x) => n + x.rate, 0) + EPS < leg.need[item]) return q;
      }
    }
    return asked ? null : undefined;
  };
  legs.forEach((leg, i) => {
    leg.built = leg.standing.filter(a => a.stage.phase === i).map(a => ({ block: a, first: first(a, i) }));
    // (drills and the furnaces fed by them alone are one: needed as soon as either is)
    const soon = x => x == null ? legs.length : x;
    for (const x of leg.built) {
      const feeder = x.block.fed_by && leg.built.find(y => y.block.stage === x.block.stage && y.block.name === x.block.fed_by);
      if (feeder) x.first = feeder.first = soon(x.first) < soon(feeder.first) ? x.first : feeder.first;
    }
  });
  return legs;
}

// ------------------------------------------------------------ the stages, worked back from the goals
const isRate = p => p.rate > 0;
// {phases: as makeOrder takes them, notes} from {start, goals, kit} of base.lua
function design({ start, goals, kit, lines }) {
  kit = Object.values(kit).map(u => ({ ...u }));
  const phases = Object.values(start).map(p => ({ ...p, stages: Object.values(p.stages).map(s => ({ ...s })) })), first = phases.length;
  for (const g of Object.values(goals)) {
    const stages = g.research ? [{ key: 'research-' + g.milestone, research: true, ...(g.after ? { after: g.after } : {}) }] : [];
    for (const s of Object.values(g.stages || {})) stages.push({ ...s });
    phases.push({ milestone: g.milestone, rate: g.rate, stages, units: [] });
  }
  const pace = i => phases[i].rate || 0, count = {}, notes = [], entry = key => {
    const u = kit.find(x => x.key === key);
    if (!u) throw new Error('no unit ' + key + ' in the kit');
    return u;
  };
  const names = u => [...list(u.build), ...list(u.fill)];
  // what is researched by the time the phase's own milestone is the only thing left to research in it
  const known = phases.map(() => new Set());
  phases.forEach((p, i) => {
    if (i) known[i - 1].forEach(t => known[i].add(t));
    if (i) known[i].add(phases[i - 1].milestone);
    ancestors(p.milestone).forEach(t => { if (t !== p.milestone) known[i].add(t); });
    for (const s of p.stages) for (const n of [...list(s.build), ...list(s.fill)]) for (const t of blockOf(n).techs) ancestors(t).forEach(a => known[i].add(a));
  });
  const ready = (u, i) => [...names(u).flatMap(n => [...blockOf(n).techs]), ...Object.keys(u.tech || {})].every(t => byCrafting(t) || known[i].has(t));
  const fixed = phases.slice(first).map(p => p.stages);
  function add(u, goal, why) {
    const at = !u.late && goal > first && ready(u, goal - 1) ? goal - 1 : goal;
    count[u.key] = (count[u.key] || 0) + 1;
    phases[at].units.push({ u, n: count[u.key], why, goal });
    for (const key of Object.keys(u.with || {})) add(entry(key), goal, 'comes with ' + u.key);
  }
  // the stages of the units chosen so far: those of the phase's own goal, then those there early for a later one (a copy
  // of a block after the block, rule 3 of CLAUDE.md, and nothing the phase does not ask for in front of what it does), each in
  // the order of the kit
  function lay() {
    phases.slice(first).forEach((p, i) => {
      p.stages = [...fixed[i]];
      const goals = [...new Set(p.units.map(x => x.goal))].sort((a, b) => a - b);
      for (const [goal, u] of goals.flatMap(g => kit.map(u => [g, u]))) {
        const mine = p.units.filter(x => x.u === u && x.goal === goal);
        if (!mine.length) continue;
        const stage = key => {
          const s = { key };
          for (const f of ['build', 'fill', 'fill_max', 'optional', 'replaces', 'expedition', 'after', 'tech', 'by_hand']) if (u[f] !== undefined) s[f] = u[f];
          // (what an update takes down is there once)
          if (s.replaces && mine[0].n > 1) delete s.replaces;
          return s;
        };
        if (u.together || u.item === 'wells') {
          const again = mine[0].n > 1 ? u.key + '-' + mine[0].n : u.key;
          // (a copy waits for the product of one before it: of an earlier stage, or of the first of its own)
          const product = { [list(u.item)[0]]: 1 };
          p.stages.push({ ...stage(again), ...(u.together ? { build: mine.flatMap(() => list(u.build)) } : {}),
            ...(u.proven && mine[0].n > 1 ? { made: product } : u.proven && mine.length > 1 ? { proof: product } : {}) });
        } else for (const x of mine) p.stages.push(stage(u.key + '-' + x.n));
      }
    });
    for (const l of list(lines)) {
      let last = null;
      for (const s of phases.slice(first).flatMap(p => p.stages)) if (l.units.includes((s.key || '').replace(/-\d+$/, ''))) {
        if (last) s.after = { ...s.after, [last.key]: l.why };
        last = s;
      }
    }
    // the ground the start keeps for units: as many as are built, for the stages that build them
    for (const s of phases.slice(0, first).flatMap(p => p.stages)) if (s.reserve_for) {
      s.reserve = list(s.reserve_for).flatMap(key => {
        const serves = {}, [name] = list(entry(key).build);
        for (const o of phases.slice(first).flatMap(p => p.stages)) {
          const n = o.key === key || o.key.replace(/-\d+$/, '') === key ? list(o.build).length : 0;
          if (n) serves[o.key] = n;
        }
        return Object.keys(serves).length ? [{ name, serves }] : [];
      });
      if (!s.reserve.length) delete s.reserve;
    }
    // (a goal's own stage: its ground kept from the stage it names, so that what comes between does not close its belts' way)
    for (const s of phases.slice(first).flatMap(p => p.stages)) if (s.kept_from) {
      const host = phases.slice(first).flatMap(p => p.stages).find(o => o.key === s.kept_from);
      if (!host) continue;   // (the units are still being chosen)
      const n = {};
      for (const b of list(s.build)) n[b] = (n[b] || 0) + 1;
      // (two stages may keep ground from one host)
      host.reserve = [...list(host.reserve).filter(r => !(r.serves && r.serves[s.key])), ...Object.entries(n).map(([name, k]) => ({ name, serves: { [s.key]: k } }))];
    }
    return phases.map(p => ({ milestone: p.milestone, stages: p.stages }));
  }
  // (short: by more than OVER, as in the sort; of power: of POWER_OVER times what the rate draws, which the mod's stage check asks for too)
  // the first unit of the kit the goal `q` is short of, and why
  function lacking(q) {
    const r = makeOrder(lay(), { choosing: true }), leg = tempo(r, pace)[q], packs = Object.keys(leg.packs);
    const standing = leg.standing, built = {};
    for (const p of r.phases.slice(0, q + 1)) for (const s of p.stages) for (const e of s.nets) Object.assign(built, materials(e.cost));
    for (const u of kit) {
      for (const item of list(u.item)) {
        if (item === 'labs') {
          const takes = names(u).flatMap(n => blockOf(n).asks.map(a => a.item)), want = packs.filter(p => takes.includes(p));
          const labs = standing.filter(a => a.labs && want.every(k => a.asks.some(x => x.item === k && x.by === 'belt'))).reduce((n, a) => n + a.labs, 0);
          if (want.length > 1 && leg.labs > labs * OVER + EPS) return { u, why: `${leg.labs.toFixed(1)} labs, ${labs} on the belt` };
        } else if (item === 'power') {
          const made = leg.power.made;
          if (leg.need.power * POWER_OVER > made + EPS) return { u, why: `${(leg.need.power / 1000).toFixed(1)} MW drawn, ${(made / 1000).toFixed(1)} made` };
        } else if (item === 'wells') {
          if (leg.science['crude-oil'] > EPS && !count[u.key]) return { u, why: `${leg.science['crude-oil'].toFixed(1)} crude a second` };
        } else {
          const need = leg.science[item] || 0, made = leg.made(item);
          if (need > made * OVER + EPS) return { u, why: `${num(need * 60)} a minute, ${num(made * 60)} made` };
          if (!made && built[item]) return { u, why: 'the base is built of it' };
          if (!made && item === 'crude-oil' && r.phases[q].research.some(t => TECH[t].trigger === 'mine-entity')) return { u, why: 'its mining is a research' };
        }
      }
    }
    return null;
  }
  for (let q = first; q < phases.length; q++) {
    if (!isRate(phases[q])) continue;
    for (let i = 0; ; i++) {
      const next = lacking(q);
      if (!next) break;
      if (i > 60) throw new Error(`${phases[q].milestone}: ${next.u.key} is never enough (${next.why})`);
      add(next.u, q, `${phases[q].milestone}: ${next.why}`);
    }
  }
  const plan = lay();
  // (how much crude the wells are to give: what the goals take, not what the refineries could)
  const legs = tempo(makeOrder(plan), pace), crude = Math.max(0, ...legs.filter((l, i) => pace(i)).map(l => l.science['crude-oil'] || 0));
  for (const s of plan.flatMap(p => p.stages)) if (s.expedition && s.expedition.needed === 'crude-oil') s.expedition = { ...s.expedition, rate: Math.ceil(crude * 10) / 10 };
  legs.forEach((l, i) => { if (i >= first && pace(i)) plan[i].power = Math.ceil(l.need.power * POWER_OVER); });
  for (const p of phases.slice(first)) for (const x of p.units) notes.push({ milestone: p.milestone, unit: x.u.key, why: x.why });
  return { phases: plan, pace, notes };
}

module.exports = { design, makeOrder, blockOf, tempo, write, sequence, short, ancestors, TECH };
if (require.main !== module) return;

// The sort must put a base listed the wrong way round right, and refuse what can't be done; the stages worked back from
// the goals must be enough for them and no more.
function selftest(base) {
  const made = design(base), copy = () => JSON.parse(JSON.stringify(made.phases));
  const stage = (plan, key) => plan.flatMap(p => p.stages).find(s => (s.id || s.key) === key);
  // counted again from what the blueprints say, not from the edges: every belt or pipe a stage takes from has its maker before
  function unfed(r) {
    const given = new Set(), out = [], all = new Set(r.order.flatMap(s => s.nets.flatMap(e => e.gives.map(g => g.item))));
    for (const s of r.order) {
      const manual = new Set(r.notes.filter(n => n.stage === s.key).map(n => n.text.split(':')[0]));
      for (const e of s.nets) {
        for (const a of e.asks) if (a.by !== 'hand' && all.has(a.item) && !given.has(a.item) && !manual.has(a.item)) out.push(s.key + ' ' + a.item);
        for (const g of e.gives) given.add(g.item);
      }
    }
    return out;
  }
  const refused = (what, change, message) => {
    const plan = copy();
    change(plan);
    let said = 'nothing said';
    try { makeOrder(plan); } catch (e) { said = e.message; }
    return [what, message.test(said), said];
  };
  const before = (r, a, b) => sequence(r).indexOf(a) < sequence(r).indexOf(b);
  const reversed = copy();
  for (const p of reversed.slice(1)) p.stages.reverse();
  const r = makeOrder(reversed), as = makeOrder(copy());
  // --rate: what the blocks take for the packs, against the packs' recipes; and bases with a block too many or too few
  const leg = (r, rate, milestone) => tempo(r, rate).find(l => l.milestone === milestone);
  const near = (a, b) => Math.abs(a - b) <= 1e-6 * Math.max(1, Math.abs(b));
  const byRecipe = milestone => {
    const l = leg(as, 40, milestone), plates = materials(l.packs), engines = plates['engine-unit'] || 0;
    // (no hand crafts an engine, so materials() leaves it whole)
    materials(Object.fromEntries(Object.entries(N.recipes['engine-unit'].ingredients).map(([i, n]) => [i, n * engines])), plates);
    return ['iron-plate', 'copper-plate'].filter(i => !near(l.science[i], plates[i])).map(i => `${i} ${l.science[i]} for ${plates[i]}`).join(', ');
  };
  const wrong = byRecipe('oil-gathering') + byRecipe('processing-unit');
  const once = leg(as, 30, 'processing-unit').science, twice = leg(as, 60, 'processing-unit').science;
  const uneven = Object.keys(once).filter(i => !near(twice[i], 2 * once[i])).join(', ');
  const more = copy(), fewer = copy(), green = stage(fewer, 'green');
  more.find(p => p.milestone === 'oil-gathering').stages.push({ key: 'extra', build: ['CopperDrills', 'CopperColumnLine'] });
  green.build = green.build.filter((n, i, all) => n !== 'GreenScienceColumn' || all.indexOf(n) === i);
  const extra = tempo(makeOrder(more), i => made.pace(i) || 1).flatMap(l => l.built).filter(x => x.block.stage.key === 'extra').map(x => x.first);
  const few = leg(makeOrder(fewer), 40, 'oil-gathering');
  // the goals: enough of everything at their rate, no unit any of them would not miss, and twice the blue packs more of a base
  const goalAt = made.pace, legs = tempo(as, goalAt), lacks = [], idle = [];
  legs.forEach((l, i) => {
    if (!goalAt(i)) return;
    for (const item of Object.keys(l.science)) if (item !== 'water' && item !== 'power' && l.science[item] > l.made(item) * OVER + EPS) lacks.push(l.milestone + ' ' + item);
    if (l.need.power * POWER_OVER > l.power.made + EPS) lacks.push(l.milestone + ' power');
  });
  const units = Object.values(base.kit), withs = new Set(units.flatMap(u => Object.keys(u.with || {})));
  for (const u of units) {
    const key = made.phases.flatMap(p => p.stages).map(s => s.key).find(k => k === u.key || k === u.key + '-1');
    if (!key || withs.has(u.key) || u.optional) continue;
    const without = copy();
    for (const p of without) p.stages = p.stages.filter(s => s.key !== key).map(s => s.after ? { ...s, after: Object.fromEntries(Object.entries(s.after).filter(([k]) => k !== key)) } : s);
    const l = tempo(makeOrder(without), goalAt), w = l.some((x, i) => goalAt(i) && (Object.keys(x.packs).some(k => !x.made(k)) ||
      Object.keys(legs[i].science).some(k => k !== 'water' && legs[i].science[k] > EPS && !x.made(k)) || x.labBlocks.reduce((n, a) => n + a.labs, 0) < x.labs));
    if (!w && !as.order.some(s => s.nets.some(e => Object.keys(materials(e.cost)).some(m => list(u.item).includes(m))))) idle.push(u.key);
  }
  // (the goals up to the first blue one: those after it ask for more themselves)
  const upTo = Object.values(base.goals).slice(0, Object.values(base.goals).findIndex(g => g.milestone === 'processing-unit') + 1);
  const slow = design({ ...base, goals: upTo }), fast = design({ ...base, goals: upTo.map(g => g.milestone === 'processing-unit' ? { ...g, rate: 2 * g.rate } : g) });
  const keen = design({ ...base, goals: Object.values(base.goals).map(g => g.milestone === 'chemical-science-pack' ? { ...g, rate: 4 * g.rate } : g) });
  const rowsOf = d => d.phases.flatMap(p => p.stages).filter(s => /^power-/.test(s.key)).length;
  // (the start's rows are not chosen: one the goals add has to be missed without it)
  const spareRow = rowsOf(made) && !legs.some((l, i) => goalAt(i) && l.need.power * POWER_OVER > l.power.made - blockOf('SteamPowerRow8').power + EPS);
  const blueOf = d => d.phases.flatMap(p => p.stages).flatMap(s => list(s.build)).filter(n => n === 'BlueScienceLine2').length;
  const chained = list(base.lines).flatMap(l => { const on = as.order.map(s => s.key).filter(k => k && l.units.includes(k.replace(/-\d+$/, ''))); return on.slice(1).map((k, i) => [on[i], k]); });
  const waits = (k, all = new Set()) => { for (const j of (as.byKey.get(k).needs || {}).stages || []) if (!all.has(j)) { all.add(j); waits(j, all); } return all; };
  const keptStages = Object.values(base.goals).flatMap(g => Object.values(g.stages || {})).filter(s => s.kept_from);
  const keeps = s => { const host = stage(made.phases, s.kept_from); return host && list(host.reserve).reduce((n, r) => n + ((r.serves || {})[s.key] || 0), 0) === list(s.build).length && before(as, s.kept_from, s.key); };
  const ownStages = Object.values(base.goals).flatMap(g => Object.values(g.stages || {}).map(s => [g.milestone, s.key]));
  // (no stage of the base is written so now: production once more, after the second blue block)
  const later = makeOrder(design({ ...base, goals: Object.values(base.goals).map(g => ({ ...g, stages: g.stages && Object.values(g.stages).map(s => s.key === 'production' ? { ...s, after: { 'blue-2': 'x' } } : s) })) }).phases);
  const cases = [
    ['the goals: enough of everything for their packs', !lacks.length, lacks.join(', ')],
    ['the goals: no unit they would not miss', !idle.length, idle.join(', ')],
    ['the goals: twice the blue packs, twice the blue blocks', blueOf(fast) === 2 * blueOf(slow), blueOf(slow) + ' and ' + blueOf(fast)],
    ['the goals: no power row they would not miss, and more of them for more packs', !spareRow && rowsOf(keen) > rowsOf(made), rowsOf(made) + ' and ' + rowsOf(keen)],
    ['the goals: a copy for a later goal after the block it copies', ['circuits-3', 'engines-3', 'blue-2'].every(k => !stage(made.phases, k) || before(as, 'blue', k)), sequence(as).join(' ')],
    ['the lines: each block after the one before it on its belts, in `needs` too', chained.length > 0 && chained.every(([a, b]) => before(as, a, b) && waits(b).has(a)), chained.map(c => c.join(' > ')).join(', ')],
    ['the copies: one waits for the product of the one before', ['engines-3', 'circuits-2', 'blue-2'].every(k => !as.byKey.has(k) || as.byKey.get(k).needs.made) && !as.byKey.get('engines').needs.made && !!as.byKey.get('engines').proof, 'no `made` or `proof`'],
    ['a block: sticks beside rails need no technology but the railway', !blockOf('ProductionScienceLine').techs.has('circuit-network') && blockOf('ProductionScienceLine').techs.has('railway'), [...blockOf('ProductionScienceLine').techs].join(' ')],
    ['a block: furnaces on plates make steel', blockOf('SteelFurnaceLine').gives.some(g => g.item === 'steel-plate' && Math.abs(g.rate - 1.5) < EPS) && blockOf('SteelFurnaceLine').asks.some(a => a.item === 'iron-plate' && Math.abs(a.rate - 7.5) < EPS), JSON.stringify([blockOf('SteelFurnaceLine').gives, blockOf('SteelFurnaceLine').asks])],
    ['the goals: stages of a goal\'s own are built in its phase', ownStages.length > 0 && ownStages.every(([m, k]) => as.byKey.has(k) && stage(made.phases.filter(p => p.milestone === m), k)), ownStages.map(x => x.join(' ')).join(', ')],
    ['the goals: the ground of a goal\'s own stage is kept from the stage it names, a cell a blueprint', keptStages.every(keeps), keptStages.filter(s => !keeps(s)).map(s => s.key + ' from ' + s.kept_from).join(', ')],
    ['a block: two stones a brick', blockOf('BrickSmelter').gives[0].rate === 1.25 && blockOf('BrickSmelter').asks.some(a => a.item === 'stone' && a.rate === 2.5), JSON.stringify(blockOf('BrickSmelter').asks)],
    ['a rate: the plates the blocks take are those of the recipes', !wrong, wrong],
    ['a rate: twice the packs, twice of everything', !uneven, uneven],
    ['a rate: a copper line too many is needed by no phase', extra.length === 2 && extra.every(x => x === null), String(extra)],
    ['a rate: one green segment of six is short', few.need['logistic-science-pack'] > few.made('logistic-science-pack'), 'enough'],
    ['the base as it is: every maker first', !unfed(as).length, unfed(as).join(', ')],
    ['every phase listed backwards: every maker first', !unfed(r).length, unfed(r).join(', ')],
    ['listed backwards: science after its plates, blue after its parts', before(r, 'R27', 'steel-processing/5') && before(r, 'engines', 'blue') && before(r, 'circuits', 'blue') && before(r, 'gas-1', 'plastic-1'), sequence(r).join(' ')],
    refused('a loop of hand-written edges', p => { stage(p, 'R14').after = { R17: 'x' }; stage(p, 'R17').after = { R14: 'x' }; }, /a loop: R14 -> R17 -> R14/),
    ['a stage after a unit of the kit: waits for it, though the unit is chosen later', before(later, 'blue-2', 'production') && later.byKey.get('production').needs.stages.includes('blue-2'), sequence(later).join(' ')],
    ['two stages keep ground from one host: a cell for each blueprint of both', keptStages.length > 1 && new Set(keptStages.map(s => s.kept_from)).size < keptStages.length, 'no such stages'],
    refused('a stage placed last by the plan, with coal on a belt', p => { stage(p, 'steel-1').on_top = true; }, /steel-1 can't be on_top: \w+ has coal on a belt/),
    refused('a stage placed last by the plan, of power', p => { stage(p, 'power-silo').on_top = true; }, /power-silo can't be on_top/),
    refused('a stage placed last by the plan, of power that takes no coal by belt', p => { stage(p, 'processors').build = ['SteamPower']; }, /processors can't be on_top: SteamPower is no/),
    refused('a stage placed last by the plan, with its ground kept', p => { stage(p, 'production').kept_from = 'engines-3'; }, /production can't be on_top: it fills or keeps ground/),
    refused('a stage after one that is nowhere', p => { stage(p, 'R14').after = { nowhere: 'x' }; }, /no stage/),
    refused('a stage after one of a later phase', p => { stage(p, 'R14').after = { 'steel-1': 'x' }; }, /later phase/),
    refused('an update that takes away what nothing else gives', p => { stage(p, 'plastic-1').replaces = ['SteelSmelter']; }, /nothing gives its steel-plate/),
    refused('an update under a block that stands on it', p => { stage(p, 'R39').replaces = ['CoalRing4', 'IronColumn4']; }, /stands on it/),
    refused('a block fed by one nothing builds', p => { stage(p, 'R27').build = ['CopperColumnLine']; }, /nothing builds before it/),
  ];
  for (const [what, ok, said] of cases) console.log(`${ok ? 'ok    ' : 'FAILED'} ${what}${ok ? '' : ': ' + said}`);
  return cases.every(c => c[1]) ? 0 : 1;
}

const args = process.argv.slice(2), BASE = parseLua(read('blueprints', 'base.lua'));
const designs = Object.fromEntries(Object.entries(BASE).map(([name, plan]) => [name, design(plan)]));
const plans = Object.fromEntries(Object.entries(designs).map(([name, d]) => [name, makeOrder(d.phases)]));
const at = f => { const i = args.indexOf(f); return i < 0 ? undefined : args[i + 1] || ''; };
const file = path.join(ROOT, 'blueprints', 'orders.lua');
if (args.includes('--selftest')) process.exitCode = Object.values(BASE).reduce((n, plan) => n + selftest(plan), 0);
else if (at('--swap') !== undefined || at('--upgrade') !== undefined) {
  const change = {};
  if (at('--swap')) {
    const [from, to] = at('--swap').split('=');
    if (!LIBRARY[from] || !LIBRARY[to]) throw new Error('--swap Old=New, both of blueprints/library.lua');
    change.swap = { [from]: to };
  }
  if (at('--upgrade')) {
    const m = /^(\w+):([\w-]+)=([\w-]+)@([\w-]+)$/.exec(at('--upgrade'));
    if (!m) throw new Error('--upgrade Block:from=to@phase');
    change.upgrade = { block: m[1], from: m[2], to: m[3], phase: m[4] };
  }
  for (const [name, { phases }] of Object.entries(designs)) {
    const r = makeOrder(phases, change);
    console.log(`plan ${name}`);
    const up = r.order.find(s => s.upgrade);
    if (up) {
      console.log(`${up.key}: ${lua(up.needs)}`);
      const total = {};
      for (const e of up.nets) for (const [i, n] of Object.entries(materials(e.cost))) total[i] = (total[i] || 0) + n;
      console.log(`  made of ${Object.entries(total).map(([i, n]) => Math.ceil(n) + ' ' + i).join(', ')}`);
      for (const [k, why] of up.deps) console.log(`  after ${k}: ${[...why].join('; ')}`);
      for (const n of new Set(r.notes.filter(x => x.stage === up.key).map(x => x.text))) console.log(`  ! ${n}`);
    }
    differences(plans[name], r);
  }
} else if (at('--explain') !== undefined) for (const r of Object.values(plans)) explain(r, at('--explain'));
else if (at('--rate') !== undefined) {
  const n = at('--rate') === '' ? 0 : Number(at('--rate'));
  if (!(n >= 0)) throw new Error('--rate [packs a minute]');
  for (const [name, r] of Object.entries(plans)) rates(r, n, designs[name].pace);
} else if (args.includes('--blocks')) for (const r of Object.values(plans)) blocks(r);
else if (args.includes('--check')) {
  const same = fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n') === write(plans);
  console.log(same ? 'orders.lua is up to date' : 'orders.lua is not what blueprints/base.lua and the library give: run node tools/make-order.js');
  process.exitCode = same ? 0 : 1;
} else {
  fs.writeFileSync(file, write(plans));
  for (const [name, r] of Object.entries(plans)) {
    console.log(`${name}: ${sequence(r).join(' ')}`);
    for (const x of designs[name].notes) console.log(`  ${x.milestone.padEnd(22)} ${x.unit.padEnd(10)} for ${x.why}`);
    const told = {};
    for (const [k, [made, asked]] of Object.entries(short(r))) {
      const [phase, item] = k.split('|'), text = `${num(made)} made, ${num(asked)} asked`;
      if (told[item] !== text) console.log(`  short from ${phase}: ${item}, ${text} at full work`);
      told[item] = text;
    }
  }
}
