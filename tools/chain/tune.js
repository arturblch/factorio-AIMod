'use strict';
/*
  The weights of the strategy's build choice (strategy.js builder,
  chain-model.js --build-weights) tuned by runs of the model at the bot's
  pace (plan 2.16, stage f): the cross-entropy method from the weights
  learnt from the speedrunners (learn.js --builds), the rules' order added
  as there (--build-weights adds nothing: the file holds both).

   - a candidate: the learnt part of the weights (the keys of --start);
     the rules' own weights (OWN_WEIGHTS: the rule, the deficit's place)
     are added to it unchanged, so the weights only reorder the builds;
   - its value: chain-model.js on --seeds with --goal and --minutes at
     --player: minus the milestones' minutes summed (one not reached counts
     as the run's minutes) plus invested a minute / 10, less --mu times the
     squared distance from the start (a pull towards what the players did);
   - each generation --population candidates around the mean (one is the
     mean itself), run --jobs at a time; the mean and spread move to the
     best --elite; the best ever is kept;
   - at the end the best, the start and the rules alone are run on the
     check runs (--check: other maps, the engine goal, the speedrunners'
     pace, a whole rocket).

  Everything goes to --out (a log a generation, then the check), the best
  weights to --best.

  node tools/chain/tune.js [--start tools/chain/learned/zaspar+derek-builds.json] [--seeds 1,2,3,4]
                           [--goal rocket] [--minutes 120] [--player bot] [--population 24] [--elite 6]
                           [--generations 10] [--sigma 0.3] [--mu 30] [--jobs 12]
                           [--out tools/chain/learned/tune.txt] [--best tools/chain/learned/tuned.json] [--no-check]
*/
const fs = require('fs');
const path = require('path');
const os = require('os');
const {execFile} = require('child_process');
const Strategy = require('./strategy');

const args = process.argv.slice(2);
const opt = (n, d) => { const i = args.indexOf('--' + n); return i >= 0 ? args[i + 1] : d; };
const here = __dirname;
const o = {
  start: opt('start', path.join(here, 'learned', 'zaspar+derek-builds.json')),
  seeds: opt('seeds', '1,2,3,4'), goal: opt('goal', 'rocket'), minutes: Number(opt('minutes', '120')),
  player: opt('player', 'bot'), population: Number(opt('population', '24')), elite: Number(opt('elite', '6')),
  generations: Number(opt('generations', '10')), sigma: Number(opt('sigma', '0.3')), mu: Number(opt('mu', '30')),
  jobs: Number(opt('jobs', String(Math.max(1, os.cpus().length - 4)))),
  out: opt('out', path.join(here, 'learned', 'tune.txt')), best: opt('best', path.join(here, 'learned', 'tuned.json')),
  check: !args.includes('--no-check'),
};
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'aimod-tune-'));
const say = (line) => { console.log(line); fs.appendFileSync(o.out, line + '\n'); };

const start = JSON.parse(fs.readFileSync(o.start, 'utf8'));
// the learnt part: the start's keys without the rules' own weights mixed in
const keys = Object.keys(start).filter(k => !(k in Strategy.OWN_WEIGHTS) || k === 'rank' || /^rule (5|6b|xp)$/.test(k)).sort();
const w0 = keys.map(k => start[k] - (Math.abs(start[k]) > 100 ? Strategy.OWN_WEIGHTS[k] || 0 : 0));

function weightsFile(w, name) {
  const all = {...Strategy.OWN_WEIGHTS};
  keys.forEach((k, i) => { all[k] = (all[k] || 0) + w[i]; });
  const file = path.join(tmp, name + '.json');
  fs.writeFileSync(file, JSON.stringify(all));
  return file;
}

// one run of the model: {reached, minutes, invested} from its summary line
function run(file, r) {
  return new Promise((resolve) => {
    const cli = [path.join(here, '..', 'chain-model.js'), '--goal', r.goal, '--minutes', String(r.minutes), '--seeds', r.seeds,
      '--player', r.player, '--quiet', '--no-vision', '--every', '0'];
    if (file) cli.push('--build-weights', file);
    execFile(process.execPath, cli, {maxBuffer: 1 << 26}, (err, stdout) => {
      const text = String(stdout || '');
      const m = /вехи (\d+) из (\d+) \(([\d.]+) мин\), вложено (\d+)\/мин/.exec(text.split('\n').reverse().find(l => /^всего|^карта/.test(l)) || '');
      if (!m) return resolve({reached: 0, of: 0, minutes: Infinity, invested: 0, error: err ? String(err).slice(0, 200) : 'no summary'});
      resolve({reached: Number(m[1]), of: Number(m[2]), minutes: Number(m[3]), invested: Number(m[4])});
    });
  });
}

async function pool(tasks, jobs) {
  const out = new Array(tasks.length);
  let next = 0;
  const worker = async () => { while (next < tasks.length) { const i = next++; out[i] = await tasks[i](); } };
  await Promise.all(Array.from({length: Math.min(jobs, tasks.length)}, worker));
  return out;
}

const value = (r, w) => -r.minutes + r.invested / 10 - o.mu * w.reduce((a, v, i) => a + (v - w0[i]) ** 2, 0);
const fmt = r => `вехи ${r.reached} из ${r.of} (${r.minutes} мин), вложено ${r.invested}/мин`;

// a normal sample (Box-Muller), from a seeded generator so a run can be repeated
let seed = 12345;
const rand = () => { seed = (seed * 1103515245 + 12345) % 2147483648; return (seed + 0.5) / 2147483648; };
const gauss = () => Math.sqrt(-2 * Math.log(rand())) * Math.cos(2 * Math.PI * rand());

async function main() {
  fs.mkdirSync(path.dirname(o.out), {recursive: true});
  fs.writeFileSync(o.out, '');
  const r0 = {goal: o.goal, minutes: o.minutes, seeds: o.seeds, player: o.player};
  say(`подбор весов выбора постройки: ${keys.length} весов, ${o.population} в поколении, ${o.generations} поколений, ` +
    `σ ${o.sigma}, μ ${o.mu}; прогон: ${o.goal}, ${o.minutes} мин, карты ${o.seeds}, игрок ${o.player}; ${o.jobs} сразу`);
  const [own, demo] = await pool([() => run(null, r0), () => run(weightsFile(w0, 'start'), r0)], o.jobs);
  say(`правила: ${fmt(own)}; веса показа: ${fmt(demo)} (оценка ${value(demo, w0).toFixed(0)})`);
  let mean = w0.slice(), sigma = keys.map(() => o.sigma);
  let best = {w: w0.slice(), r: demo, v: value(demo, w0)};
  for (let g = 1; g <= o.generations; g++) {
    const cands = [mean.slice()];
    while (cands.length < o.population) cands.push(mean.map((m, i) => m + sigma[i] * gauss()));
    const results = await pool(cands.map((w, i) => () => run(weightsFile(w, `g${g}-${i}`), r0)), o.jobs);
    const scored = cands.map((w, i) => ({w, r: results[i], v: value(results[i], w)})).sort((a, b) => b.v - a.v);
    if (scored[0].v > best.v) best = scored[0];
    const elite = scored.slice(0, o.elite);
    mean = keys.map((_, i) => elite.reduce((a, e) => a + e.w[i], 0) / elite.length);
    sigma = keys.map((_, i) => Math.max(0.03, Math.sqrt(elite.reduce((a, e) => a + (e.w[i] - mean[i]) ** 2, 0) / elite.length)));
    say(`поколение ${g}: лучшее ${fmt(scored[0].r)} (оценка ${scored[0].v.toFixed(0)}), середина ${fmt(results[0])}, ` +
      `σ ${(sigma.reduce((a, b) => a + b, 0) / sigma.length).toFixed(3)}; лучшее за всё время ${fmt(best.r)}`);
  }
  const weights = {};
  keys.forEach((k, i) => { weights[k] = +best.w[i].toFixed(4); });
  const all = {...Strategy.OWN_WEIGHTS};
  keys.forEach((k, i) => { all[k] = (all[k] || 0) + best.w[i]; });
  fs.writeFileSync(o.best, JSON.stringify(all, null, 1));
  say('лучшие веса (выученная часть): ' + keys.map((k, i) => `${k} ${weights[k] > 0 ? '+' : ''}${weights[k]} (было ${w0[i].toFixed(2)})`).join(', '));
  say('файл для --build-weights: ' + o.best);
  if (!o.check) return;
  const checks = [
    {name: 'ракета, bot, карты 5–8', goal: 'rocket', minutes: 120, seeds: '5,6,7,8', player: 'bot'},
    {name: 'ракета, bot, карты 1–4', goal: 'rocket', minutes: 120, seeds: '1,2,3,4', player: 'bot'},
    {name: 'двигатели 10/мин, bot, 6 карт', goal: 'engine-unit:10', minutes: 120, seeds: '1,2,3,4,5,6', player: 'bot'},
    {name: 'ракета, speedrun, карты 5–8', goal: 'rocket', minutes: 120, seeds: '5,6,7,8', player: 'speedrun'},
    {name: 'ракета до 600 мин, bot, карты 1–2', goal: 'rocket', minutes: 600, seeds: '1,2', player: 'bot'},
  ];
  const files = {'правила': null, 'показ': weightsFile(w0, 'check-start'), 'подбор': o.best};
  const tasks = [];
  for (const c of checks) for (const f in files) tasks.push(() => run(files[f], c).then(r => ({c, f, r})));
  const res = await pool(tasks, o.jobs);
  say('проверка:');
  for (const c of checks) {
    say(`  ${c.name}: ` + Object.keys(files).map(f => `${f} — ${fmt(res.find(x => x.c === c && x.f === f).r)}`).join('; '));
  }
}

main().catch(e => { say('ошибка: ' + (e && e.stack || e)); process.exit(1); });
