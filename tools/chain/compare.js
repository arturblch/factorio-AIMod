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
