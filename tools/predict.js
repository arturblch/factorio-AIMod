/*
  What a change to the build order or the placement would do to the milestones, without a game run:
  seconds instead of tens of minutes.

    node tools/predict.js [records dir = .claude/runs]

  Three parts, each printed with what it rests on:
  1. theory against the recorded games (`-Record` files): a research takes units / (red machines x 0.1 a second)
     or units x time / labs, whichever is longer. How long the recorded one really took tells how busy the
     machines were (`busy`: 100 % is the theory; the bot feeds them between its other work);
  2. supply against demand: the plates the standing drills and furnaces could make against what the game
     spent. A resource far from spent out does not decide the milestones, however many drills are added;
  3. the change: what the planner would have standing with the change and without (here: the rule
     replace_burners), played on the recorded timeline of that map. Two ends: `least` - the bot brings the
     packs' ingredients no slower than it did, only the machines limit; `as measured` - the machines are as busy
     as they were in the recorded game. Only the difference to the recorded game is predicted.

  Not modelled: walking, hand-crafting and building time, fuel, power, belts without a way.
*/
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const ROOT = path.join(__dirname, '..');
const DIR = process.argv[2] || path.join(ROOT, '.claude', 'runs');
const numbers = require('./planner/speedrun/numbers.json');
const { load } = require('./planner/check-maps.js');

// the technologies of the replay order up to logistic-science-pack: [units, seconds a unit] (2.1)
const TECH = {
  'logistics': [20, 15], 'fast-inserter': [30, 15], 'gun-turret': [10, 10], 'military': [10, 15],
  'steel-processing': [50, 5], 'logistic-science-pack': [75, 5],
};
const CHAINS = [
  { name: 'steel-processing', techs: ['logistics', 'fast-inserter', 'gun-turret', 'military', 'steel-processing'] },
  { name: 'logistic-science-pack', techs: ['logistic-science-pack'] },
];
const RED = 0.1;                   // packs a second of a red science machine (assembling machine 1, 5 s a pack)
const FURNACE = 0.3125, DRILL = { 'burner-mining-drill': 0.25, 'electric-mining-drill': 0.5 };
const units = techs => techs.reduce((a, t) => a + TECH[t][0], 0);

function read(file) {
  const events = fs.readFileSync(file, 'utf8').trim().split('\n').map(JSON.parse);
  const snaps = events.filter(e => e.k === 'assemblers').map(e => ({
    t: e.t / 60, red: e.by['assembling-machine-1:automation-science-pack'] || 0, labs: e.labs,
    drills: e.drills, furnaces: e.furnaces,
  }));
  const first = (k, n) => { const e = events.find(e => e.k === k && e.n === n); return e ? e.t / 60 : null; };
  return {
    name: path.basename(file, '.jsonl'), events, snaps, end: events.reduce((a, e) => Math.max(a, e.t / 60), 0),
    at: s => snaps.reduce((a, x) => x.t <= s ? x : a, snaps[0]),
    stage: id => first('task', 'StageTask - ' + id),
    started: tech => first('research', tech), done: tech => first('researched', tech),
  };
}

// Seconds `chain` takes from `from` with `red(t)` machines at `busy` and `labs(t)` labs, the packs brought no
// faster than `cap` a second.
function duration(chain, from, red, labs, busy = 1, cap = Infinity) {
  let t = from;
  for (const tech of chain.techs) {
    let left = TECH[tech][0];
    while (left > 0 && t - from < 20000) {
      const n = red(t);
      const packs = n > 0 ? Math.min(n * RED * busy, cap) : 1 / 5.5;   // (no machine: the bot crafts them by hand)
      left -= Math.min(packs, labs(t) / TECH[tech][1]);
      t += 1;
    }
  }
  return t - from;
}

const measured = (r, chain) => {
  const a = r.started(chain.techs[0]), b = r.done(chain.techs[chain.techs.length - 1]);
  if (a == null || b == null) return null;
  const real = b - a, theory = duration(chain, a, t => r.at(t).red, t => r.at(t).labs);
  return { from: a, to: b, real, theory, busy: theory / real };
};

const median = list => { const s = [...list].sort((a, b) => a - b); return s.length ? (s[s.length >> 1] + s[(s.length - 1) >> 1]) / 2 : NaN; };
const min1 = s => (s / 60).toFixed(1);

const records = fs.readdirSync(DIR).filter(f => /record.*\.jsonl$/.test(f)).map(f => read(path.join(DIR, f)))
  .filter(r => r.done('electric-mining-drill'));
if (!records.length) { console.log('no records in ' + DIR); process.exit(1); }

// ---------------------------------------------------------------- 1. theory against the records
console.log('1. Research: theory / recorded, seconds (' + records.length + ' recorded games)');
for (const chain of CHAINS) {
  const all = records.map(r => measured(r, chain)).filter(Boolean);
  console.log(`   ${chain.name.padEnd(22)} ${units(chain.techs)} packs: theory ${median(all.map(m => m.theory)).toFixed(0)}, ` +
    `recorded ${Math.min(...all.map(m => m.real)).toFixed(0)}..${Math.max(...all.map(m => m.real)).toFixed(0)}, ` +
    `machines busy ${(100 * median(all.map(m => m.busy))).toFixed(0)} % (${(100 * Math.min(...all.map(m => m.busy))).toFixed(0)}..` +
    `${(100 * Math.max(...all.map(m => m.busy))).toFixed(0)})`);
  // each game predicted from the others: theory over their median `busy`
  const off = all.map((m, i) => Math.abs(m.theory / median(all.filter((_, j) => j !== i).map(o => o.busy)) / m.real - 1));
  console.log(`${"".padEnd(26)}a game predicted from the others is off by ${(100 * median(off)).toFixed(0)} % (worst ${(100 * Math.max(...off)).toFixed(0)} %)`);
}

// ---------------------------------------------------------------- 2. supply against demand
function plates(item, count, out) {
  const recipe = numbers.recipes[item];
  if (item === 'iron-plate' || item === 'copper-plate' || !recipe) { out[item] = (out[item] || 0) + count; return out; }
  for (const [name, n] of Object.entries(recipe.ingredients)) plates(name, n * count / (recipe.results[item] || 1), out);
  return out;
}
function balance(r, plate, ore, from, to) {
  let capacity = 0;
  for (let t = from; t < to; t += 10) {
    const s = r.at(t);
    const drills = Object.entries(DRILL).reduce((a, [name, rate]) => a + rate * (s.drills[name + ':' + ore] || 0), 0);
    capacity += 10 * Math.min(drills, FURNACE * (s.furnaces['stone-furnace:' + plate] || 0));
  }
  let spent = 0;
  for (const e of r.events) if (e.k === 'build' && e.t / 60 >= from && e.t / 60 < to) spent += plates(e.n, 1, {})[plate] || 0;
  for (const tech of Object.keys(TECH)) {
    const done = r.done(tech);
    if (done != null && done >= from && done < to) spent += TECH[tech][0] * (plates('automation-science-pack', 1, {})[plate] || 0);
  }
  return spent / capacity;
}
console.log('\n2. Plates spent (buildings and packs) of what the standing drills and furnaces could make, R23 to the end');
for (const [plate, ore] of [['iron-plate', 'iron-ore'], ['copper-plate', 'copper-ore']]) {
  const all = records.filter(r => r.stage('R23') != null && r.done('logistic-science-pack'))
    .map(r => balance(r, plate, ore, r.stage('R23'), r.done('logistic-science-pack')));
  console.log(`   ${plate.padEnd(13)} ${(100 * median(all)).toFixed(0)} % (${(100 * Math.min(...all)).toFixed(0)}..${(100 * Math.max(...all)).toFixed(0)})`);
}

// ---------------------------------------------------------------- 3. the change
// What the planner takes down with the rule: the stage and the red science machines of it, per map.
function taken(seed) {
  const ctx = load(seed);
  return vm.runInContext(`placeAllIn("S", false);
    Object.keys(plan.replaced || {}).map(id => ({ name: SLOT[id].name, stage: STAGES[plan.replaced[id]].id }))`, ctx);
}
console.log('\n3. Rule replace_burners, lines south: the milestone on the recorded timeline of each map, minutes');
console.log('   map        red machines gone        steel-processing              logistic-science-pack');
for (const seed of ['1', '4', '42', '950356627']) {
  const own = records.filter(r => r.name.endsWith('record-' + seed)).sort((a, b) => b.name.localeCompare(a.name));   // (precraft first)
  const r = own.find(r => r.done('logistic-science-pack')) || own[0];
  if (!r) continue;
  const gone = taken(seed).filter(g => g.name === 'RedScienceAtColumn');
  const times = gone.map(g => r.stage(g.stage) ?? Infinity);
  const red = t => r.at(t).red - times.filter(x => x <= t).length;
  const labs = t => r.at(t).labs - times.filter(x => x <= t).length;
  const [steel, green] = CHAINS.map(c => measured(r, c));
  const predict = how => {
    const opts = m => how === 'least' ? [1, units(CHAINS[m === steel ? 0 : 1].techs) / m.real] : [m.busy, Infinity];
    // (a research the change does not touch stays as recorded)
    const chain = (m, c, from) => !times.some(x => x < from + m.real) ? m.real
      : Math.max(m.real, duration(c, from, red, labs, ...opts(m)));
    const s = steel.from + chain(steel, CHAINS[0], steel.from);
    if (!green) return [s, null];
    const from = Math.max(green.from, s + (green.from - steel.to));
    return [s, from + chain(green, CHAINS[1], from)];
  };
  const least = predict('least'), likely = predict('as measured');
  const cell = (i, m) => !m ? '-' : !gone.length || least[i] - m.to < 1 && likely[i] - m.to < 1 ? `${min1(m.to)} (no change)`
    : `${min1(m.to)} -> ${min1(least[i])}..${min1(likely[i])}`;
  console.log(`   ${seed.padEnd(10)} ${(gone.map(g => g.stage).join(', ') || '-').padEnd(24)} ${cell(0, steel).padEnd(29)} ${cell(1, green)}`);
}
