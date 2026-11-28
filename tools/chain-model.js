#!/usr/bin/env node
'use strict';
/*
  The chain model: the whole road from an empty map to goal items, without
  starting the game. A strategy (tools/chain/strategy.js) sees every link
  from ore to the goals, builds what the next stages will need ahead of
  them, and each time the bot is free adds the unit of the link furthest
  behind; a small world (tools/chain/sim.js) runs a map of ore patches, the
  base and the bot a second at a time, the bot's time - walks included -
  being the scarce thing. Data: Factorio 2.1 up to engines, military packs,
  steel furnaces and assembling machines 2, without oil (tools/chain/data.js).

  node tools/chain-model.js [--goal engine-unit:10[,item:rate...]] [--minutes 120] [--every 10]
                            [--seed 1 | --seeds 1,2,3] [--ahead 1] [--research 5] [--hand 4]
                            [--replace 0.4] [--lanes 0.5] [--recipes speedrun] [--search 1] [--horizon 5]
                            [--robots 0] [--quiet] [--no-vision] [--check]

   --goal      items and rates a minute (they grow by half each time all are met)
   --minutes   how long to run
   --every     a snapshot of the chain every this many minutes (0: none)
   --seed      the map; --seeds runs several and adds them up (only summaries)
   --ahead     stages built ahead of the current one
   --research  minutes a technology should take in the labs
   --hand      bot seconds a minute above which an item goes to an assembler
   --replace   share of the bot's time servicing above which burners are replaced
   --lanes     a half-lane once a plate lacks this share of one (0: no half-lanes)
   --recipes   follow the build order of a set in D.RECIPE_SETS (speedrun: the burner
               set before power, the personal assembling machines after automation)
   --robots    construction robots to keep: construction-robotics joins the roadmap, and
               where a roboport stands the bot puts builds down as blueprints for the robots
               instead of walking there (0: none)
   --map       a speedrun's own map (zaspar | derek, from its save: tools/chain/runmap.js) instead of
               one made from the seed; the bot walks straight between its places
   --at        start where the speedrun of --against stood at this minute (tools/chain/fromrun.js:
               its build order's phases standing by then, research, stock), --minutes more
   --follow    zaspar | derek: the bot does what the player did (tools/chain/follow.js: the
               replay log's actions up to --until minutes, 60), not what the strategy decides, and at
               each decision writes down the state and the strategy's own choice
               (tools/chain/speedruns/<run>-follow.json); --map and --player default to the run's,
               research to its queue
   --weights   own | <file.json>: the bot's choice by a score of what every rule proposes
               (strategy.js chooser: a weight a feature); own scores by the rules' order alone,
               which does what the rules do (without --search)
   --build-weights <file.json>: the rules decide whether to build, the weights which build
               (strategy.js builder: the build proposal of rules 5, 6b and xp scoring best)
   --teleport  a cheat: every walk of the bot is free (what walking costs)
   --serial-craft  the bot waits for its hand-crafts (the real bot's CraftRecipeTask) instead of
               walking and building while the craft queue works, as the game allows
   --search    builds tried ahead at each choice (1: the plain rule)
   --horizon   minutes each of them is run ahead
   --quiet     no events, only snapshots and the summary
   --check     exit code 1 if a goal isn't met within --minutes on some map
*/
const D = require('./chain/data');
const S = require('./chain/sim');
const Strategy = require('./chain/strategy');
const {modelValue, compareScore, runScore, RUNS, loadRun} = require('./chain/compare');
const {runMapOf} = require('./chain/runmap');
const {startFromRun} = require('./chain/fromrun');
const Follow = require('./chain/follow');
const Demos = require('./chain/demos');
const path = require('path');
const fs = require('fs');

function parse(argv) {
  const args = {goal: 'engine-unit:10', minutes: null, every: 10, quiet: false, vision: true, seeds: [1], options: {}};
  const opt = {'--ahead': 'ahead', '--research': 'researchMinutes', '--hand': 'handLimit', '--replace': 'replaceLoad',
    '--search': 'search', '--horizon': 'horizon', '--lanes': 'laneShare', '--expand': 'expand',
    '--robots': 'robots', '--fill': 'fill'};
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i];
    const value = () => argv[++i];
    if (a === '--goal') args.goal = value();
    else if (a === '--minutes') args.minutes = Number(value());
    else if (a === '--every') args.every = Number(value());
    else if (a === '--seed') args.seeds = [Number(value())];
    else if (a === '--seeds') args.seeds = value().split(',').map(Number);
    else if (opt[a]) args.options[opt[a]] = Number(value());
    else if (a === '--quiet') args.quiet = true;
    else if (a === '--no-vision') args.vision = false;
    else if (a === '--check') args.check = true;
    else if (a === '--sequence') args.sequence = true;
    else if (a === '--compare') args.compare = true;
    else if (a === '--against') args.against = value();
    else if (a === '--recipes') args.options.recipes = value();
    else if (a === '--serial-craft') args.options.serialCraft = true;
    else if (a === '--player') args.options.player = value();
    else if (a === '--teleport') args.options.teleport = true;
    else if (a === '--map') args.map = value();
    else if (a === '--at') args.at = Number(value());
    else if (a === '--follow') args.follow = value();
    else if (a === '--until') args.until = Number(value());
    else if (a === '--weights') args.weights = value();
    else if (a === '--build-weights') args.buildWeights = value();
    else { console.error('unknown argument ' + a); process.exit(2); }
  }
  // "research": research every technology, the run ends when it is done;
  // "rocket[:n]": rocket parts, n a minute (5), the run ends at the launch
  if (/^rocket(:|$)/.test(args.goal)) args.goal = 'rocket-part:' + (args.goal.split(':')[1] || 5);
  args.rocket = args.goal.startsWith('rocket-part');
  // a rocket or everything researched takes hours in the model
  if (args.minutes === null) args.minutes = args.rocket || args.goal === 'research' ? 900 : 120;
  args.goals = args.goal === 'research' ? [] : args.goal.split(',').map(g => {
    const [item, rate] = g.split(':');
    if (!D.RECIPES[item]) { console.error('unknown item ' + item); process.exit(2); }
    return {item, rate: Number(rate || 10)};
  });
  return args;
}

const pad = (s, n) => String(s).padEnd(n);
const lpad = (s, n) => String(s).padStart(n);
const num = (x, d = 1) => (x === undefined || x === null) ? '' : x.toFixed(d);
const clock = (t) => String(Math.floor(t / 60)).padStart(3) + ':' + String(Math.floor(t % 60)).padStart(2, '0');

function methodText(e) {
  if (e.blocked) return 'ждёт ' + e.blocked;
  return e.method || '';
}

function unitsText(e, world) {
  const by = {};
  for (const u of e.groups || []) {
    const b = by[u.method] = by[u.method] || {count: 0, places: new Set(), dead: 0};
    b.count += u.count;
    if (u.loc !== 'base') b.places.add(u.loc);
  }
  if (world) {
    for (const u of Object.values(world.units)) {
      if (u.item === e.item && u.dead > 0) (by[u.method] = by[u.method] || {count: 0, places: new Set(), dead: 0}).dead += u.dead;
    }
  }
  const parts = Object.keys(by).filter(m => by[m].count > 0 || by[m].dead > 0).map(m => m + ' ' + by[m].count +
    (by[m].places.size > 1 ? ' (' + by[m].places.size + ' залежи)' : '') + (by[m].dead ? ', выработано ' + by[m].dead : ''));
  if (e.add > 0) parts.push('+' + e.add + ' ' + e.method);
  return parts.join(', ');
}

const WHO = {bot: 'бот', goal: 'цель', research: 'лаборатории', power: 'станция', 'триггер': 'триггер'};
const who = (w) => WHO[w] || w;

// Why a group stood since `before` (world.idle copied then): "нет iron-ore 21 %, выход полон 3 %".
function idleText(world, group, before) {
  const now = world.idle[group] || {}, then = (before || {})[group] || {};
  const time = (now.time || 0) - (then.time || 0);
  if (time <= 0) return '';
  const parts = Object.keys(now).filter(k => k !== 'time')
    .map(k => [k, ((now[k] || 0) - (then[k] || 0)) / time]).filter(([, s]) => s >= 0.01)
    .sort((a, b) => b[1] - a[1]);
  if (parts.length === 0) return 'не стоит';
  const total = parts.reduce((a, [, s]) => a + s, 0);
  return 'стоит ' + Math.round(total * 100) + ' %: ' + parts.map(([k, s]) => k + ' ' + Math.round(s * 100) + ' %').join(', ');
}

/*
  The chain as Helmod shows a production block: a group of buildings for
  each product, the goal on top and ore at the bottom. A group's first line:
  its method, machines exactly (not rounded) and standing (+ to add), the
  rate planned and made, the stock; then what it takes in (← item rate)
  and who takes its product (→ taker planned / made), the surplus made over
  taken, and why it stood (since `before`, a copy of world.idle).
*/
function flowTable(plan, world, before) {
  const rows = [];
  const entries = Object.values(plan.entries).filter(e => e.rate > 0.001 || e.have > 0);
  entries.sort((a, b) => S.depth(b.item) - S.depth(a.item) || a.item.localeCompare(b.item));
  // what each group takes in, by the plan: entry Y says how much of Y group X takes
  const inputs = {};
  for (const e of Object.values(plan.entries)) {
    for (const taker in e.takers || {}) (inputs[taker] = inputs[taker] || []).push([e.item, e.takers[taker]]);
  }
  const head = (name, method, machines, planned, made, stock) =>
    '  ' + pad(name, 26) + pad(method, 20) + pad(machines, 30) + lpad(planned, 9) + lpad(made, 9) + lpad(stock, 7);
  rows.push(head('группа', 'способ', 'машин: точно / стоит (+надо)', 'план/мин', 'факт/мин', 'запас'));
  for (const e of entries) {
    const machines = e.exact !== undefined ? num(e.exact, 1) + ' / ' + (unitsText(e, world) || '0')
      : e.method === 'hand' ? 'руками ' + num(e.handSeconds) + ' с/мин' : '';
    rows.push(head(e.item, methodText(e), machines, num(e.rate), world ? num(world.rate[e.item] || 0) : '',
      world ? num(Math.max(0, world.stock[e.item] || 0), 0) : ''));
    const ins = (inputs[e.item] || []).filter(([, r]) => r > 0.05).map(([i, r]) => i + ' ' + num(r));
    const flow = world ? world.flow[e.item] || {} : {};
    const takers = new Set([...Object.keys(e.takers || {}), ...Object.keys(flow).filter(k => flow[k] > 0.05)]);
    let taken = 0;
    const outs = [...takers].map(t => {
      const p = (e.takers || {})[t] || 0, f = flow[t] || 0;
      taken += f;
      return [t, p, f];
    }).sort((a, b) => Math.max(b[1], b[2]) - Math.max(a[1], a[2]))
      .map(([t, p, f]) => who(t) + ' ' + num(p) + (world ? '/' + num(f) : ''));
    let line = '      ' + (ins.length ? '← ' + ins.join(', ') + '   ' : '') + (outs.length ? '→ ' + outs.join(', ') : '');
    if (world) {
      const surplus = (world.rate[e.item] || 0) - taken;
      if (Math.abs(surplus) >= 0.5) line += '   излишек ' + (surplus > 0 ? '+' : '') + num(surplus);
    }
    if (line.trim()) rows.push(line);
    if (world) {
      const idle = idleText(world, e.item, before);
      if (idle && idle !== 'не стоит') rows.push('      ' + idle);
    }
  }
  const labs = plan.labs;
  if (labs.rate > 0) {
    rows.push(head('лаборатории', methodText(labs), num(labs.exact, 1) + ' / ' + (unitsText(labs, world) || '0'), '', '', ''));
    if (world) { const idle = idleText(world, 'research', before); if (idle && idle !== 'не стоит') rows.push('      ' + idle); }
  }
  const power = plan.power;
  if (power.rate > 0 || power.have > 0) {
    rows.push(head('электричество (МВт)', methodText(power), num(power.exact, 1) + ' / ' + (unitsText(power, world) || '0'),
      num(power.rate, 1), world ? num(world.power.mw, 1) : '', ''));
    if (world) rows.push('      мощность ' + num(world.power.capacity, 1) + ' МВт, удовлетворено ' + share(world.power.satisfaction, 1));
  }
  return rows.join('\n');
}

// What stood most over the whole run: "iron-plate нет iron-ore 12 маш.-ч, ...", and the share of all.
function idleSummary(world) {
  let time = 0, lost = 0;
  const parts = [];
  for (const group in world.idle) {
    const g = world.idle[group];
    time += g.time || 0;
    for (const reason in g) {
      if (reason === 'time') continue;
      lost += g[reason];
      parts.push([group + ' — ' + reason, g[reason]]);
    }
  }
  parts.sort((a, b) => b[1] - a[1]);
  return share(lost, time) + ' времени зданий; больше всего: ' +
    parts.slice(0, 5).map(([k, s]) => k + ' ' + num(s / 3600, 1) + ' маш.-ч').join(', ');
}

function vision(goals, road) {
  console.log('Цель: ' + (goals.length ? goals.map(g => g.item + ' ' + g.rate + '/мин').join(', ') : 'изучить все технологии'));
  console.log('\nДорожная карта (технологии, которые нужны цели, по порядку):');
  for (const tech of road) {
    const t = D.TECHS[tech];
    const how = t.trigger ? 'триггер: сделать ' + t.trigger.count + ' ' + t.trigger.item
      : t.count + ' × (' + Object.keys(t.packs).join(' + ') + '), ' + t.time + ' с';
    console.log('  ' + pad(tech, 30) + how + (t.unlocks.length ? ' → ' + t.unlocks.join(', ') : ''));
  }
  if (goals.length === 0) return;
  const plan = Strategy.solve(null, {rates: Strategy.goalRates(goals), labs: {}}, {...Strategy.DEFAULTS, all: true});
  console.log('\nЦелевая база (всё изучено, с нуля, без подключения залежей):');
  console.log(flowTable(plan, null));
  const cost = {};
  let buildings = 0;
  for (const d of plan.deficits) {
    for (const item in d.cost) { S.rawCost(item, d.cost[item] * d.add, cost); buildings += d.cost[item] * d.add; }
  }
  console.log('  стоит: ' + ['iron-plate', 'copper-plate', 'stone', 'wood'].map(i => i + ' ' + Math.round(cost[i] || 0)).join(', ') +
    '; предметов-зданий ' + Math.round(buildings) + ', электричество ' + num(plan.power.rate, 2) + ' МВт');
}

/*
  The sequence of setting production up: for each stage (a technology, or
  the goal) from when it began, what was built during it, grouped by what
  it was for - the stage itself, built ahead for the next one, or a
  speedrun phase (world.builds, world.stages).
*/
function sequenceText(world) {
  const rows = ['', 'Последовательность организации производства (что построено на каждом этапе и для чего):'];
  const stages = world.stages || [];
  for (let i = 0; i < stages.length; i++) {
    const s = stages[i], end = i + 1 < stages.length ? stages[i + 1].t : world.t;
    const builds = (world.builds || []).filter(b => b.t >= s.t && b.t < end);
    rows.push('  ' + clock(s.t) + '–' + clock(end).trim() + '  этап ' + s.name + (builds.length ? '' : ': ничего не построено'));
    const by = {};
    for (const b of builds) {
      const g = by[b.for] = by[b.for] || {};
      const key = b.method + '→' + b.item;
      g[key] = (g[key] || 0) + 1;
    }
    const order = Object.keys(by).sort((a, b) => (a === s.name ? -1 : b === s.name ? 1 : a.localeCompare(b)));
    for (const f of order) {
      const label = f === s.name ? 'для этапа' : f;
      rows.push('      ' + pad(label + ':', 34) + Object.keys(by[f]).map(k => k + ' ' + by[f][k]).join(', '));
    }
  }
  return rows.join('\n');
}

// The run against one speedrun's own statistics (compare.js runScore).
function againstText(world, name) {
  const r = runScore(world, name);
  const rows = ['', 'Сверка с забегом ' + RUNS[name].name + ' по его сохранению (модель / забег; ошибка точки в скобках):'];
  const groups = {};
  const other = [];
  for (const row of r.rows) {
    if (row.point.kind !== 'count') { other.push(row); continue; }
    const g = row.point.name.replace(/ к \d+-й мин$/, '');
    (groups[g] = groups[g] || []).push(row);
  }
  const minutes = [...new Set(r.rows.filter(x => x.point.kind === 'count').map(x => x.point.minute))];
  rows.push('  ' + pad('мин', 14) + minutes.map(m => lpad(m, 9)).join(''));
  const f = (v) => v === null || v === undefined ? '—' : String(Math.round(v));
  for (const g in groups) {
    if (groups[g].every(x => x.point.run === 0 && !x.value)) continue;
    rows.push('  ' + pad(g, 14) + groups[g].map(x => lpad(f(x.value) + '/' + f(x.point.run), 9)).join(''));
  }
  for (const x of other) {
    rows.push('  ' + pad(x.point.name, 40) + lpad(f(x.value), 8) + lpad(f(x.point.run), 8) + lpad('(' + num(x.error, 2) + ')', 8));
  }
  const at = (m) => runScore(world, name, m);
  rows.push('  ошибка: до 30-й мин ' + num(at(30).score, 2) + ', до 60-й ' + num(at(60).score, 2) + ', вся ' + num(r.score, 2) + ' (' + r.n + ' точек)');
  return rows.join('\n');
}

// The run against the speedruns' saves (D.SPEEDRUN_REFERENCE).
function compareText(world) {
  const rows = ['', 'Сверка со спидранами (сохранения 2.0.77; минуты ±2; ошибка — ln отношения к ближнему сохранению):',
    '  ' + pad('показатель', 40) + lpad('1:59', 8) + lpad('3:28', 8) + lpad('модель', 9) + lpad('ошибка', 8)];
  const score = compareScore(world);
  D.SPEEDRUN_REFERENCE.forEach((ref, i) => {
    const v = modelValue(world, ref);
    const f = (x) => x === null || x === undefined ? '—' : num(x, ref.rate || ref.count ? 0 : 1);
    rows.push('  ' + pad(ref.name, 40) + lpad(f(ref.values[0]), 8) + lpad(f(ref.values[1]), 8) + lpad(f(v), 9) +
      lpad(num(score.rows[i], 2), 8));
  });
  const early = compareScore(world, 30);
  rows.push('  ошибка сверки: до 30-й мин ' + num(early.score, 2) + ' (' + early.n + ' точек), вся ' + num(score.score, 2) +
    ' (' + score.n + ')');
  return rows.join('\n');
}

function mapText(world) {
  const by = {};
  for (const p of world.map.patches) {
    (by[p.resource] = by[p.resource] || []).push(p.distance + ' кл. ' + Math.round(p.tiles * p.richness / 1000) + 'к');
  }
  return 'карта ' + world.map.seed + ': ' + Object.keys(by).map(r => r + ' ' + by[r].join(' / ')).join('; ') +
    '; вода ' + world.map.lake + ' кл.';
}

function share(part, total) { return total > 0 ? Math.round(part / total * 100) + ' %' : '-'; }

const TIME_NAMES = {build: 'стройка', craft: 'крафт', mine: 'добыча руками', service: 'обслуживание', wait: 'ожидание',
  remove: 'снятие', idle: 'простой', ghost: 'чертежи роботам'};
function timeText(spent) {
  const total = Object.values(spent).reduce((a, b) => a + b, 0);
  return Object.keys(spent).filter(k => spent[k] > 0.5).sort((a, b) => spent[b] - spent[a])
    .map(k => (TIME_NAMES[k] || k) + ' ' + share(spent[k], total)).join(', ');
}

function stageText(world) {
  const s = world.stage;
  if (!s) return '';
  let text;
  if (s.kind === 'goal') {
    text = 'цель ' + world.goals.map(g => g.item + ' ' + num(g.rate)).join(', ') + '/мин';
  } else if (s.kind === 'trigger') {
    const t = D.TECHS[s.tech].trigger;
    text = 'триггер ' + s.tech + ' (' + Math.floor(world.made[t.item] || 0) + '/' + t.count + ' ' + t.item + ')';
  } else {
    text = 'исследование ' + s.tech + ' (' + Math.floor(world.research && world.research.tech === s.tech ?
      world.research.progress : 0) + '/' + D.TECHS[s.tech].count + ')';
  }
  if (world.next) text += ', дальше ' + (world.next.kind === 'goal' ? 'цель' : world.next.tech);
  return text;
}

// One map: runs it, prints what it is asked to, returns the evaluation.
function runSeed(args, options, road, seed, verbose) {
  const milestones = [];
  const map = args.map ? runMapOf(args.map, seed) : null;
  const world = S.newWorld({roadmap: road, seed, map, goals: args.goals.map(g => ({...g})), onEvent: (e) => {
    if (/^(изучено|цель|всё изучено|ракета)/.test(e.text)) milestones.push(e);
    if (verbose && !args.quiet) console.log(clock(e.t) + '  ' + e.text);
  }});
  world.options = options;
  let follower = null;
  if (args.follow) {
    const base = path.join(__dirname, 'chain', RUNS[args.follow].file.replace(/\.json$/, ''));
    const lines = Demos.readLog(base + '-actions.jsonl');
    const {actions} = Demos.demos(lines, JSON.parse(fs.readFileSync(base + '.json', 'utf8')));
    const st = Follow.steps(actions, {until: args.until || 60});
    follower = Follow.follow(world, st.list);
    follower.skipped = st.skipped;
    follower.file = base + '-follow.json';
  }
  if (args.at) startFromRun(world, args.against || args.map, args.at, options.recipes);
  if (verbose) console.log(mapText(world) + '\n');
  let last = {}, lastIdle = {};
  const snapshot = (w) => {
    const spent = {};
    for (const k in w.botTime) spent[k] = w.botTime[k] - (last[k] || 0);
    last = {...w.botTime};
    console.log('\n== ' + clock(w.t) + ' | этап: ' + stageText(w));
    console.log('   бот: ' + timeText(spent) + ' | обслуживание сейчас ' + share(w.service, 1) +
      ' | электричество ' + num(w.power.mw, 2) + ' из ' + num(w.power.capacity, 2) + ' МВт | вложено ' +
      num(S.invested(w).total / (w.t / 60), 0) + '/мин');
    if (w.plan) console.log(flowTable(w.plan, w, lastIdle));
    lastIdle = structuredClone(w.idle);
    console.log('');
  };
  const started = Date.now();
  const weights = args.weights === 'own' ? Strategy.OWN_WEIGHTS : args.weights ? JSON.parse(fs.readFileSync(args.weights, 'utf8')) : null;
  const buildWeights = args.buildWeights ? JSON.parse(fs.readFileSync(args.buildWeights, 'utf8')) : null;
  S.run(world, follower ? follower.decide : weights ? Strategy.chooser(weights) :
    buildWeights ? Strategy.builder(buildWeights) : Strategy.decide, args.minutes,
    verbose ? args.every : 0, snapshot);
  if (follower) {
    fs.writeFileSync(follower.file, JSON.stringify(follower.record));
    console.log('\n== За игроком (' + RUNS[args.follow].name + ', до ' + (args.until || 60) + '-й мин его игры)\n' +
      Follow.summary(follower.record) + '\nне у модели: ' +
      Object.entries(follower.skipped).map(([k, v]) => k + ' ' + v).join(', ') + '\n(точки решения: ' + follower.file + ')');
  }
  const techs = {};
  let goalMet = null;
  for (const m of milestones) {
    const t = /^изучено: (.*)$/.exec(m.text);
    if (t) techs[t[1]] = m.t / 60;
    // the rocket's goal is its launch, not a rate of parts
    else if (goalMet === null && (!args.rocket || /^ракета/.test(m.text))) goalMet = m.t / 60;
  }
  const delivered = {};
  for (const g of args.goals) delivered[g.item] = world.delivered[g.item] || 0;
  return {seed, world, milestones, techs, goalMet, invested: S.invested(world).total / (world.t / 60), delivered,
    botTime: world.botTime, ms: Date.now() - started};
}

function summaryLine(r, road, minutes) {
  const reached = road.filter(t => r.techs[t] !== undefined).length + (r.goalMet !== null ? 1 : 0);
  const sum = road.reduce((a, t) => a + (r.techs[t] !== undefined ? r.techs[t] : minutes), 0) +
    (r.goalMet !== null ? r.goalMet : minutes);
  const research = r.world.goals.length === 0;
  const rocket = r.world.goals.some(g => g.item === 'rocket-part');
  const goal = research ? (r.goalMet !== null ? 'всё изучено на ' + num(r.goalMet) + ' мин' : 'изучено не всё')
    : rocket ? (r.goalMet !== null ? 'ракета запущена на ' + num(r.goalMet) + ' мин' : 'ракета не запущена (частей ' +
      Math.floor(r.world.stock['rocket-part'] || 0) + ' из ' + D.ROCKET_PARTS + ')')
    : 'цель ' + (r.goalMet !== null ? 'на ' + num(r.goalMet) + ' мин' : 'не достигнута');
  return {reached, sum, text: 'вехи ' + reached + ' из ' + (road.length + 1) + ' (' + num(sum) + ' мин), ' + goal +
    ', вложено ' + num(r.invested, 0) + '/мин' + (research || rocket ? '' : ', сдано ' + Object.keys(r.delivered)
    .map(i => i + ' ' + Math.round(r.delivered[i])).join(', ')) + ', очередь крафта занята ' +
    share(r.world.crafting || 0, r.world.t)};
}

function main() {
  const args = parse(process.argv);
  if (args.follow) {
    if (!RUNS[args.follow]) { console.error('unknown run ' + args.follow); process.exit(2); }
    args.map = args.map || args.follow;
    args.options.player = args.options.player || RUNS[args.follow].player;
  }
  const options = {...Strategy.DEFAULTS, ...(args.options.recipes ? {} : Strategy.OWN), ...args.options};
  const set = options.recipes ? D.RECIPE_SETS[options.recipes] : args.follow && D.RECIPE_SETS[RUNS[args.follow].set];
  if (options.recipes && !set) { console.error('unknown recipe set ' + options.recipes); process.exit(2); }
  // following a player: the research the player did by --until, in the player's order, joins the roadmap
  let played = [];
  if (args.follow) {
    const base = path.join(__dirname, 'chain', RUNS[args.follow].file.replace(/\.json$/, ''));
    const until = (args.until || 60) * 3600;
    played = Demos.readLog(base + '-actions.jsonl').filter(e => e.k === 'research' && e.t < until && D.TECHS[e.n])
      .map(e => e.n).filter((t, i, all) => all.indexOf(t) === i);
  }
  const road = Strategy.roadmap(args.goals, played.length ? played : set && set.research,
    [...played, ...(options.robots > 0 ? ['construction-robotics'] : [])]);
  if (args.vision) vision(args.goals, road);
  console.log('');
  const single = args.seeds.length === 1;
  const results = [];
  for (const seed of args.seeds) {
    const r = runSeed(args, options, road, seed, single);
    results.push(r);
    const line = summaryLine(r, road, args.minutes);
    if (single) {
      console.log('\n== Итог за ' + args.minutes + ' мин');
      for (const m of r.milestones) console.log('  ' + clock(m.t) + '  ' + m.text);
      console.log('  ' + line.text);
      console.log('  бот за всё время: ' + timeText(r.botTime));
      if (options.robots > 0) {
        const w = r.world;
        const byRobots = (w.events || []).filter(e => /^построено роботами/.test(e.text));
        const first = byRobots[0];
        const roboports = Object.values(w.units).filter(u => u.method === 'roboport').reduce((a, u) => a + u.count, 0);
        console.log('  роботы: ' + Math.floor(w.stock['construction-robot'] || 0) + ' шт., робопортов ' + roboports +
          ', построено роботами ' + byRobots.length + (first ? ' (первое на ' + num(first.t / 60) + ' мин)' : '') +
          ', работа роботов ' + num((w.robotTime || 0) / 3600) + ' робото-ч');
      }
      console.log('  простой зданий: ' + idleSummary(r.world));
      const built = Object.values(r.world.units).filter(u => u.count > 0)
        .map(u => u.method + '→' + u.item + (u.loc !== 'base' ? '@' + u.loc : '') + ' ' + u.count);
      console.log('  стоит: ' + built.join(', '));
      if (r.world.goals.length) {
        console.log('  цель сейчас: ' + r.world.goals.map(g => g.item + ' ' + num(g.rate) + '/мин, делают ' +
          num(r.world.rate[g.item] || 0)).join('; '));
      }
      console.log('  (' + r.ms + ' мс)');
      if (args.sequence) console.log(sequenceText(r.world));
      if (args.compare) console.log(compareText(r.world));
      if (args.against) console.log(againstText(r.world, args.against));
    } else {
      const cmp = (args.compare ? '; сверка ' + num(compareScore(r.world, 30).score, 2) + ' / ' + num(compareScore(r.world).score, 2) : '') +
        (args.against ? '; против ' + args.against + ' ' + num(runScore(r.world, args.against, 30).score, 2) + ' / ' +
          num(runScore(r.world, args.against, 60).score, 2) + ' / ' + num(runScore(r.world, args.against).score, 2) : '');
      console.log('карта ' + lpad(seed, 4) + ': ' + line.text + '; бот: ' + timeText(r.botTime) + cmp + ' (' + r.ms + ' мс)');
    }
  }
  if (!single) {
    let reached = 0, sum = 0, invested = 0;
    const time = {};
    for (const r of results) {
      const line = summaryLine(r, road, args.minutes);
      reached += line.reached; sum += line.sum; invested += r.invested;
      for (const k in r.botTime) time[k] = (time[k] || 0) + r.botTime[k];
    }
    console.log('\nвсего ' + results.length + ' карт: вехи ' + reached + ' из ' + results.length * (road.length + 1) +
      ' (' + num(sum) + ' мин), вложено ' + num(invested, 0) + '/мин; бот: ' + timeText(time));
    if (args.compare) {
      const mean = (upTo) => results.reduce((a, r) => a + compareScore(r.world, upTo).score, 0) / results.length;
      console.log('ошибка сверки со спидранами (среднее по картам): до 30-й мин ' + num(mean(30), 2) + ', вся ' + num(mean(), 2));
    }
    if (args.against) {
      const mean = (upTo) => results.reduce((a, r) => a + runScore(r.world, args.against, upTo).score, 0) / results.length;
      console.log('ошибка против ' + RUNS[args.against].name + ' (среднее по картам): до 30-й мин ' + num(mean(30), 2) +
        ', до 60-й ' + num(mean(60), 2) + ', вся ' + num(mean(), 2));
    }
  }
  if (args.check && results.some(r => r.goalMet === null)) {
    console.log('ПРОВАЛ: цель не достигнута за ' + args.minutes + ' мин на картах ' +
      results.filter(r => r.goalMet === null).map(r => r.seed).join(', '));
    process.exit(1);
  }
}

main();
