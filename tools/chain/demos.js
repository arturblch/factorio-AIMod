'use strict';
/*
  A speedrun's replay log (speedruns/<run>-actions.jsonl, tools/replay-log.ps1)
  as the actions of the chain model (plan 2.16, stage b): what the player did,
  in the words strategy.js decides in, so that a decision rule can be learnt
  from it.

   - place: a series of buildings put down together - one after another, at
     most GAP seconds apart, each within RADIUS tiles of the one before -,
     as units [method, item, count] (the methods of data.js: burner-drill and
     electric-drill on an ore, stone-furnace next to its drill, furnace-line,
     lane - a half-lane: electric drills and a furnace line together -,
     assembler on its recipe, lab, steam - a boiler -, pumpjack, chem-plant,
     refinery, silo) and the hook-ups that came with them (belts, inserters,
     poles, pipes, chests). `by`: 'player', or 'robot' for what robots built
     (not a decision of the player, but the world changes with it);
   - ghosts: a blueprint put down (entity-ghost), for the robots;
   - craft: hand-crafts queued, the same recipe within GAP merged;
   - mine: mining by hand (rocks, trees, ore) and what it gave;
   - remove: the player's buildings picked up;
   - service: ctrl-clicks into (fuel) and out of (plates) buildings;
   - research: a research started.

  The resource under a drill and an assembler's recipe come from the log
  (`o`, `r`, recipe lines: the logger since 2026-11-28). Older logs don't
  have them; then the drill's ore is the target of the nearest drill in the
  save's dump within NEAR tiles, else the resource with the most tiles in its
  chunk, and an assembler's recipe is taken from the minute counts
  (`assemblers`): the recipes that gained machines go to the assemblers built
  since, in build order. Both are counted as guesses.

  node tools/chain/demos.js <run> [--print MINUTES] [--until MINUTES]
    <run>: zaspar-1-59 | derek-3-28 (speedruns/<run>-actions.jsonl and .json)
    writes speedruns/<run>-demos.json; --print: the actions up to that minute;
    --until: only the actions before that minute (default: all).
*/
const fs = require('fs');
const path = require('path');

const GAP = 10;        // seconds between two buildings of one series
const RADIUS = 30;     // tiles between two buildings of one series
const NEAR = 8;        // tiles to the nearest drill of the dump for a drill's ore
const PAIR = 4;        // tiles from a furnace to the drill that feeds it
const PAIR_TIME = 5;   // minutes between a furnace and its drill (either first)
const LINE_TIME = 3;   // minutes between a furnace line and the drills of its ore
const LINE_RADIUS = 100;  // tiles between them
const LANE = {drills: 8, furnaces: 8};  // a series with this many of each is a half-lane
const TICKS = 60;

const PLATE = {'iron-ore': 'iron-plate', 'copper-ore': 'copper-plate', stone: 'stone-brick'};
const HOOKUPS = new Set(['transport-belt', 'fast-transport-belt', 'underground-belt', 'splitter', 'burner-inserter',
  'inserter', 'long-handed-inserter', 'fast-inserter', 'small-electric-pole', 'medium-electric-pole', 'big-electric-pole',
  'pipe', 'pipe-to-ground', 'pump', 'wooden-chest', 'iron-chest', 'steel-chest', 'storage-tank']);
// player buildings that `pick` takes as a removal (the rest of `pick` is mining)
const MINED_TYPES = new Set(['tree', 'simple-entity', 'resource', 'fish', 'item-entity', 'container']);

const dist = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1]);

function readLog(file) {
  return fs.readFileSync(file, 'utf8').trim().split('\n').map(l => JSON.parse(l));
}

// the resource under a drill from the save's dump (older logs)
function oreGuesser(dump) {
  const drills = (dump && dump.map && dump.map.drills || []).filter(d => d.target);
  const chunks = new Map();
  for (const c of (dump && dump.map && dump.map.chunks || [])) chunks.set(c.x + ',' + c.y, c.res);
  return p => {
    let best = null, d = NEAR;
    for (const x of drills) { const e = dist(p, [x.x, x.y]); if (e < d) { d = e; best = x.target; } }
    if (best) return best;
    const res = chunks.get(Math.floor(p[0] / 32) + ',' + Math.floor(p[1] / 32)) || {};
    let most = 0;
    for (const n in res) if (res[n].tiles > most) { most = res[n].tiles; best = n; }
    return best;
  };
}

// an assembler's recipe from the minute counts, for logs without `r`
function assignRecipes(lines, guesses) {
  const pending = [];
  let prev = {};
  for (const e of lines) {
    if ((e.k === 'build' || e.k === 'robot') && /^assembling-machine/.test(e.n) && !e.r) pending.push(e);
    if (e.k !== 'assemblers') continue;
    const gained = [];
    for (const key in e.by) {
      const [, recipe] = key.split(':');
      if (recipe === '-') continue;
      for (let i = (prev[key] || 0); i < e.by[key]; i++) gained.push(recipe);
    }
    gained.sort();
    for (const r of gained) { const b = pending.shift(); if (!b) break; b.r = r; guesses.recipe++; }
    prev = e.by;
  }
}

// the unit a building is, [method, item], or null for a hook-up and the rest
const isDrill = n => n === 'burner-mining-drill' || n === 'electric-mining-drill';
function unitOf(e, drills) {
  const n = e.n;
  if (isDrill(n)) return [n === 'burner-mining-drill' ? 'burner-drill' : 'electric-drill', e.o || '?'];
  if (n === 'stone-furnace' || n === 'steel-furnace' || n === 'electric-furnace') {
    // next to a drill: its plate (the burner pairs); else a furnace line
    let near = null, d = PAIR;
    for (const x of drills) {
      if (Math.abs(x.t - e.t) > PAIR_TIME * 60 * TICKS) continue;
      const e2 = dist(e.p, x.p);
      if (e2 <= d) { d = e2; near = x; }
    }
    const plate = e.r || (near && PLATE[near.o]) || '?';
    if (n === 'stone-furnace' && near) return ['stone-furnace', plate];
    return [n === 'stone-furnace' ? 'furnace-line' : n + '-line', plate];
  }
  if (/^assembling-machine/.test(n)) return ['assembler', e.r || '?'];
  if (n === 'lab') return ['lab', 'research'];
  if (n === 'boiler') return ['steam', 'power'];
  if (n === 'pumpjack') return ['pumpjack', 'crude-oil'];
  if (n === 'offshore-pump') return ['water-pump', 'water'];
  if (n === 'chemical-plant') return ['chem-plant', e.r || '?'];
  if (n === 'oil-refinery') return ['refinery', e.r || '?'];
  if (n === 'rocket-silo') return ['silo', 'rocket-part'];
  return null;
}

// a series' units; electric drills on an ore with a furnace line of its plate are marked a half-lane
function classify(builds, drills) {
  const units = new Map(), with_ = {};
  const add = (m, i, c = 1) => { const k = m + '|' + i; units.set(k, (units.get(k) || 0) + c); };
  for (const e of builds) {
    const u = unitOf(e, drills);
    if (u) add(u[0], u[1]);
    else with_[e.n] = (with_[e.n] || 0) + 1;
  }
  let lane = null;
  for (const [k, c] of units) {
    const [m, item] = k.split('|');
    if (m !== 'electric-drill' || !PLATE[item] || c < LANE.drills) continue;
    const furnaces = (units.get('furnace-line|' + PLATE[item]) || 0) + (units.get('furnace-line|?') || 0);
    if (furnaces >= LANE.furnaces) {
      lane = PLATE[item];
      if (units.has('furnace-line|?')) { add('furnace-line', lane, units.get('furnace-line|?')); units.delete('furnace-line|?'); }
    }
  }
  return {units: [...units].map(([k, c]) => [...k.split('|'), c]), with: with_, lane};
}

function demos(lines, dump, o = {}) {
  const until = o.until ? o.until * 60 * TICKS : Infinity;
  const guesses = {ore: 0, recipe: 0, plate: 0};
  assignRecipes(lines, guesses);
  const guessOre = oreGuesser(dump);
  // every drill first, with its ore: a furnace pairs with a drill put down before or after it
  const drills = [];
  for (const e of lines) {
    if ((e.k === 'build' || e.k === 'robot') && isDrill(e.n)) {
      if (!e.o) { e.o = guessOre(e.p); guesses.ore++; }
      drills.push(e);
    }
  }
  const actions = [];
  const open = {player: null, robot: null};  // the series under way
  let craft = null, mine = null, service = null, picked = null;
  const close = by => {
    const s = open[by];
    if (!s) return;
    open[by] = null;
    const c = classify(s.builds, drills);
    if (c.units.length === 0 && Object.keys(c.with).length === 0) return;
    const at = [0, 0];
    for (const b of s.builds) { at[0] += b.p[0] / s.builds.length; at[1] += b.p[1] / s.builds.length; }
    const a = {t: s.t, end: s.end, type: c.units.length ? 'place' : 'hookup', by, units: c.units, with: c.with,
      at: at.map(x => Math.round(x)), n: s.builds.length};
    if (c.lane) a.lane = c.lane;
    actions.push(a);
  };
  const flush = () => {
    for (const a of [craft, mine, service]) if (a) actions.push(a);
    craft = mine = service = null;
  };
  for (const e of lines) {
    if (e.t >= until) break;
    if (e.k === 'build' || e.k === 'robot') {
      const by = e.k === 'build' ? 'player' : 'robot';
      if (e.n === 'entity-ghost') {
        const last = actions[actions.length - 1];
        if (last && last.type === 'ghosts' && e.t - last.end <= GAP * TICKS) {
          last.end = e.t; last.n++; if (e.g) last.of[e.g] = (last.of[e.g] || 0) + 1;
        } else actions.push({t: e.t, end: e.t, type: 'ghosts', by, n: 1, of: e.g ? {[e.g]: 1} : {}});
        continue;
      }
      const s = open[by];
      if (s && (e.t - s.end > GAP * TICKS || dist(e.p, s.last) > RADIUS)) close(by);
      if (!open[by]) open[by] = {t: e.t, end: e.t, builds: [], last: e.p};
      open[by].builds.push(e); open[by].end = e.t; open[by].last = e.p;
    } else if (e.k === 'recipe') {
      // a recipe set after the build: the assembler's unit in its series
      for (const a of actions) {
        if (a.type !== 'place') continue;
        for (const u of a.units) {
          if (u[0] === 'assembler' && u[1] === '?' && dist(a.at, e.p) < RADIUS) { u[1] = e.r; break; }
        }
      }
    } else if (e.k === 'craft') {
      if (craft && craft.recipe === e.n && e.t - craft.end <= GAP * TICKS) { craft.count += e.c; craft.end = e.t; }
      else { if (craft) actions.push(craft); craft = {t: e.t, end: e.t, type: 'craft', recipe: e.n, count: e.c}; }
    } else if (e.k === 'uncraft') {
      actions.push({t: e.t, end: e.t, type: 'uncraft', recipe: e.n, count: e.c});
    } else if (e.k === 'pick' && e.n === 'entity-ghost') {
      continue;  // a ghost cancelled
    } else if (e.k === 'pick' && !MINED_TYPES.has(e.ty)) {
      picked = e;
      const last = actions[actions.length - 1];
      if (last && last.type === 'remove' && e.t - last.end <= GAP * TICKS) {
        last.end = e.t; last.of[e.n] = (last.of[e.n] || 0) + 1;
      } else actions.push({t: e.t, end: e.t, type: 'remove', of: {[e.n]: 1}, at: e.p.map(Math.round)});
    } else if (e.k === 'got' && picked && picked.t === e.t) {
      continue;  // the item of a building picked up
    } else if (e.k === 'pick' || e.k === 'got') {
      if (mine && e.t - mine.end > GAP * TICKS) { actions.push(mine); mine = null; }
      if (!mine) mine = {t: e.t, end: e.t, type: 'mine', from: {}, got: {}};
      mine.end = e.t;
      if (e.k === 'pick') mine.from[e.n] = (mine.from[e.n] || 0) + 1;
      else mine.got[e.n] = (mine.got[e.n] || 0) + e.c;
    } else if (e.k === 'put' || e.k === 'take') {
      if (service && e.t - service.end > GAP * TICKS) { actions.push(service); service = null; }
      if (!service) service = {t: e.t, end: e.t, type: 'service', put: {}, take: {}};
      service.end = e.t;
      service[e.k][e.n] = (service[e.k][e.n] || 0) + 1;
    } else if (e.k === 'research') {
      actions.push({t: e.t, end: e.t, type: 'research', tech: e.n});
    } else if (e.k === 'launch') {
      actions.push({t: e.t, end: e.t, type: 'launch'});
    }
  }
  close('player'); close('robot'); flush();
  actions.sort((a, b) => a.t - b.t);
  linePlates(actions, guesses);
  return {actions, guesses};
}

// a furnace line of unknown plate (older logs): the plate of the ore with the
// most drills put down within LINE_TIME minutes and LINE_RADIUS tiles of it
function linePlates(actions, guesses) {
  const placed = actions.filter(a => a.type === 'place');
  for (const a of placed) {
    for (const u of a.units) {
      if (!/-line$/.test(u[0]) || u[1] !== '?') continue;
      const ores = {}, electric = {};
      for (const b of placed) {
        if (Math.abs(b.t - a.t) > LINE_TIME * 60 * TICKS || dist(a.at, b.at) > LINE_RADIUS) continue;
        for (const [m, i, c] of b.units) {
          if (!/drill$/.test(m) || !PLATE[i]) continue;
          ores[i] = (ores[i] || 0) + c;
          if (m === 'electric-drill') electric[i] = (electric[i] || 0) + c;
        }
      }
      let best = null, most = 0;
      for (const i in ores) if (ores[i] > most) { most = ores[i]; best = i; }
      if (best) {
        u[1] = PLATE[best]; guesses.plate++;
        if (u[2] >= LANE.furnaces && electric[best] >= LANE.drills) a.lane = PLATE[best];
      }
    }
  }
}

const mmss = t => { const s = Math.floor(t / TICKS); return Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0'); };
function describe(a) {
  const kv = o => Object.entries(o).map(([k, v]) => k + ' ' + v).join(', ');
  switch (a.type) {
    case 'place': return (a.by === 'robot' ? 'роботы: ' : '') + (a.lane ? 'полуполоса: ' : '') + a.units.map(([m, i, c]) => `${m} ${i} ×${c}`).join(', ') +
      (Object.keys(a.with).length ? ` (+ ${kv(a.with)})` : '') + ` @${a.at}`;
    case 'hookup': return (a.by === 'robot' ? 'роботы: ' : '') + 'подводка: ' + kv(a.with);
    case 'ghosts': return `чертёж: ${a.n} призраков` + (Object.keys(a.of).length ? ` (${kv(a.of)})` : '');
    case 'craft': return `крафт ${a.recipe} ×${a.count}`;
    case 'uncraft': return `отмена крафта ${a.recipe} ×${a.count}`;
    case 'mine': return 'добыча: ' + (Object.keys(a.from).length ? kv(a.from) + ' → ' : '') + kv(a.got);
    case 'remove': return 'снято: ' + kv(a.of);
    case 'service': return 'обслуживание: ' + [Object.keys(a.put).length && 'в ' + kv(a.put),
      Object.keys(a.take).length && 'из ' + kv(a.take)].filter(Boolean).join('; ');
    case 'research': return 'исследование ' + a.tech;
    default: return a.type;
  }
}

// the units placed by a minute, by [method, item], the player's and the robots' together
function standing(actions, minute) {
  const by = {};
  for (const a of actions) {
    if (a.t >= minute * 60 * TICKS) break;
    if (a.type !== 'place') continue;
    for (const [m, i, c] of a.units) by[m + ' ' + i] = (by[m + ' ' + i] || 0) + c;
  }
  return by;
}

/*
  The build order of data.js (D.RECIPE_SETS[set].phases, written by hand from
  the saves and these logs) against the actions: what the phases put down by
  the minute in each phase's name, the later of two, next to what stood by
  then. A half-lane counts as its 15 electric drills and 24 furnaces, a
  stone-furnace (a burner pair) and a furnace line as furnaces of the plate,
  steam as boilers.
*/
function checkPhases(actions, phases) {
  const raw = (m, i, c, into) => {
    const add = (k, n) => { into[k] = (into[k] || 0) + n; };
    if (m === 'lane') { add('electric-drill ' + ({'iron-plate': 'iron-ore', 'copper-plate': 'copper-ore'})[i], 15 * c); add('furnace ' + i, 24 * c); }
    else if (m === 'stone-furnace' || /-line$/.test(m)) add('furnace ' + i, c);
    else add(m + ' ' + i, c);
  };
  const want = {}, rows = [];
  for (const ph of phases) {
    for (const u of ph.units) raw(u.method, u.item, u.count, want);
    const mins = (ph.name.match(/\((\d+)(?:[–-](\d+))?\)/) || []);
    const minute = Number(mins[2] || mins[1]);
    if (!minute) continue;
    const have = {};
    for (const [k, c] of Object.entries(standing(actions, minute))) { const [m, i] = k.split(' '); raw(m, i, c, have); }
    const keys = new Set(ph.units.map(u => { const t = {}; raw(u.method, u.item, 1, t); return Object.keys(t); }).flat());
    rows.push({phase: ph.name, minute, units: [...keys].map(k => `${k}: ${want[k]} / ${have[k] || 0}`)});
  }
  return rows;
}

if (require.main === module) {
  const args = process.argv.slice(2);
  const run = args.find(a => !a.startsWith('--') && !/^\d/.test(a));
  const opt = n => { const i = args.indexOf('--' + n); return i >= 0 ? Number(args[i + 1]) : undefined; };
  if (!run) { console.error('usage: node demos.js <run> [--print MINUTES] [--until MINUTES]'); process.exit(1); }
  const dir = path.join(__dirname, 'speedruns');
  const lines = readLog(path.join(dir, run + '-actions.jsonl'));
  const dumpFile = path.join(dir, run + '.json');
  const dump = fs.existsSync(dumpFile) ? JSON.parse(fs.readFileSync(dumpFile, 'utf8')) : null;
  const {actions, guesses} = demos(lines, dump, {until: opt('until')});
  fs.writeFileSync(path.join(dir, run + '-demos.json'), JSON.stringify({run, guesses, actions}));
  const kinds = {};
  for (const a of actions) { const k = a.type + (a.by === 'robot' ? ' (роботы)' : ''); kinds[k] = (kinds[k] || 0) + 1; }
  console.log(`${run}: ${actions.length} действий`, kinds, 'угадано: руда', guesses.ore, 'рецепт', guesses.recipe, 'плавка', guesses.plate);
  const print = opt('print');
  if (print) for (const a of actions) { if (a.t >= print * 60 * TICKS) break; console.log(mmss(a.t), describe(a)); }
  const set = run.split('-')[0];
  const D = require('./data');
  if (D.RECIPE_SETS[set]) {
    console.log(`фазы data.js (${set}) против журнала, нарастающим итогом: в фазах / стоит к минуте фазы`);
    for (const r of checkPhases(actions, D.RECIPE_SETS[set].phases)) console.log(`  ${r.phase}: ${r.units.join(', ')}`);
  }
}

module.exports = {demos, standing, describe, readLog, checkPhases};
