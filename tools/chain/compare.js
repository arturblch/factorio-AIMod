'use strict';
/*
  The chain model against the speedruns' saves (D.SPEEDRUN_REFERENCE): the
  model's value of each checkpoint and how far a run is from them, as one
  number (chain-model --compare, tools/chain/fit.js).
*/
const D = require('./data');

// The model's value of a speedrun checkpoint (D.SPEEDRUN_REFERENCE), or null.
function modelValue(world, ref) {
  const history = world.history || [];
  const at = (minute) => history.find(h => h.t >= minute * 60 - 1e-9);
  if (ref.count) {
    const h = at(ref.minute);
    return h ? h.units[ref.count] || 0 : null;
  }
  if (ref.rate) {
    const a = at(ref.from), b = at(ref.to);
    return a && b ? ((b.made[ref.rate] || 0) - (a.made[ref.rate] || 0)) / (ref.to - ref.from) : null;
  }
  if (ref.at === 'launch') return world.launchedAt ? world.launchedAt / 60 : null;
  const [kind, what] = ref.at.split(':');
  if (kind === 'build') {
    const methods = what.split('|');
    const b = (world.builds || []).find(x => methods.includes(x.method));
    return b ? b.t / 60 : null;
  }
  const field = kind === 'research' ? 'packsUsed' : 'made';
  const h = history.find(x => (x[field][what] || 0) > 0);
  return h ? h.t / 60 : null;
}

/*
  How far a run is from the speedruns, as one number: for each checkpoint
  (D.SPEEDRUN_REFERENCE) whose speedrun minute is at most `upTo`, the
  log-ratio of the model's value to the nearer of the two saves (0 between
  them; a minute is a time - later is worse -, a count or a rate is an
  amount), PENALTY when the model never gets there; their mean. 0.69 is
  "twice as slow or half as much" on average. {score, n, rows: [error]}.
*/
const PENALTY = 2;
function refMinute(ref) {
  if (ref.minute) return ref.minute;
  if (ref.to) return ref.to;
  return Math.min(...ref.values.filter(v => v !== null));
}
function compareScore(world, upTo = Infinity) {
  let sum = 0, n = 0;
  const rows = [];
  for (const ref of D.SPEEDRUN_REFERENCE) {
    const known = ref.values.filter(v => v !== null);
    const v = modelValue(world, ref);
    let error;
    if (v === null || v === undefined) error = PENALTY;
    else if (v <= 0) error = ref.at ? 0 : PENALTY;
    else {
      const lo = Math.min(...known), hi = Math.max(...known);
      error = v < lo ? Math.log(lo / v) : v > hi ? Math.log(v / hi) : 0;
      error = Math.min(error, PENALTY);
    }
    rows.push(error);
    if (refMinute(ref) <= upTo) { sum += error; n++; }
  }
  return {score: n > 0 ? sum / n : 0, n, rows};
}

module.exports = {modelValue, compareScore, refMinute, PENALTY};

/*
  A run against one speedrun of its own (chain-model --against, fit.js
  --run), from the statistics its save keeps (tools/dump-save.ps1,
  tools/chain/speedruns/*.json): how many buildings of each kind stood at
  each minute, plates a minute over stretches of the game, when each
  science pack was first made, the launch. A count's error is |ln((model +
  1) / (run + 1))| (none standing on both sides is no error, burners picked
  up count), a rate's or a time's |ln(model / run)|, PENALTY when the model
  never gets there.
*/
// launch: the tick of the launch in the replay (tools/replay-log.lua, speedruns/*-actions.jsonl); a
// save is made after it (Derek's 5 minutes later), so its tick isn't the launch
const RUNS = {
  zaspar: {file: './speedruns/zaspar-1-59.json', name: 'Zaspar 1:59', set: 'speedrun', player: 'speedrun', launch: 426719},
  derek: {file: './speedruns/derek-3-28.json', name: 'DerekMacIntyre 3:28', set: 'derek', player: 'derek', launch: 735664},
};

/*
  What a save's series (tools/dump-save.ps1) add up to by `minute`: series[0]
  is the empty sample before the game started, so series[k] is minutes 2k-2
  to 2k (checked against the replays' logs, tick by tick: read as 2k..2k+2,
  every speedrun was 2 minutes slower than it was).
*/
function upTo(series, minute) {
  return (series || []).slice(0, Math.floor(minute / 2) + 1).reduce((a, b) => a + b, 0);
}
// the middle of the sample something first shows in, in minutes, or null
function firstMinute(series) {
  const k = (series || []).findIndex(v => v > 0);
  return k < 0 ? null : 2 * k - 1;
}
// the game's buildings a unit of a model method holds
const ENTITIES = {
  'burner-drill': {'burner-mining-drill': 1}, 'stone-furnace': {'stone-furnace': 1}, 'furnace-line': {'stone-furnace': 1},
  'steel-furnace-line': {'steel-furnace': 1}, 'electric-furnace-line': {'electric-furnace': 1},
  'electric-drill': {'electric-mining-drill': 1}, lane: {'electric-mining-drill': 15, 'stone-furnace': 24},
  steam: {boiler: 1, 'steam-engine': 2}, lab: {lab: 1}, assembler: {'assembling-machine-1': 1},
  'assembler-2': {'assembling-machine-2': 1}, 'assembler-3': {'assembling-machine-3': 1}, pumpjack: {pumpjack: 1},
  refinery: {'oil-refinery': 1}, 'chem-plant': {'chemical-plant': 1}, silo: {'rocket-silo': 1}, roboport: {roboport: 1},
};
const GROUPS = {
  'горелки': ['burner-mining-drill'], 'каменные печи': ['stone-furnace'], 'электробуры': ['electric-mining-drill'],
  'бойлеры': ['boiler'], 'лаборатории': ['lab'],
  'автоматы': ['assembling-machine-1', 'assembling-machine-2', 'assembling-machine-3'], 'стальные печи': ['steel-furnace'],
  'манипуляторы': ['burner-inserter', 'inserter', 'fast-inserter', 'long-handed-inserter'],
  'ленты': ['transport-belt', 'fast-transport-belt'], 'столбы': ['small-electric-pole', 'medium-electric-pole'],
  'качалки': ['pumpjack'], 'НПЗ': ['oil-refinery'], 'химзаводы': ['chemical-plant'], 'робопорты': ['roboport'],
};
const MINUTES = [6, 8, 10, 12, 14, 16, 18, 20, 24, 30, 40, 50, 60, 80, 100, 120, 150, 180, 210];
const RATES = [['iron-plate', 10, 20], ['iron-plate', 20, 30], ['iron-plate', 30, 40], ['iron-plate', 40, 60],
  ['iron-plate', 60, 90], ['iron-plate', 90, 120], ['iron-plate', 120, 180], ['copper-plate', 20, 40],
  ['copper-plate', 40, 80], ['copper-plate', 80, 120], ['steel-plate', 40, 80], ['steel-plate', 80, 120]];
const PACKS = ['automation-science-pack', 'logistic-science-pack', 'military-science-pack', 'chemical-science-pack',
  'production-science-pack', 'utility-science-pack'];

const loaded = {};
function loadRun(name) {
  if (!RUNS[name]) throw new Error('unknown speedrun ' + name + ' (' + Object.keys(RUNS).join(', ') + ')');
  return loaded[name] = loaded[name] || require(RUNS[name].file);
}

// the points of a speedrun: [{name, minute, kind: count|rate|time, run, model(world)}]
function runPoints(name) {
  const d = loadRun(name);
  const end = d.tick / 3600;
  const standing = (entity, minute) => upTo(d.built[entity], minute) - upTo(d.mined[entity], minute);
  const history = (world, minute) => (world.history || []).find(h => h.t >= minute * 60 - 1e-9);
  const modelCount = (world, minute, entities) => {
    const h = history(world, minute);
    if (!h) return null;
    let n = 0;
    // a building of the game in a unit: its own, or what its cost puts down
    // (inserters, belts, poles); and the hook-ups of patches and the lake
    for (const method in h.units) {
      for (const e of entities) {
        const own = (ENTITIES[method] || {})[e];
        n += h.units[method] * (own !== undefined ? own : (D.METHODS[method].cost || {})[e] || 0);
      }
    }
    for (const e of entities) n += (h.connections || {})[e] || 0;
    return n;
  };
  const points = [];
  for (const g in GROUPS) {
    for (const minute of MINUTES) {
      if (minute > end) continue;
      const run = GROUPS[g].reduce((a, e) => a + standing(e, minute), 0);
      points.push({name: g + ' к ' + minute + '-й мин', minute, kind: 'count', run,
        model: (w) => modelCount(w, minute, GROUPS[g])});
    }
  }
  for (const [item, from, to] of RATES) {
    if (to > end) continue;
    const run = (upTo(d.made[item], to) - upTo(d.made[item], from)) / (to - from);
    if (run <= 0) continue;
    points.push({name: item + '/мин, ' + from + '–' + to + '-я мин', minute: to, from, kind: 'rate', run, model: (w) => {
      const a = history(w, from), b = history(w, to);
      return a && b ? ((b.made[item] || 0) - (a.made[item] || 0)) / (to - from) : null;
    }});
  }
  for (const pack of PACKS) {
    const run = firstMinute(d.made[pack]);
    if (run === null) continue;
    points.push({name: pack + ', мин', minute: run, kind: 'time', run, model: (w) => {
      const h = (w.history || []).find(x => (x.made[pack] || 0) > 0);
      return h ? h.t / 60 : null;
    }});
  }
  const launch = RUNS[name].launch ? RUNS[name].launch / 3600 : end;
  points.push({name: 'запуск ракеты, мин', minute: launch, kind: 'time', run: launch,
    model: (w) => w.launchedAt ? w.launchedAt / 60 : null});
  return points;
}

function pointError(p, v) {
  if (v === null || v === undefined) return PENALTY;
  if (p.kind === 'count') return Math.min(PENALTY, Math.abs(Math.log((v + 1) / (p.run + 1))));
  if (v <= 0) return PENALTY;
  return Math.min(PENALTY, Math.abs(Math.log(v / p.run)));
}

// {score, n, rows: [{point, value, error}]} over the points up to `upTo`;
// a world started from the run (fromrun.js) only after its start
function runScore(world, name, upTo = Infinity) {
  let sum = 0, n = 0;
  const rows = [];
  const after = world.startedAt || 0;
  for (const p of runPoints(name)) {
    if (p.minute > upTo || p.minute <= after || (p.from !== undefined && p.from < after)) continue;
    const value = p.model(world);
    const error = pointError(p, value);
    rows.push({point: p, value, error});
    sum += error;
    n++;
  }
  return {score: n > 0 ? sum / n : 0, n, rows};
}

module.exports.RUNS = RUNS;
module.exports.loadRun = loadRun;
module.exports.upTo = upTo;
module.exports.runPoints = runPoints;
module.exports.runScore = runScore;
