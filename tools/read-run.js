/*
  What a recorded game's time went to: leg by leg what the leg took against its research alone, what the bot was at, where it
  stood still, what it carried to machines ten minutes at a time, when it last built and last fed the labs. Node, no dependencies. The base itself is read by tools/read-base.js.

    node tools/read-run.js <record.jsonl> [--log <bot.log>] [--out <game.txt>] [--json <out.json>]
  Without --log and --out the files beside the record are taken: <name>-bot.log, <name>.txt. The record: run-headless.ps1 -Record.

  Purpose of a walk: the first task that is not a walk after it (a walk has no purpose of its own in the record).
  Marks, from 15 recorded games (.claude/runs/2026-12-25-reading/1-runs.md): nothing built for 10 min (6.9 at most in a sound game)
  says that nothing new will stand; no packs brought for 10 min (8.9 at most) says that the labs starve. Needs both.
*/
const fs = require('fs');
const a = process.argv.slice(2), opt = k => { const i = a.indexOf('--' + k); return i < 0 ? undefined : a[i + 1]; }, file = a[0];
const KINDS = [['build', 'стройка', /^(PlaceBuilding|BuildBuilding|BuildBlueprint|LayBelt|ClearArea|Remove|ReplaceB)/], ['packs', 'пакеты в лаборатории', /^FeedMachine.*(science-pack|into lab)|^CollectBlueprintOutput.*science-pack|^CarryPacks/],
  ['feed', 'сырьё в сундуки и машины', /^FeedMachine|^StockChest/], ['fuel', 'топливо и уголь', /^Fuel|coal/], ['collect', 'сбор готового', /^(CollectBlueprintOutput|WaitForOutput|Collect|HandSmelt)/], ['mine', 'добыча руками', /^Mine/], ['craft', 'крафт', /^Craft|^Precraft/], ['research', 'ждёт у исследования', /^Research/], ['order', 'выбирает дело', /./]];
const what = n => n.replace(/ - (\d+(\.\d+)? x )?/, ' ').replace(/ up to .*| \(.*| Position.*/, '').slice(0, 60); // the task and its item, without counts and places
const kindOf = n => KINDS.find(k => k[2].test(n))[0], M = t => t / 3600;
function read(file, o = {}) {
  const L = fs.readFileSync(file, 'utf8').trim().split('\n').map(l => { try { return JSON.parse(l); } catch (e) { return null; } }).filter(Boolean), end = L[L.length - 1].t;
  // stretches of one kind of work
  const tasks = L.filter(e => e.k === 'task'), work = []; let next = 'order';
  for (let i = tasks.length - 1; i >= 0; i--) { const e = tasks[i], walk = /^MoveTo/.test(e.n); if (!walk) next = kindOf(e.n); const to = i + 1 < tasks.length ? tasks[i + 1].t : end; if (to > e.t) work.push({ from: e.t, to, kind: next, walk }); }
  work.reverse();
  const at = L.filter(e => e.k === 'at'), stands = []; let s = null;
  for (const e of at) { if (s && Math.hypot(e.p[0] - s.p[0], e.p[1] - s.p[1]) < 3) { s.to = e.t; add(s.top, what(e.top), 1); } else { if (s && s.to - s.from > 2 * 3600) stands.push(s); s = { p: e.p, from: e.t, to: e.t, top: { [what(e.top)]: 1 } }; } } if (s && s.to - s.from > 2 * 3600) stands.push(s);
  let walked = at.slice(1).map((e, i) => [e.t, Math.hypot(e.p[0] - at[i].p[0], e.p[1] - at[i].p[1])]);
  const begin = L.length && M(L[0].t) > 5 ? L[0].t : 0; // (a record of a run from a save starts at the save's minute)
  const gaps = (times, least) => { const out = []; let p = begin; for (const t of [...times, end]) { if (t - p > least * 3600) out.push([M(p), M(t)]); p = t; } return out; };
  const builds = L.filter(e => e.k === 'build').map(e => e.t), fed = work.filter(w => w.kind === 'packs' && !w.walk).map(w => w.from), done = new Map(L.filter(e => e.k === 'researched').map(e => [e.n, e.t]));
  const names = require('./planner/lua-data.js').parseLua(fs.readFileSync(require('path').join(__dirname, '../blueprints/milestones.lua'), 'utf8')), miles = (Array.isArray(names) ? names : Object.values(names)).map(m => m.tech), replay = Object.fromEntries((Array.isArray(names) ? names : Object.values(names)).map(m => [m.tech, m.minute]));
  const alone = {}, txt = o.out || file.replace(/\.jsonl$/, '.txt'), log = o.log || file.replace(/\.jsonl$/, '-bot.log');
  if (fs.existsSync(txt)) for (const m of fs.readFileSync(txt, 'utf8').matchAll(/held ([a-z0-9-]+): took ([\d.]+) min, its research alone ([\d.]+) min; labs \((\d+)\): (.*)/g)) alone[m[1]] = { alone: +m[3], labs: +m[4], doing: m[5].trim() };
  const legs = []; let from = begin; for (const m of [...miles.filter(t => done.has(t)), null]) { const to = m ? done.get(m) : end; if (to <= from) continue; const q = { name: m || 'после последней вехи', from: M(from), to: M(to), replay: replay[m], time: {}, walk: 0, tiles: 0, ...(alone[m] || {}) };
    for (const w of work) { const x = Math.min(w.to, to) - Math.max(w.from, from); if (x > 0) { add(q.time, w.kind, M(x)); if (w.walk) q.walk += M(x); } } for (const [t, d] of walked) if (t > from && t <= to) q.tiles += d; q.builds = builds.filter(t => t > from && t <= to).length; legs.push(q); from = to; }
  // what the bot carried, by item, ten minutes at a time: how often it put it in, and the minutes the task and the way to it took
  const carried = {}; next = ''; for (let i = tasks.length - 1; i >= 0; i--) { const e = tasks[i]; if (!/^MoveTo/.test(e.n)) next = e.n; const q = next.match(/^(FeedMachineTask|GatherResourceTask|CollectBlueprintOutputTask) - (?:[\d.]+ (?:x )?)?(?:up to )?([a-z][a-z0-9-]+)/); if (!q) continue;
    const t = Math.floor(M(e.t) / 10) * 10, c = ((carried[q[2]] = carried[q[2]] || {})[t] = carried[q[2]][t] || { n: 0, min: 0 }); c.min += M((i + 1 < tasks.length ? tasks[i + 1].t : end) - e.t); if (e.n === next && q[1] === 'FeedMachineTask') c.n++; }
  const stages = []; if (fs.existsSync(log)) for (const m of fs.readFileSync(log, 'utf8').matchAll(/Stage (\S+) (from|through at) ([\d.]+) min, expected ([\d.]+)/g)) { let s = stages.find(q => q.id === m[1]); if (!s) stages.push(s = { id: m[1] }); if (m[2] === 'from') { if (s.from === undefined) s.from = +m[3]; } else if (s.to === undefined) s.to = +m[3]; }
  return { file, begin: M(begin), end: M(end), ...ahead(stages, new Set(done.keys()), fs.statSync(file).mtimeMs, begin > 0), legs, stands: stands.map(q => ({ p: q.p, from: M(q.from), to: M(q.to), top: Object.entries(q.top).sort((x, y) => y[1] - x[1])[0][0] })), noBuild: gaps(builds, 10), carried, noPacks: fed.length ? gaps(fed.filter(t => t >= fed[0]), 10).filter(g => g[0] > 0) : [], stages };
}
/* the stages of the order the game never came to, and what each waits for. The order is the one in the folder now: with a game of another
   order (`strange`: stages it built that the order lacks) the list says little */
function ahead(stages, done, at, from) {
  const v = x => Array.isArray(x) ? x : Object.values(x || {}), order = v(Object.values(require('./planner/lua-data.js').parseLua(fs.readFileSync(require('path').join(__dirname, '../blueprints/orders.lua'), 'utf8')))[0]), all = order.flatMap(p => v(p.stages).map(s => ({ ...s, id: s.id || s.key, milestone: p.milestone })));
  const past = new Set(stages.filter(s => s.to !== undefined).map(s => s.id)), begun = new Set(stages.map(s => s.id)), known = new Set(all.map(s => s.id));
  const waits = s => [...v(s.needs && s.needs.researched).filter(t => !done.has(t)).map(t => 'исследование ' + t), ...v(s.needs && s.needs.stages).filter(t => !past.has(t)).map(t => 'этап ' + t), ...Object.keys(s.needs && s.needs.made || {}).map(t => 'продукт ' + t)];
  const first = from ? Math.min(...all.map((s, i) => begun.has(s.id) ? i : Infinity)) : 0; // (from a save: what stands before the first stage begun was through before it)
  if (from) all.slice(0, first).forEach(s => past.add(s.id));
  return { left: all.filter((s, i) => i >= first && !begun.has(s.id)).map(s => ({ id: s.id, milestone: s.milestone, waits: waits(s) })), newer: fs.statSync(require('path').join(__dirname, '../blueprints/orders.lua')).mtimeMs > at, strange: stages.filter(s => !known.has(s.id)).length, begun: stages.length };
}
function add(o, k, v) { o[k] = (o[k] || 0) + v; }
const num = v => String(+v.toFixed(v < 10 ? 1 : 0)).replace('.', ',');
function report(R) {
  const out = [], say = t => out.push(t), pad = (t, n) => String(t).padEnd(n);
  say(`ПРОГОН  ${R.begin ? `из сохранения, минуты ${num(R.begin)}–${num(R.end)}` : num(R.end) + ' мин'}`); say(''); say('ОТРЕЗКИ                   до мин  реплей  разница  занял  одно исслед.  во сколько раз   на что ушло время бота');
  for (const q of R.legs) { const all = q.to - q.from, t = Object.entries(q.time).sort((a, b) => b[1] - a[1]).filter(x => x[1] / all > .04).map(([k, v]) => `${KINDS.find(z => z[0] === k)[1]} ${Math.round(100 * v / all)} %`);
    say(`  ${pad(q.name, 24)} ${num(q.to).padStart(5)}  ${(q.replay ? num(q.replay) : '–').padStart(6)}  ${(q.replay ? (q.to < q.replay ? '−' : '+') + num(Math.abs(q.to - q.replay)) : '–').padStart(7)}  ${num(all).padStart(5)}  ${(q.alone ? num(q.alone) : '–').padStart(8)}  ${(q.alone ? num(all / q.alone) : '–').padStart(10)}         ${t.join(', ')}; из этого ходьба ${Math.round(100 * q.walk / all)} %`); }
  const held = R.legs.filter(q => q.alone).map(q => ({ ...q, lost: q.to - q.from - q.alone })).sort((a, b) => b.lost - a.lost)[0]; if (held) say(`  больше всего потеряно: ${held.name}, ${num(held.lost)} мин сверх исследования; лаборатории: ${held.doing}`);
  const slow = R.stages.filter(s => s.to !== undefined && s.from !== undefined).map(s => ({ ...s, t: s.to - s.from })).sort((a, b) => b.t - a.t); if (slow.length) { say(''); say('ДОЛГИЕ ЭТАПЫ  ' + slow.slice(0, 6).map(s => `${s.id} ${num(s.t)} мин (${num(s.from)}–${num(s.to)})`).join('; ')); const open = R.stages.filter(s => s.to === undefined); if (open.length) say('НЕ КОНЧЕНЫ  ' + open.map(s => `${s.id} с ${num(s.from)}`).join('; ')); }
  if (R.begun) { say(''); say('ЧТО ДАЛЬШЕ'); if (!R.left.length) say('  в заказе больше нет этапов: строить боту нечего'); for (const s of R.left.slice(0, 3)) say(`  ${s.id} (${s.milestone}): ${s.waits.length ? 'ждёт: ' + s.waits.join(', ') : 'ничего не ждёт, не начат'}`); if (R.left.length > 3) say(`  и ещё ${R.left.length - 3}`); if (R.newer) say(`  список по нынешнему orders.lua, он новее игры${R.strange ? `: ${R.strange} из ${R.begun} её этапов в нём нет` : ''}; этих этапов в её заказе могло не быть`); else if (R.begin && R.left.length) say('  этап мог пройти и до сохранения: запись его не видела'); }
  const items = Object.entries(R.carried).map(([k, v]) => [k, v, Object.values(v).reduce((a, c) => a + c.min, 0), Object.values(v).reduce((a, c) => a + c.n, 0)]).filter(q => q[3]).sort((a, b) => b[2] - a[2]), packs = items.filter(q => /science-pack/.test(q[0])), rest = items.filter(q => !packs.includes(q)).slice(0, 4);
  if (items.length) { const tens = []; for (let t = Math.floor(R.end / 10) * 10; t >= R.begin - 10 && t >= 0 && tens.length < 10; t -= 10) tens.unshift(t); say(''); say('ПОДВОЗ РУКАМИ, раз (минут) за каждые 10 мин'); say('  ' + pad('с минуты', 24) + tens.map(t => String(t).padStart(10)).join('')); for (const [k, v] of [...packs, ...rest]) say('  ' + pad(k, 24) + tens.map(t => (v[t] ? `${v[t].n} (${num(v[t].min)})` : '–').padStart(10)).join('')); }
  say(''); say('ТРЕВОГИ');
  for (const s of R.stands) say(`  бот стоит ${num(s.to - s.from)} мин у (${s.p.map(Math.round).join('; ')}), ${num(s.from)}–${num(s.to)}: ${s.top}`);
  for (const g of R.noBuild) say(`  ничего не построено ${num(g[1] - g[0])} мин, ${num(g[0])}–${num(g[1])}`);
  for (const g of R.noPacks) say(`  пакеты в лаборатории не носил ${num(g[1] - g[0])} мин, ${num(g[0])}–${num(g[1])}`);
  if (!R.stands.length && !R.noBuild.length && !R.noPacks.length) say('  нет'); return out.join('\n');
}
module.exports = { read, report, KINDS };
if (require.main === module) { if (!file) { console.log('node tools/read-run.js <record.jsonl> [--log <bot.log>] [--out <game.txt>]'); process.exit(1); } const R = read(file, { log: opt('log'), out: opt('out') }); if (opt('json')) fs.writeFileSync(opt('json'), JSON.stringify(R)); console.log(report(R)); }
