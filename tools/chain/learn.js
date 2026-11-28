'use strict';
/*
  Weights of the strategy's score learnt from what speedrunners did (plan
  2.16, stage e): a conditional logit over the proposals at each decision
  of a follow run (chain-model.js --follow, speedruns/<run>-follow.json):
  P(proposal) = softmax(w . features), the player's own action (the
  proposal doing exactly it) to be the most likely, with an L2 penalty.

   - decisions: those where a proposal does what the player did and no
     rule that can't be outscored (1, 1b, 2: strategy.js HARD) decides;
   - features: those of strategy.js features(), with the rules' own ones
     (`rule X`) or without them (--no-rules: only what describes the action
     and the state, nothing tied to the rules' order);
   - fit: full-batch gradient descent (Adam) on the mean negative
     log-likelihood plus lambda * |w|^2;
   - check: on another run's decisions - the share where the player's
     action is the best proposal (top 1) or among the best 3, by the action's
     type, next to what the strategy's own order (OWN_WEIGHTS) does.

  node tools/chain/learn.js --train zaspar[,derek] [--test derek] [--lambda 0.01] [--no-rules]
                            [--iterations 3000] [--out tools/chain/learned/<name>.json]
*/
const fs = require('fs');
const path = require('path');
const Strategy = require('./strategy');
const {RUNS} = require('./compare');

const HARD = new Set(['end', '1', '1b', '2']);

function load(run) {
  const file = path.join(__dirname, RUNS[run].file.replace(/\.json$/, '-follow.json'));
  const record = JSON.parse(fs.readFileSync(file, 'utf8'));
  const out = [];
  for (const d of record.decisions) {
    if (!d.candidates || d.exact < 0) continue;
    if (d.candidates.some(c => HARD.has(c.rule))) continue;
    out.push({run, type: d.player.name.split(' ')[0], target: d.exact, chosen: d.chosen,
      candidates: d.candidates.map(c => c.features), names: d.candidates.map(c => c.name)});
  }
  return {decisions: out, total: record.decisions.length};
}

function featureNames(sets, rules) {
  const names = new Set();
  for (const s of sets) for (const d of s) for (const f of d.candidates) for (const k in f) names.add(k);
  return [...names].filter(k => rules || !k.startsWith('rule ')).sort();
}

// the decisions as dense rows: x[d][c] = feature values in `names` order
function dense(decisions, names) {
  const index = new Map(names.map((n, i) => [n, i]));
  return decisions.map(d => ({...d, x: d.candidates.map(f => {
    const row = new Float64Array(names.length);
    for (const k in f) if (index.has(k)) row[index.get(k)] = f[k];
    return row;
  })}));
}

function scores(x, w) {
  return x.map(row => { let s = 0; for (let i = 0; i < w.length; i++) s += w[i] * row[i]; return s; });
}

function nll(data, w, lambda) {
  let loss = 0;
  const grad = new Float64Array(w.length);
  for (const d of data) {
    const s = scores(d.x, w);
    const max = Math.max(...s);
    const e = s.map(v => Math.exp(v - max));
    const z = e.reduce((a, b) => a + b, 0);
    loss += -(s[d.target] - max - Math.log(z));
    for (let c = 0; c < d.x.length; c++) {
      const p = e[c] / z - (c === d.target ? 1 : 0);
      if (p === 0) continue;
      const row = d.x[c];
      for (let i = 0; i < w.length; i++) grad[i] += p * row[i];
    }
  }
  const n = Math.max(1, data.length);
  for (let i = 0; i < w.length; i++) { grad[i] = grad[i] / n + 2 * lambda * w[i]; }
  loss = loss / n + lambda * w.reduce((a, v) => a + v * v, 0);
  return {loss, grad};
}

function fit(data, dims, o) {
  const w = new Float64Array(dims);
  const m = new Float64Array(dims), v = new Float64Array(dims);
  const lr = o.lr || 0.05, b1 = 0.9, b2 = 0.999;
  let loss = 0;
  for (let t = 1; t <= o.iterations; t++) {
    const r = nll(data, w, o.lambda);
    loss = r.loss;
    for (let i = 0; i < dims; i++) {
      m[i] = b1 * m[i] + (1 - b1) * r.grad[i];
      v[i] = b2 * v[i] + (1 - b2) * r.grad[i] * r.grad[i];
      w[i] -= lr * (m[i] / (1 - Math.pow(b1, t))) / (Math.sqrt(v[i] / (1 - Math.pow(b2, t))) + 1e-8);
    }
  }
  return {w, loss};
}

// top 1 and top 3 by the action's type; `pick(d)` gives the scores of a decision
function accuracy(data, pick) {
  const by = {};
  const add = (k, top1, top3) => {
    const b = by[k] = by[k] || {n: 0, top1: 0, top3: 0};
    b.n++; b.top1 += top1; b.top3 += top3;
  };
  let nll = 0;
  for (const d of data) {
    const s = pick(d);
    const order = s.map((v, i) => [v, i]).sort((a, b) => b[0] - a[0] || a[1] - b[1]).map(e => e[1]);
    const place = order.indexOf(d.target);
    add('все', place === 0 ? 1 : 0, place < 3 ? 1 : 0);
    add(d.type, place === 0 ? 1 : 0, place < 3 ? 1 : 0);
    const max = Math.max(...s);
    nll += -(s[d.target] - max - Math.log(s.reduce((a, v) => a + Math.exp(v - max), 0)));
  }
  return {by, nll: nll / Math.max(1, data.length)};
}

const pct = (a, n) => n ? Math.round(100 * a / n) + ' %' : '—';
function table(title, acc) {
  const keys = Object.keys(acc.by).sort((a, b) => (a === 'все' ? -1 : b === 'все' ? 1 : acc.by[b].n - acc.by[a].n));
  return title + ': ' + keys.map(k => `${k} ${acc.by[k].n}: ${pct(acc.by[k].top1, acc.by[k].n)} / ${pct(acc.by[k].top3, acc.by[k].n)}`)
    .join(', ') + (Number.isFinite(acc.nll) ? `; −ln P ${acc.nll.toFixed(2)}` : '');
}

/*
  The choice in two steps (--two-step): first the type of action (place,
  craft, mine, remove, wait) from the state - a logit over the types
  present, its features the `<type> × ...` ones and the type itself -,
  then the action within its type from the action's own features. Scored
  as ln P(type) + ln P(action | type).
*/
const TYPES = ['place', 'craft', 'mine', 'remove', 'wait'];
function typeOf(f) { return TYPES.find(t => f['type ' + t]) || 'wait'; }
function twoStep(trainSet, testSet, names, o) {
  const isState = n => / × /.test(n) || n.startsWith('type ');
  const stateNames = names.filter(isState), ownNames = names.filter(n => !isState(n));
  // step 1: one row a type present, the target the player's type
  const typeData = (set) => dense(set.map(d => {
    const types = [...new Set(d.candidates.map(typeOf))];
    const rows = types.map(t => d.candidates.find(f => typeOf(f) === t));
    return {...d, candidates: rows, target: types.indexOf(typeOf(d.candidates[d.target])), types};
  }), stateNames);
  // step 2: the candidates of the player's type only
  const withinData = (set) => dense(set.map(d => {
    const t = typeOf(d.candidates[d.target]);
    const idx = d.candidates.map((f, i) => [f, i]).filter(([f]) => typeOf(f) === t);
    return {...d, candidates: idx.map(([f]) => f), target: idx.findIndex(([, i]) => i === d.target)};
  }), ownNames);
  const t1 = fit(typeData(trainSet), stateNames.length, o);
  const t2 = fit(withinData(trainSet), ownNames.length, o);
  const report = (set, title) => {
    const a1 = accuracy(typeData(set), d => scores(d.x, t1.w));
    const a2 = accuracy(withinData(set), d => scores(d.x, t2.w));
    console.log('  ' + table(title + ', вид действия', a1));
    console.log('  ' + table(title + ', действие внутри вида', a2));
  };
  report(trainSet, 'обучение');
  if (testSet.length) report(testSet, 'проверка');
}

/*
  Only the choice of a build (--builds, plan 2.16 stage d2): the player's
  builds, among the build proposals (rules 5, 6b, xp; one a method and
  item) - what to build next, the crafts and mining for it being the
  rules' (buildPlan). The rules' order among them: rule 5 by its deficit's
  place, then 6b, then xp.
*/
function buildsOnly(set) {
  const out = [];
  for (const d of set) {
    if (d.type !== 'place') continue;
    const seen = new Set(), keep = [];
    d.candidates.forEach((f, i) => {
      if (!f['type place'] || seen.has(d.names[i])) return;
      seen.add(d.names[i]);
      keep.push(i);
    });
    const target = keep.findIndex(i => d.names[i] === d.names[d.target]);
    if (target < 0 || keep.length < 2) continue;
    out.push({...d, candidates: keep.map(i => d.candidates[i]), names: keep.map(i => d.names[i]), target});
  }
  return out;
}

function main() {
  const args = process.argv.slice(2);
  const opt = (n, d) => { const i = args.indexOf('--' + n); return i >= 0 ? args[i + 1] : d; };
  const train = opt('train', 'zaspar').split(',');
  const test = (opt('test', '') || '').split(',').filter(Boolean);
  const lambda = Number(opt('lambda', '0.01'));
  const iterations = Number(opt('iterations', '3000'));
  const rules = !args.includes('--no-rules');
  const loaded = {};
  for (const r of new Set([...train, ...test])) loaded[r] = load(r);
  const builds = args.includes('--builds');
  const pickSet = builds ? buildsOnly : (s) => s;
  const trainSet = pickSet(train.flatMap(r => loaded[r].decisions));
  const testSet = pickSet(test.flatMap(r => loaded[r].decisions));
  if (builds) console.log(`только постройки: обучение ${trainSet.length} решений (` +
    `${(trainSet.reduce((a, d) => a + d.candidates.length, 0) / Math.max(1, trainSet.length)).toFixed(1)} кандидатов), проверка ${testSet.length}`);
  const names = featureNames([trainSet], rules);
  const tr = dense(trainSet, names), te = dense(testSet, names);
  for (const r of new Set([...train, ...test])) {
    console.log(`${RUNS[r].name}: точек решения ${loaded[r].total}, для обучения ${loaded[r].decisions.length} ` +
      `(действие игрока среди кандидатов, без жёстких правил)`);
  }
  if (args.includes('--two-step')) {
    console.log('в два шага (доля, где верное первое / среди первых трёх):');
    twoStep(trainSet, testSet, names, {lambda, iterations});
    return;
  }
  const started = Date.now();
  const {w, loss} = fit(tr, names.length, {lambda, iterations});
  console.log(`признаков ${names.length}${rules ? '' : ' (без признаков правил)'}, λ ${lambda}, ${iterations} шагов, ` +
    `−ln P на обучении ${loss.toFixed(3)} (${Date.now() - started} мс)`);
  console.log('доля, где действие игрока первое / среди первых трёх:');
  const own = (d) => d.candidates.map((f) => Strategy.OWN_WEIGHTS ? Object.keys(f).reduce((a, k) => a + (Strategy.OWN_WEIGHTS[k] || 0) * f[k], 0) : 0);
  console.log('  ' + table('обучение, выученные веса', accuracy(tr, d => scores(d.x, w))));
  console.log('  ' + table('обучение, порядок правил', {...accuracy(tr, own), nll: NaN}));
  if (te.length) {
    console.log('  ' + table('проверка (' + test.join(', ') + '), выученные веса', accuracy(te, d => scores(d.x, w))));
    console.log('  ' + table('проверка, порядок правил', {...accuracy(te, own), nll: NaN}));
  }
  const weights = {};
  names.forEach((n, i) => { if (Math.abs(w[i]) > 1e-4) weights[n] = +w[i].toFixed(4); });
  const top = Object.entries(weights).sort((a, b) => Math.abs(b[1]) - Math.abs(a[1])).slice(0, 16);
  console.log('крупные веса: ' + top.map(([k, v]) => `${k} ${v > 0 ? '+' : ''}${v.toFixed(2)}`).join(', '));
  const out = opt('out', path.join(__dirname, 'learned', train.join('+') + (builds ? '-builds' : '') + (rules ? '' : '-no-rules') + '.json'));
  fs.mkdirSync(path.dirname(out), {recursive: true});
  // a file chain-model.js --weights reads: the rules that can't be outscored stay as they are
  fs.writeFileSync(out, JSON.stringify(weights, null, 1));
  console.log('веса: ' + out);
}

if (require.main === module) main();
module.exports = {load, fit, dense, accuracy, featureNames, scores};
