/*
  What a built base is at, read from the milestone back: how much is left to it, which chain holds it, which links are missing,
  and how long the base goes on without the bot. Node, no dependencies.

    powershell -File tools/dump-layout.ps1 -Save <zip> -Out .claude/runs/layouts/<name>.json -Flow 18000      (15 s: the base alone for 5 min)
    node tools/read-base.js --base <name> [--goal <technology>] [--rate <packs a minute>] [--all] [--page <out.html> [--run <record.jsonl>] [--title <text>]]
    node tools/read-base.js --base <name> --graph <out.json>      the same as data, for a program: the form is in tools/flow-graph.js
    node tools/read-base.js --compare <before>,<after>            two bases of one minute, before a change and after it: which link got stronger, which weaker
    node tools/read-base.js --selftest

  Words (docs/reading-the-base.md):
    link     machines of one product that stand within GAP tiles of one another. Its state is the share of the time over the window
    port     what brings an item to a link: belt (or a machine right beside it), chest (the bot fills it), pipe, hand (nothing leads to
             it at all). A port is open when nothing but the bot can bring the item
    need     items a minute the goal's rate takes, worked back by the recipes; can: the machines at full work; does: measured
    cause    from the labs up the chain of what is lacked, to the first link that is not itself short of something:
               gap       its makers have it and nothing but the bot brings it          -> a belt
               delivery  a belt leads there, the makers stand with full output          -> the belt, its lanes, the inserters
               machines  the makers work all the time                                   -> more of them
               supply    no ore, fuel or power                                          -> that
               foreign   an item nobody down the lane takes stands on it                -> where it gets onto the belt
               nobody    nothing makes it                                               -> a block
               locked    no machine can make it yet, by hand only                       -> the research that opens the machine
               research  its recipe is not researched, nobody can make it, by hand neither -> that research
  The bot's mod does not run in the dump: the first minute is close to the game, the later ones are the base left to itself.
*/
const fs = require('fs'), path = require('path');
const L = require('./explain-layout.js'), B = require('./why-belts.js');
const { CARRIED } = require('./flow-graph.js');
const N = JSON.parse(fs.readFileSync(path.join(__dirname, 'planner/speedrun/numbers.json')));
const { at, links, dims, carries, isIns, isDrill, isWell, isMachine, isChest, isPipe, kindFor, DIRS, turn, reach } = L;
const GAP = 4, BUSY = .8, FULL = new Set(['full_output', 'waiting_for_space_in_destination', 'fluid_production_overload', 'full_burnt_result_output']);
const DARK = new Set(['no_power', 'low_power', 'no_fuel', 'no_minable_resources', 'no_input_fluid', 'disabled', 'frozen']);
const tile = Math.floor, vals = o => Array.isArray(o) ? o : Object.values(o || {}), sum = o => vals(o).reduce((a, b) => a + b, 0);
const add = (o, k, v) => { o[k] = (o[k] || 0) + v; }, top = o => Object.entries(o).sort((a, b) => b[1] - a[1]);
const RU = { ...B.item && {}, 'automation-science-pack': 'красные пакеты', 'logistic-science-pack': 'зелёные пакеты', 'chemical-science-pack': 'синие пакеты', 'production-science-pack': 'фиолетовые пакеты', 'utility-science-pack': 'жёлтые пакеты', 'transport-belt': 'конвейеры', 'petroleum-gas': 'газ', water: 'вода', 'light-oil': 'лёгкая нефть', 'heavy-oil': 'тяжёлая нефть', lab: 'лаборатории', power: 'ток', pipe: 'трубы', steam: 'пар' };
const ru = n => RU[n] || B.item(n);

/* the dump with what it says of states, on the objects of explain-layout.js */
function load(base) {
  const W = L.load({ base }), file = [path.join(__dirname, '../.claude/runs/layouts', base + '.json'), base].find(f => fs.existsSync(f)), raw = JSON.parse(fs.readFileSync(file));
  if (!raw.state) throw new Error(`${base}: no states in the dump; make it with dump-layout.ps1 -Flow 18000`);
  const more = new Map(raw.entities.map(e => [e.n + '@' + e.x + ',' + e.y, e])), list = at(W, W.end - .02);
  for (const e of list) { const q = more.get(e.n + '@' + e.x + ',' + e.y); if (q) for (const k of ['s', 'w', 'k', 'has', 'inn', 'res', 'fuel', 'left', 'm', 'p']) if (q[k] !== undefined) e[k] = k === 'w' ? vals(q[k]) : q[k]; }
  return { W, list, state: raw.state, bots: vals(raw.bots), minute: W.end };
}
const productOf = e => isDrill(e.n) ? e.m || e.ore : kindFor(e.n).t === 'lab' ? 'lab' : /boiler|generator/.test(kindFor(e.n).t) ? 'power' : e.r && N.recipes[e.r] ? null : undefined;
const outputs = e => { const p = productOf(e); if (p) return [p]; const r = N.recipes[e.r]; return r ? [...Object.keys(r.results), ...Object.keys(r.fluid_out)] : []; };
const speed = e => isDrill(e.n) ? (N.drills[e.n] || {}).speed || 0 : (N.machines[e.n] || {}).speed || 1;
// items a minute of one machine at full work
function rates(e) {
  if (isWell(e.n)) return { 'crude-oil': 600 * Math.max(.2, (e.left || 300000) / 300000) }; // (300000 is a yield of 100 %)
  if (isDrill(e.n)) return { [productOf(e)]: 60 * speed(e) };
  const r = N.recipes[e.r]; if (!r) return {};
  return Object.fromEntries([...Object.entries(r.results), ...Object.entries(r.fluid_out)].map(([k, v]) => [k, 60 * v * speed(e) / r.energy]));
}
const takes = (e, packs) => kindFor(e.n).t === 'lab' ? packs : N.recipes[e.r] && !isDrill(e.n) ? [...Object.keys(N.recipes[e.r].ingredients), ...Object.keys(N.recipes[e.r].fluid_in)] : [];
const isFluid = i => Object.values(N.recipes).some(r => i in r.fluid_in || i in r.fluid_out) || i === 'crude-oil' || i === 'water';

/* who can bring what to whom, over belts, inserters, chests, pipes */
function graph(S) {
  const M = B.model(S.W), { get, ins, touch } = M, byKey = new Map(S.list.map(e => [e.n + '@' + e.x + ',' + e.y, e])), own = e => e && byKey.get(e.n + '@' + e.x + ',' + e.y) || e;
  const given = new Map(), put = (to, by, from) => { if (!to) return; if (!given.has(to)) given.set(to, []); given.get(to).push({ by, from: own(from) }); };
  for (const e of M.list) { if (e.d === undefined) continue;
    if (isIns(e.n)) { const v = DIRS[e.d], r = reach(e.n); const a = get(e.x + v[0] * r, e.y + v[1] * r), b = get(e.x - v[0] * r, e.y - v[1] * r); if (b && !carries(b)) put(own(b), e, a); }
    else if (isDrill(e.n) && !isWell(e.n) && kindFor(e.n).out) { const q = turn(kindFor(e.n).out, e.d), b = get(e.x + q[0], e.y + q[1]); if (b && !carries(b)) put(own(b), e, e); } }
  // where a belt's things come from: every machine, drill or chest that puts onto it or onto what runs into it
  const memo = new Map();
  function sources(belt) {
    if (memo.has(belt)) return memo.get(belt);
    const seen = new Set([belt]), todo = [belt], from = new Set(); let len = 0;
    while (todo.length) { const b = todo.pop(); len++; for (const t of touch.get(b) || []) if (t.how !== 'take') from.add(own(t.how === 'ore' ? t.by : t.other)); for (const l of ins.get(b) || []) if (!seen.has(l.from)) { seen.add(l.from); todo.push(l.from); } }
    from.delete(undefined); const r = { from: [...from], belts: seen }; memo.set(belt, r); return r;
  }
  // {how, makers} of `item` at machine e
  function port(e, item, been = new Set()) {
    if (isFluid(item)) { const makers = piped(e, item); return { how: makers.length ? 'pipe' : 'none', makers }; }
    been.add(e); const makers = new Set(), chests = new Set(); let how = 'hand', belts = false;
    const from = (s, viaBelt) => { if (!s || been.has(s)) return;
      if (carries(s)) { for (const q of sources(s).from) from(q, true); return; }
      if (isChest(s.n)) { been.add(s); const g = given.get(s) || []; let fed = false; for (const q of g) { const n = makers.size; from(q.from, viaBelt); fed = fed || makers.size > n; } if (!fed && (s.has && s.has[item] || !g.length)) chests.add(s); if (fed && viaBelt) belts = true; return; }
      if (kindFor(s.n).t === 'lab' && kindFor(e.n).t === 'lab') { const p = port(s, item, been); p.makers.forEach(m => makers.add(m)); p.chests && p.chests.forEach(m => chests.add(m)); if (p.how === 'belt') belts = true; return; }
      if (outputs(s).includes(item)) { makers.add(s); if (viaBelt) belts = true; } };
    for (const g of given.get(e) || []) from(g.from, false);
    if (makers.size) how = belts ? 'belt' : 'direct'; else if ([...chests].some(c => c.has && c.has[item] || (given.get(e) || []).some(g => g.from === c))) how = 'chest';
    return { how, makers: [...makers], chests: [...chests] };
  }
  // what the machines and chests down a belt take off it: items, or null when a chest without a filter takes anything
  const down = new Map();
  function wanted(belt, packs) {
    if (down.has(belt)) return down.get(belt);
    const seen = new Set([belt]), todo = [belt], out = new Set(); let any = false;
    while (todo.length) { const b = todo.pop(); for (const t of touch.get(b) || []) if (t.how === 'take' && t.other) { const o = own(t.other); if (isChest(o.n) || carries(o)) any = true; else { takes(o, packs).forEach(i => out.add(i)); if (o.fuel || /furnace|boiler|burner/.test(o.n)) ['coal', 'wood', 'solid-fuel'].forEach(i => out.add(i)); } }
      for (const l of M.outs.get(b) || []) if (!seen.has(l.to)) { seen.add(l.to); todo.push(l.to); } }
    const r = any || !out.size ? null : out; down.set(belt, r); return r;
  }
  /* items that stand on a lane where machines wait and that nobody further down takes: {item, tiles, starved, joint} */
  function foreign(packs) {
    const by = {}, lies = (b, i) => vals(b.l).some(l => l && l[i]), runs = (b, i) => vals(b.f).some(l => l && l[i]);
    for (const b of M.belts) { const t = (touch.get(b) || []).filter(q => q.how === 'take' && q.other && isMachine(q.other.n)); if (!t.length) continue; const w = wanted(b, packs); if (!w) continue;
      for (const l of vals(b.l)) for (const i of Object.keys(l || {})) if (!w.has(i) && !runs(b, i)) (by[i] = by[i] || []).push({ b, ms: t.map(q => own(q.other)) }); }
    return Object.entries(by).map(([item, a]) => { const ms = [...new Set(a.flatMap(q => q.ms))], hungry = ms.filter(m => m.s && (m.s.working || 0) < .05 * sum(m.s) && Object.keys(m.k || {}).length);
      // up the belt to the place where a belt with this item alone runs into one that also carries what is wanted
      const joints = [], pure = b => lies(b, item) && vals(b.l).every(q => Object.keys(q || {}).every(k => k === item));
      for (const b of sources(a[0].b).belts) if (!pure(b)) for (const l of ins.get(b) || []) if (pure(l.from) && l.how === 'side') joints.push([l.from, b]);
      return { item, tiles: a.length, hot: a.map(q => own(q.b)), ms, hungry, joints, links: [...new Set(ms.map(m => m.link))] }; }).filter(q => q.hungry.length).sort((a, b) => b.hungry.length - a.hungry.length);
  }
  const g = M.g, wet = new Map();
  function piped(e, item) {
    const seen = new Set([e]), todo = [e], out = new Set();
    while (todo.length) { const p = todo.pop(); if (!wet.has(p)) wet.set(p, links(p, g, M.list).filter(l => l.kind === 'pipe' || l.kind === 'pair').map(l => l.to));
      for (const o of wet.get(p)) { if (seen.has(o)) continue; seen.add(o); const m = own(o); if (isPipe(o.n) || /tank|^pump$/.test(o.n)) todo.push(o); else if (outputs(m).includes(item) || item === 'water' && o.n === 'offshore-pump') out.add(m); } }
    return [...out];
  }
  // every net of pipes: what reaches over how many tiles (320 is the game's limit)
  function nets() {
    const seen = new Set(), out = []; for (const p of M.list) { if (!isPipe(p.n) || seen.has(p)) continue; const todo = [p], ps = [], ends = new Set(); seen.add(p);
      while (todo.length) { const q = todo.pop(); ps.push(q); for (const l of links(q, g, M.list)) if (l.kind === 'pipe' || l.kind === 'pair') { if (isPipe(l.to.n) || /tank/.test(l.to.n)) { if (!seen.has(l.to)) { seen.add(l.to); todo.push(l.to); } } else ends.add(own(l.to)); } }
      const x = ps.map(q => q.x), y = ps.map(q => q.y); out.push({ tiles: ps.length, extent: Math.max(Math.max(...x) - Math.min(...x), Math.max(...y) - Math.min(...y)) + 1, ends: [...ends] }); }
    return out.sort((a, b) => b.extent - a.extent);
  }
  return { port, sources, given, own, foreign, nets, model: M };
}

/* machines of one product near one another; a link whose machines feed different takers is parted (two furnace lines side by side) */
function split(S) {
  const M = S.list.filter(e => e.s && !/offshore/.test(e.n)), key = e => (productOf(e) || e.r || 'idle ' + e.n) + (isDrill(e.n) ? ' ore' : ''), up = new Map(M.map(e => [e, e]));
  const root = e => { while (up.get(e) !== e) e = up.get(e); return e; };
  const gap = (a, b) => { const [w, h] = dims(a.n, a.d), [p, q] = dims(b.n, b.d); return Math.max(Math.abs(a.x - b.x) - (w + p) / 2, Math.abs(a.y - b.y) - (h + q) / 2); };
  const by = {}; for (const e of M) (by[key(e)] = by[key(e)] || []).push(e);
  for (const [k, a] of Object.entries(by)) for (let i = 0; i < a.length; i++) for (let j = i + 1; j < a.length; j++) if (gap(a[i], a[j]) <= (k === 'power' ? 8 : isWell(a[i].n) ? 60 : GAP)) up.set(root(a[i]), root(a[j]));
  const G = new Map(); for (const e of M) { const r = root(e); if (!G.has(r)) G.set(r, []); G.get(r).push(e); }
  const out = [...G.values()].map(ms => { const e = ms[0], q = { key: key(e), product: productOf(e) || e.r, drill: isDrill(e.n), ms, st: {}, lacks: {}, w: [], can: {}, does: {}, left: 0 };
    const n = q.n = sum(ms.map(m => sum(m.s)));
    for (const m of ms) { m.link = q; const own = sum(m.s) || 1, r = rates(m), busy = (m.s.working || 0) / own;
      for (const [k, v] of Object.entries(m.s)) add(q.st, k, v / n); for (const [k, v] of Object.entries(m.k || {})) add(q.lacks, k, v / n);
      vals(m.w).forEach((v, i) => { q.w[i] = (q.w[i] || 0) + v; }); for (const [k, v] of Object.entries(r)) { add(q.can, k, v); add(q.does, k, v * busy); } q.left += m.left || 0; }
    const per = ms.length * (S.state.step ? 3600 / S.state.step : 60); q.w = q.w.map(v => Math.min(1, v / per));
    q.work = q.st.working || 0; q.full = 0; q.dark = 0; for (const [k, v] of Object.entries(q.st)) { if (FULL.has(k)) q.full += v; if (DARK.has(k)) q.dark += v; } q.short = Math.max(0, 1 - q.work - q.full - q.dark);
    // one by one: a mean hides six that work and sixteen that never do
    q.busy = ms.filter(m => (m.s.working || 0) >= .8 * sum(m.s)).length; q.idle = ms.filter(m => (m.s.working || 0) <= .02 * sum(m.s)).length; q.made = ms.some(m => m.p !== undefined) ? sum(ms.map(m => m.p || 0)) : null;
    q.mode = q.work >= .5 ? 'work' : ['full', 'short', 'dark'].sort((a, b) => q[b] - q[a])[0];
    q.box = [Math.min(...ms.map(m => m.x - dims(m.n, m.d)[0] / 2)), Math.min(...ms.map(m => m.y - dims(m.n, m.d)[1] / 2)), Math.max(...ms.map(m => m.x + dims(m.n, m.d)[0] / 2)), Math.max(...ms.map(m => m.y + dims(m.n, m.d)[1] / 2))]; return q; });
  return named(out);
}
function named(out) {
  const seen = {}; out.sort((a, b) => b.ms.length - a.ms.length); for (const q of out) { const t = (q.drill ? 'буры: ' : '') + (q.product ? ru(q.product) : /furnace/.test(q.ms[0].n) ? 'печи без сырья' : 'машины без рецепта'); seen[t] = (seen[t] || 0) + 1; q.name = t + (seen[t] > 1 ? ' №' + seen[t] : ''); }
  for (const q of out) if (seen[q.name] > 1) q.name += ' №1';
  return out;
}


/* the goal: which technologies are left to it, how many packs, how many a minute it is to get */
const parse = f => require('./planner/lua-data.js').parseLua(fs.readFileSync(path.join(__dirname, '../blueprints', f), 'utf8'));
const milestones = () => vals(parse('milestones.lua')).map(m => m.tech);
// technologies no pack opens, and what opens them (base game's technology.lua)
const DEED = { 'steam-power': 'iron-plate', electronics: 'copper-plate', 'automation-science-pack': 'lab', 'steel-axe': 'steel-plate', 'oil-processing': 'crude-oil', 'uranium-processing': 'uranium-ore', 'space-science-pack': 'satellite' };
const tellDeed = d => `${d.tech} открывается не пакетами, а делом: ${d.kind === 'mine-entity' ? 'добыть' : d.kind === 'craft-item' ? 'сделать' : 'запустить'} ${d.item ? ru(d.item) : ''}`.trim();
function goal(S, o = {}) {
  const done = new Set(vals(S.state.researched)), tech = o.goal || milestones().find(t => !done.has(t)); if (!tech) return null;
  const goals = vals(vals(parse('base.lua'))[0].goals), i = goals.findIndex(g => g.milestone === tech), left = new Set();
  (function go(t) { if (done.has(t) || left.has(t) || !N.technologies[t]) return; left.add(t); N.technologies[t].prerequisites.forEach(go); })(tech);
  const packs = {}; let seconds = 0; for (const t of left) { const q = N.technologies[t], part = t === S.state.research ? 1 - (S.state.progress || 0) : 1; for (const [k, v] of Object.entries(q.packs || {})) add(packs, k, v * part); seconds += (q.lab_seconds || 0) * part; }
  let rate = o.rate, by = 'задан'; if (!rate) { rate = i >= 0 && goals[i].rate; by = 'цель в base.lua'; } if (!rate) { rate = (goals.filter(g => g.rate).pop() || {}).rate || 45; by = 'темп последней цели, у этой своего нет'; }
  const most = Math.max(1, ...Object.values(packs)), want = Object.fromEntries(Object.entries(packs).map(([k, v]) => [k, rate * v / most]));
  const deeds = [...left].filter(t => N.technologies[t].trigger).map(t => ({ tech: t, kind: N.technologies[t].trigger, item: DEED[t] || null }));
  return { tech, left: [...left], deeds, packs, seconds, rate, by, want, minutes: most / rate };
}
/* items a minute for `want`, by the recipes back to the ore */
const MAKES = {}; for (const [n, r] of Object.entries(N.recipes)) if (!/barrel|liquefaction|kovarex|uranium|cracking|nuclear/.test(n)) for (const k of [...Object.keys(r.results), ...Object.keys(r.fluid_out)]) if (n === k || !MAKES[k]) MAKES[k] = n;
Object.assign(MAKES, { 'petroleum-gas': 'basic-oil-processing' });
function demand(want) {
  const need = {}, go = (i, v, up = []) => { add(need, i, v); const r = N.recipes[MAKES[i]]; if (!r || i === 'water' || i === 'crude-oil' || up.includes(i)) return; const made = r.results[i] || r.fluid_out[i]; for (const [k, q] of [...Object.entries(r.ingredients), ...Object.entries(r.fluid_in)]) go(k, v * q / made, [...up, i]); };
  for (const [k, v] of Object.entries(want)) go(k, v); return need;
}

/* no machine can make it yet: the recipe or every machine for it is still to be researched */
const OPENS = {}; for (const [t, q] of Object.entries(N.technologies)) for (const k of q.unlocks || []) (OPENS[k] = OPENS[k] || []).push(t);
function locked(S, item) { const done = new Set(vals(S.state.researched)), open = k => !OPENS[k] || OPENS[k].some(t => done.has(t)), r = N.recipes[MAKES[item]]; if (!r || item === 'crude-oil') return ''; return !open(MAKES[item]) ? 'research' : Object.entries(N.machines).some(([k, m]) => (m.categories || []).some(c => r.categories.includes(c)) && open(k)) ? '' : 'locked'; }
/* why `item` is short at the machines `ms`: the chain up to the first link that is short of nothing itself. While the bot keeps up
   with what it carries, the gap is no brake but a risk: then the chain goes on to the makers (`kept`) */
function cause(S, G, A, need, ms, item, been = []) {
  const step = { item, at: ms[0].link, n: ms.length }, P = ms.map(m => G.port(m, item)), makers = [...new Set(P.flatMap(p => p.makers))], fed = P.filter(p => p.makers.length).length;
  const all = A.filter(q => item in q.can), lies = stockOf(S, item) + S.bots.reduce((a, b) => a + (b.has && b.has[item] || 0), 0);
  step.how = makers.length ? P.find(p => p.makers.length).how : P.some(p => p.how === 'chest') ? 'chest' : 'hand'; step.fed = fed; step.stock = lies;
  if (!makers.length || fed < ms.length / 2) { step.kind = all.length ? 'gap' : locked(S, item) || 'nobody'; step.makers = all; if (!all.length) return [step];
    const does = G.now(item), want = need[item] || 0; step.kept = lies < LIES * want && all.reduce((a, q) => a + q.full * q.ms.length, 0) < .5 * sum(all.map(q => q.ms.length)); step.does = step.total = does; step.want = want;
    return step.kept && does < .98 * want ? [step, ...brake(S, G, A, need, all.flatMap(q => q.ms), item, been)] : [step]; }
  const [first, ...rest] = brake(S, G, A, need, makers.filter(m => m.s), item, been);
  if (first.kind === 'full') first.kind = 'delivery';
  return [{ ...step, ...first, at: step.at, n: step.n, how: step.how }, ...rest];
}
const LIES = 5; // minutes of the need that lie in chests and with the bot: more of it and the carrying is the brake
/* what holds the makers of an item */
function brake(S, G, A, need, by, item, been) {
  const st = { work: 0, full: 0, dark: 0, short: 0 }, lacks = {}, dark = {}, step = { item, at: null, n: by.length, makers: [...new Set(by.map(m => m.link))], count: by.length, st };
  if (!by.length) return [{ ...step, kind: 'delivery' }];
  for (const m of by) { const n = sum(m.s) || 1; for (const [k, v] of Object.entries(m.s)) { st[k === 'working' ? 'work' : FULL.has(k) ? 'full' : DARK.has(k) ? 'dark' : 'short'] += v / n / by.length; if (DARK.has(k)) add(dark, k, v); } for (const [k, v] of Object.entries(m.k || {})) add(lacks, k, v / n / by.length); }
  step.can = step.makers.reduce((a, q) => a + (q.can[item] || 0), 0); step.does = step.makers.reduce((a, q) => a + (q.does[item] || 0), 0); step.want = need[item] || 0; step.total = G.now(item);
  const next = top(lacks)[0];
  if (st.full >= .15 && st.full >= st.short && st.full >= st.dark) return [{ ...step, kind: 'full' }];
  if (st.dark > st.short && st.dark > .1) return [{ ...step, kind: 'supply', dark: top(dark)[0][0] }];
  if (next && st.short >= .1 && !step.makers.some(q => been.includes(q))) return [{ ...step, kind: 'waits' }, ...cause(S, G, A, need, by.filter(m => (m.k || {})[next[0]]), next[0], [...been, ...step.makers])];
  return [{ ...step, kind: 'machines' }];
}
const stockOf = (S, item) => S.list.reduce((a, e) => a + (isChest(e.n) && e.has && e.has[item] || 0), 0);
const HOW = { belt: 'лента', direct: 'из машины в машину', pipe: 'труба', chest: 'сундук, его наполняет бот', hand: 'ничего не ведёт, носит бот', none: 'трубы нет' };
const SUPPLY = { no_fuel: 'нет топлива', no_power: 'нет тока', low_power: 'мало тока', no_minable_resources: 'кончилась руда', no_input_fluid: 'нет воды или пара' };

function read(S, o = {}) {
  const T = goal(S, o), G = graph(S), A = part(S, G, split(S)), need = T ? demand(T.want) : {}, packs = T ? Object.keys(T.packs) : [], min = S.state.minutes, rate = (a, b, k, w = 'made') => ((b[w][k] || 0) - (a[w][k] || 0));
  const last = min.length - 1, now = k => rate(min[0], min[1], k), after = k => rate(min[last - 1], min[last], k);
  // what is made is the game's own count of the first minute; the links' share of it goes by how much each worked
  G.now = now; const worked = {}; for (const q of A) for (const [k, v] of Object.entries(q.does)) add(worked, k, v); for (const q of A) for (const k of Object.keys(q.does)) if (worked[k]) q.does[k] = Math.min(q.can[k], q.does[k] * now(k) / worked[k]);
  // ports: every item a link takes
  for (const q of A) { q.ports = {}; for (const m of q.ms) for (const i of takes(m, packs)) { const p = G.port(m, i), r = q.ports[i] = q.ports[i] || { how: {}, from: new Set(), chests: new Set(), n: 0 }; r.n++; add(r.how, p.how, 1); p.makers.forEach(x => x.link && r.from.add(x.link)); (p.chests || []).forEach(c => r.chests.add(c)); } }
  const items = Object.entries(need).filter(([k]) => k !== 'water').map(([k, v]) => ({ item: k, need: v, can: A.reduce((a, q) => a + (q.can[k] || 0), 0), now: now(k), after: after(k) })).map(r => ({ ...r, holds: T.rate * r.can / r.need, gives: T.rate * r.now / r.need })).sort((a, b) => a.holds - b.holds);
  const watts = e => (N.machines[e.n] || N.drills[e.n] || N.inserters[e.n] || {}).fuel ? 0 : (N.machines[e.n] || N.drills[e.n] || N.inserters[e.n] || {}).power || 0;
  const power = { now: vals(S.state.mw)[0] || 0, has: .9 * S.list.filter(e => kindFor(e.n).t === 'generator').length, full: S.list.reduce((a, e) => a + watts(e), 0) / 1e6 };
  const labs = A.filter(q => q.product === 'lab'), LM = labs.flatMap(q => q.ms), lw = min.slice(1).map((_, i) => labs.reduce((a, q) => a + (q.w[i] || 0) * q.ms.length, 0) / Math.max(1, LM.length));
  const lack = {}; for (const m of LM) for (const [k, v] of Object.entries(m.k || {})) add(lack, k, v / sum(m.s) / LM.length);
  const chains = top(lack).filter(([, v]) => v > .05).map(([k, v]) => ({ item: k, share: v, steps: cause(S, G, A, need, LM.filter(m => (m.k || {})[k]), k) }));
  for (const k of packs) if (!A.some(q => k in q.can) && !chains.some(c => c.item === k)) chains.unshift({ item: k, share: null, steps: [{ item: k, at: labs[0], n: LM.length, kind: locked(S, k) || 'nobody' }] });
  // open ports on the way to the goal, with how long the chests last at full work
  const open = []; for (const q of A) for (const [i, p] of Object.entries(q.ports)) { const n = (p.how.hand || 0) + (p.how.chest || 0) + (p.how.none || 0); if (!n || q.product !== 'lab' && !outputsNeeded(q, need)) continue;
    const eats = q.product === 'lab' ? (T.want[i] || 0) * n / LM.length : q.ms.reduce((a, m) => a + eat(m, i), 0) * n / q.ms.length, chest = [...p.chests].reduce((a, c) => a + (c.has && c.has[i] || 0), 0), inside = q.ms.reduce((a, m) => a + (m.inn && m.inn[i] || 0), 0);
    // one line for an item and a kind of taker
    let o = open.find(x => x.item === i && x.to === q.product); if (!o) open.push(o = { link: q, to: q.product, item: i, n: 0, of: 0, eats: 0, chest: 0, links: [], makers: A.filter(x => i in x.can) });
    o.n += n; o.of += q.ms.length; o.eats += eats; o.chest += chest + inside; o.links.push(q); }
  for (const o of open) { for (const q of A) if (q.product === o.to && !o.links.includes(q)) o.of += q.ms.length; o.minutes = o.eats ? o.chest / o.eats : Infinity; }
  open.sort((a, b) => (b.link.product === 'lab') - (a.link.product === 'lab') || a.minutes - b.minutes);
  const fed = new Set(A.flatMap(q => Object.values(q.ports).flatMap(p => [...p.from]))), bot = S.bots[0], nowhere = A.filter(q => q.product !== 'lab' && q.product !== 'power' && !fed.has(q) && Object.keys(q.can).length && !outputsNeeded(q, need) && q.full > .5), never = A.filter(q => q.made === 0);
  const places = packs.map(k => ({ item: k, made: min[0].made[k] || 0, used: min[0].used[k] || 0, chest: stockOf(S, k), bot: bot && bot.has && bot.has[k] || 0, labs: LM.reduce((a, m) => a + (m.inn && m.inn[k] || 0), 0), belts: S.list.reduce((a, e) => a + (e.l ? vals(e.l).reduce((x, l) => x + (l && l[k] || 0), 0) : 0), 0) }));
  const ore = A.filter(q => q.drill && !isWell(q.ms[0].n) && q.left).map(q => ({ link: q, minutes: q.left / Math.max(.01, Object.values(q.does)[0]) }));
  return { T, G, A, need, items, chains, open, ore, labs: { n: LM.length, w: lw }, foreign: G.foreign(packs), nets: G.nets(), nowhere, never, places, bot, power, minute: S.minute };
}
const eat = (m, i) => { const r = N.recipes[m.r]; return r ? 60 * (r.ingredients[i] || r.fluid_in[i] || 0) * speed(m) / r.energy : 0; };
const outputsNeeded = (q, need) => Object.keys(q.can).some(k => need[k]);
function part(S, G, A) {
  const packs = ['automation-science-pack', 'logistic-science-pack', 'chemical-science-pack', 'production-science-pack', 'utility-science-pack'], fed = new Map();
  for (const q of A) for (const m of q.ms) for (const i of takes(m, packs)) for (const x of G.port(m, i).makers) { if (!fed.has(x)) fed.set(x, new Set()); fed.get(x).add(q); }
  const out = []; for (const q of A) { const by = new Map(); if (q.ms.length >= 8 && q.product !== 'power' && q.product !== 'lab') for (const m of q.ms) { const k = [...(fed.get(m) || [])].map(x => x.name).sort().join('|'); if (!by.has(k)) by.set(k, []); by.get(k).push(m); }
    const parts = [...by.values()].sort((a, b) => b.length - a.length), big = parts.filter(p => p.length >= 4); if (big.length < 2) { out.push(q); continue; }
    parts.filter(p => p.length < 4).forEach(p => big[0].push(...p)); for (const p of big) out.push(...split({ ...S, list: p }, true)); }
  return named(out);
}

/* the report */
const num = v => v === Infinity ? '∞' : v >= 100 ? String(Math.round(v)) : String(+v.toFixed(v < 10 ? 1 : 0)).replace('.', ','), pc = v => Math.round(100 * v) + ' %';
const MODE = { work: 'работает', full: 'полон выход', short: 'ждёт входа', dark: 'стоит' };
const many = (n, one, few, lot) => n % 10 === 1 && n % 100 !== 11 ? one : n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 10 || n % 100 > 20) ? few : lot;
const doing = q => q.st ? Object.entries({ 'работают': q.st.work, 'полон выход': q.st.full, 'ждут входа': q.st.short, 'без тока, топлива или руды': q.st.dark }).filter(x => x[1] > .04).map(([k, v]) => k + ' ' + pc(v)).join(', ') : '';
const names = a => a.slice(0, 3).map(q => q.name).join(', ') + (a.length > 3 ? ' и ещё ' + (a.length - 3) : '');
function tellStep(s) {
  const who = s.makers && s.makers.length ? names(s.makers) : '', to = s.at ? ' → ' + s.at.name.replace(/ №\d+$/, '') : '', of = s.want ? `${s.total > s.does * 1.05 ? `сами дают ${num(s.does)}, вся база ${num(s.total)}` : `делают ${num(s.total)}`} из ${num(s.want)} нужных в минуту` : `делают ${num(s.does || 0)} в минуту`;
  if (s.kind === 'gap') return s.kept ? `носит бот и пока успевает (лежит готовых ${num(s.stock)}): ${ru(s.item)}${to}, ${of}` : `РАЗРЫВ: ${ru(s.item)}${to} (машин без подвода: ${s.n - (s.fed || 0)}): ${HOW[s.how]}; лежит ${num(s.stock)} шт., ${of}`;
  if (s.kind === 'research') return `НЕ ИССЛЕДОВАНО: ${ru(s.item)}${to}: рецепта ещё нет`;
  if (s.kind === 'locked') return `ТОЛЬКО РУКАМИ: ${ru(s.item)}${to}: машину для этого ещё не открыли`;
  if (s.kind === 'nobody') return `НЕТ БЛОКА: ${ru(s.item)}${to}: не делает никто`;
  if (s.kind === 'delivery') return `ДОСТАВКА: ${ru(s.item)}${to}: ${HOW[s.how]} есть, но у поставщиков (${who}) ${doing(s)}`;
  if (s.kind === 'full') return `ВЫВОЗ: ${ru(s.item)}: ${who}: ${doing(s)}`;
  if (s.kind === 'machines') return `МАШИНЫ: ${ru(s.item)}: ${who} (${s.count} ${many(s.count, 'машина', 'машины', 'машин')}) ${doing(s)}, больше ${num(s.can)} в минуту им не сделать; ${of}`;
  if (s.kind === 'supply') return `ПИТАНИЕ: ${ru(s.item)}: ${who}: ${SUPPLY[s.dark] || s.dark}`;
  return `${ru(s.item)}: ${who}: ${doing(s)}`;
}
const BLIND = 'чем занят бот и что он построит дальше (tools/read-run.js по записи игры); «нужно» и «выдержит» взяты по рецептам и паспорту машин, остальное измерено; ленты смотрели 20 секунд, это одна минута одной игры.';
/* the reading in a few sentences: what holds, what to do, what would hold next, what stops without the bot */
const DO = { research: s => `исследовать, потом поставить блок: ${ru(s.item)}`, gap: s => `подвести ленту: ${ru(s.item)}${s.at ? ' → ' + s.at.name.replace(/ №\d+$/, '') : ''}`, delivery: s => `чинить доставку: ${ru(s.item)}`, full: s => `чинить вывоз: ${ru(s.item)}`, machines: s => `добавить машин: ${ru(s.item)}`, supply: s => `${ru(s.item)}: ${SUPPLY[s.dark] || s.dark}`, nobody: s => `поставить блок: ${ru(s.item)}`, locked: s => `сделать руками: ${ru(s.item)}` };
function idleWhy(R, item) {
  const v = { full: 0, short: 0, dark: 0 }, l = {}; let n = 0; for (const q of R.A) if (item in q.can) { n += q.ms.length; for (const k of Object.keys(v)) v[k] += q[k] * q.ms.length; for (const [k, x] of Object.entries(q.lacks)) add(l, k, x * q.ms.length); }
  const [k, x] = top(v)[0]; return x < .1 * n ? 'работают не в полную силу' : k === 'full' ? 'стоят с полным выходом: дальше не берут' : k === 'dark' ? 'стоят без тока, топлива или руды' : 'ждут входа' + (top(l).length ? ': ' + ru(top(l)[0][0]) : '');
}
function verdict(R) {
  const { T, chains, labs, items } = R; if (!T) return 'все вехи взяты.'; const out = [], named = new Set();
  const lasts = chains.map(c => ({ c, s: c.steps[c.steps.length - 1] })); for (const { c, s } of lasts) named.add(s.item);
  const now = lasts.filter(({ s }) => !(s.kind === 'gap' && s.kept)), kept = lasts.filter(x => !now.includes(x));
  if (now.length) out.push(`До вехи ${T.tech} не хватает: ${now.map(({ c }) => ru(c.item)).join(', ')}`, 'Делать: ' + [...new Set(now.map(({ s }) => (DO[s.kind] || (() => ru(s.item)))(s) + (s.want && s.kind !== 'gap' && s.total !== undefined ? ` (есть ${num(s.total)} из ${num(s.want)} в минуту)` : '')))].join('; '));
  else if (!kept.length) out.push(`Веху ${T.tech} держат сами лаборатории: пакетов им хватает`);
  if (kept.length) out.push(`Делают сколько нужно, но до лабораторий доносит бот: ${kept.map(({ c }) => ru(c.item)).join(', ')}`);
  if (R.foreign.length) out.push('Сломано: ' + R.foreign.map(q => `на полосе к «${q.links[0].name}» стоит ${ru(q.item)}`).join('; '));
  const next = items.filter(r => r.holds < T.rate * .95 && !named.has(r.item)); if (next.length) out.push(`Следом не хватит машин: ${next.slice(0, 4).map(r => `${ru(r.item)} (${num(r.holds)} из ${num(T.rate)} пакетов в минуту)`).join(', ')}`);
  if (T.deeds.length) out.push('Условие: ' + T.deeds.map(tellDeed).join('; '));
  const stop = labs.w.findIndex(v => v < .05), cut = R.open.filter(o => o.link.product === 'lab' && o.n > o.of / 2).map(o => ru(o.item)); if (stop >= 0) out.push(`Без бота лаборатории встают на ${stop + 1}-й минуте${cut.length ? ': ' + cut.join(' и ') + ' к ним носит только он' : ''}`);
  const some = R.open.filter(o => o.link.product === 'lab' && o.n <= o.of / 2 && o.n >= .1 * o.of); if (some.length) out.push(some.map(o => `без ленты с ${ru(o.item).replace(/ые пакеты/, 'ыми пакетами').replace(/ие пакеты/, 'ими пакетами')} стоят ${o.n} из ${o.of} лабораторий`).join(', ').replace(/^б/, 'Б'));
  return out.join('. ') + '.';
}
const tellClog = q => `ЗАСОР: ${ru(q.item)} стоит на полосе, где её никто не берёт: из ${q.ms.length} машин вдоль неё без сырья ${q.hungry.length} (${names(q.links)})${q.joints.length ? `; попадает на стыке (${num(q.joints[0][0].x)}; ${num(q.joints[0][0].y)}) → (${num(q.joints[0][1].x)}; ${num(q.joints[0][1].y)})` : ''}`;
function report(R, all) {
  const { T, items, chains, labs, ore } = R, out = [], say = t => out.push(t), open = R.open.filter(p => all || p.n >= .05 * p.of);
  say('ИТОГ  ' + verdict(R)); say('');
  if (T) { say(`ВЕХА  ${T.tech}, минута ${num(R.minute)}: осталось ${T.left.length} исслед., ${Object.entries(T.packs).map(([k, v]) => ru(k) + ' ' + num(v)).join(', ')}`);
    say(`ТЕМП  нужно ${num(T.rate)} пакетов в минуту (${T.by}), это ${num(T.minutes)} мин; если пакеты есть, ${labs.n} лабораториям хватит ${num(T.seconds / 60 / Math.max(1, labs.n))} мин`); }
  say(`БЕЗ БОТА  лаборатории по минутам: ${labs.w.map(pc).join(' → ')} (замер: база работает сама ${labs.w.length} мин после минуты ${num(R.minute)}; доли ниже за это время)`);
  say(''); say('ЧТО ДЕРЖИТ (от лабораторий вверх до первого звена, которому самому всего хватает)');
  if (!chains.length) say('  лабораториям хватает всего');
  for (const c of chains) { say(`  ${ru(c.item)}: ${c.share === null ? 'нужны вехе' : `лабораториям не хватает ${pc(c.share)} времени (база одна, без бота)`}`); c.steps.forEach((s, i) => say('    ' + '  '.repeat(i) + '← ' + tellStep(s))); }
  for (const q of R.foreign) { say(''); say(tellClog(q)); }
  say(''); say('НОСИТ БОТ (входы на пути к вехе, куда не ведёт ни лента, ни труба)');
  for (const p of open.slice(0, all ? 99 : 8)) say(`  ${ru(p.item)} → ${ru(p.to)}, ${p.n} из ${p.of} машин: запаса на ${num(p.minutes)} мин полной работы (${num(p.chest)} шт.)${p.makers.length ? '; источник: ' + names(p.makers) : '; не делает никто'}`);
  if (!open.length) say('  ничего'); else if (!all && open.length > 8) say(`  и ещё ${open.length - 8}`); if (R.open.length > open.length) say(`  и ещё ${R.open.length - open.length}, где без подвода меньше 5 % машин (--all)`);
  say(''); say(`СЛОИ, пакетов в минуту: нужно ${T ? num(T.rate) : '–'}   выдержит   даёт${all ? '   | штук в минуту: нужно, могут, делают, без бота' : ''}`);
  const rows = items; for (const r of all ? rows : rows.slice(0, 8)) say(`  ${ru(r.item).padEnd(34)} ${num(r.holds).padStart(6)} ${num(r.gives).padStart(6)}   ${all ? `| ${[r.need, r.can, r.now, r.after].map(num).join(', ')}  ` : ''}${r.can < .02 ? 'не делает никто' : r.can < r.need * .95 ? 'мало машин' : r.now < r.need * .8 ? 'машин хватает, ' + idleWhy(R, r.item) : ''}`);
  if (!all && rows.length > 8) say(`  остальные ${rows.length - 8} выдержат больше`);
  const P = R.power; say(''); say(`ТОК, МВт: берут ${num(P.now)}, стоит ${num(P.has)}, на полной работе всех машин взяли бы ${num(P.full)}${P.full > P.has ? ' (больше, чем стоит)' : ''}`);
  const uneven = R.A.filter(q => q.ms.length >= 4 && q.product !== 'lab' && q.busy && q.idle >= q.ms.length / 4 && (all || outputsNeeded(q, R.need) && (q.short + q.dark > q.full))); if (uneven.length || R.never.length || R.nowhere.length || R.nets.some(n => n.extent > 300)) { say(''); say('БЛОКИ');
    for (const q of uneven) say(`  ${q.name}: ${q.busy} из ${q.ms.length} работают всё время, ${q.idle} стоят: ${{ full: 'полон выход', short: 'ждут входа' + (top(q.lacks).length ? ' (' + ru(top(q.lacks)[0][0]) + ')' : ''), dark: 'нет тока, топлива или руды' }[['full', 'short', 'dark'].sort((a, b) => q[b] - q[a])[0]]}`);
    if (R.never.length) say(`  не дали ни одного продукта: ${R.never.map(q => q.name + ' (' + q.ms.length + ')').join(', ')}`);
    if (R.nowhere.length) say(`  полон выход, а вехе не нужны и никому не отдают: ${R.nowhere.map(q => q.name + ' (' + q.ms.length + ')').join(', ')}`);
    for (const n of R.nets.filter(n => n.extent > 300)) say(`  сеть труб на ${Math.round(n.extent)} клеток из 320 возможных`); }
  if (all) { say(''); say('ПАКЕТЫ  сделано / съели лаборатории / на лентах / в сундуках / у бота / в лабораториях'); for (const p of R.places) say(`  ${ru(p.item).padEnd(18)} ${[p.made, p.used, p.belts, p.chest, p.bot, p.labs].map(num).join(' / ')}`); }
  const soon = ore.filter(q => q.minutes < 120); if (soon.length) { say(''); for (const q of soon) say(`РУДА  ${q.link.name}: на ${num(q.minutes)} мин`); }
  say(''); say('ОТСЮДА НЕ ВИДНО  ' + BLIND);
  if (all) { say(''); say('ЗВЕНЬЯ'); for (const q of R.A) say(`  ${q.name} (${q.ms.length}) ${MODE[q.mode]}: работа ${pc(q.work)}, выход ${pc(q.full)}, вход ${pc(q.short)}${top(q.lacks).length ? ' (' + top(q.lacks).slice(0, 2).map(x => ru(x[0])).join(', ') + ')' : ''} | ${Object.entries(q.ports || {}).map(([i, p]) => ru(i) + ' ← ' + (Object.keys(p.how).some(h => h === 'hand' || h === 'chest') ? 'бот ' : '') + [...p.from].map(x => x.name).join('+')).join('; ')}`); }
  return out.join('\n');
}

/* the same reading as plain data (the form: tools/flow-graph.js) */
function takesNow(R, S, q, i) { if (q.product === 'lab') return ((S.state.minutes[1].used[i] || 0) - (S.state.minutes[0].used[i] || 0)) * q.ms.length / R.labs.n; const k = Object.keys(q.can)[0]; return q.ms.reduce((a, m) => a + eat(m, i), 0) * (q.can[k] ? (q.does[k] || 0) / q.can[k] : 0); }
function flowGraph(R, S, source) {
  const { T, A } = R; if (!T) return null; const r = v => +v.toFixed(3), seen = {}, id = new Map(A.map(q => { const k = (q.drill ? 'drill:' : '') + (q.product || 'idle:' + q.ms[0].n); seen[k] = (seen[k] || 0) + 1; return [q, k + '#' + seen[k]]; }));
  const edges = [], nodes = A.map(q => { const takes = {};
    for (const [i, p] of Object.entries(q.ports)) { const ways = {}; for (const m of q.ms) { if (!takesItem(m, i, T)) continue; const h = R.G.port(m, i).how, w = ways[h] = ways[h] || { n: 0, hungry: 0, short: 0 }; w.n++; if (m.k && m.k[i]) w.hungry++; w.short += (m.k && m.k[i] || 0) / (sum(m.s) || 1); } for (const w of vals(ways)) w.short = r(w.short / w.n);
      takes[i] = { most: r(q.product === 'lab' ? (T.want[i] || 0) * q.ms.length / R.labs.n : q.ms.reduce((a, m) => a + eat(m, i), 0)), ways };
      const all = sum(Object.values(ways).map(w => w.n)) || 1, v = takesNow(R, S, q, i), self = Object.keys(ways).filter(h => !CARRIED.has(h)), hand = Object.keys(ways).filter(h => CARRIED.has(h));
      for (const [hs, from] of [[self, [...p.from]], [hand, A.filter(x => i in x.can)]]) if (hs.length) { const part = sum(hs.map(h => ways[h].n)) / all, t = sum(from.map(x => x.does[i] || 0)), way = hs.sort((a, b) => ways[b].n - ways[a].n)[0]; for (const x of from) if (id.has(x)) edges.push({ item: i, from: id.get(x), to: id.get(q), way, now: r(t ? v * part * (x.does[i] || 0) / t : 0) }); } }
    const why = {}; for (const [k, v] of Object.entries(q.st)) if (DARK.has(k)) why[k] = r(v); const gives = q.product === 'lab' ? { lab: { can: 0, now: 0 } } : Object.fromEntries(Object.keys(q.can).map(k => [k, { can: r(q.can[k]), now: r(q.does[k] || 0) }]));
    return { id: id.get(q), machine: q.ms[0].n, count: q.ms.length, busy: q.busy, idle: q.idle, gives, takes, state: { work: r(q.work), full: r(q.full), short: r(q.short), dark: r(q.dark) }, why, box: q.box }; });
  const items = {}; for (const q of R.items) items[q.item] = { need: r(q.need), can: r(q.can), now: r(q.now), stock: Math.round(stockOf(S, q.item) + S.bots.reduce((a, b) => a + (b.has && b.has[q.item] || 0), 0)), fluid: isFluid(q.item), locked: locked(S, q.item), of: partsOf(q.item) };
  return { format: 'flow-graph', version: 1, source, minute: R.minute, goal: { id: T.tech, sink: 'lab', rate: T.rate, rate_from: T.by, step: milestones().indexOf(T.tech), deeds: T.deeds, want: T.want, left: Object.fromEntries(Object.entries(T.packs).map(([k, v]) => [k, Math.round(v)])) }, items, nodes, edges, faults: R.foreign.map(q => ({ kind: 'foreign', item: q.item, nodes: q.links.map(x => id.get(x)).filter(Boolean), at: q.joints.map(j => [j[1].x, j[1].y]) })) };
}
const partsOf = i => { const q = N.recipes[MAKES[i]]; if (!q || i === 'crude-oil') return {}; const made = q.results[i] || q.fluid_out[i]; return Object.fromEntries([...Object.entries(q.ingredients), ...Object.entries(q.fluid_in)].filter(([k]) => k !== 'water').map(([k, v]) => [k, +(v / made).toFixed(4)])); };
const takesItem = (m, i, T) => takes(m, Object.keys(T.packs)).includes(i);
/* the page: tools/flow-page.html with the bases (minutes) and, if there is one, the record of the game */
function forPage(R, S) {
  const { T, A, G } = R, id = new Map(A.map((q, i) => [q, i])), clog = new Set(R.foreign.flatMap(q => q.hot)), need = R.need, edges = [], held = [], chain = new Set();
  const can = {}; for (const r of R.items) can[r.item] = r.can;
  const links = A.map(q => { const main = Object.keys(q.can).filter(k => need[k]), eatsOf = i => q.ms.reduce((a, m) => a + eat(m, i), 0), ore = R.ore.find(o => o.link === q), chests = Object.entries(q.ports).filter(([, p]) => p.how.chest).map(([i, p]) => [...p.chests].reduce((a, c) => a + (c.has && c.has[i] || 0), 0) / Math.max(.01, eatsOf(i)));
    return { name: q.name, n: q.ms.length, box: q.box.map(v => +v.toFixed(1)), work: +q.work.toFixed(3), full: +q.full.toFixed(3), short: +q.short.toFixed(3), dark: +q.dark.toFixed(3), busy: q.busy, idle: q.idle, lacks: top(q.lacks).slice(0, 2).map(x => ru(x[0])).join(', '), margin: main.length ? +Math.min(...main.map(k => can[k] / need[k])).toFixed(3) : null,
      minutes: ore ? +ore.minutes.toFixed(1) : chests.length ? +Math.min(...chests).toFixed(1) : null, hand: Object.values(q.ports).some(p => p.how.hand || p.how.chest),
      ports: Object.entries(q.ports).map(([i, p]) => `${ru(i)}: ${Object.entries(p.how).map(([h, n]) => HOW[h] + (n < q.ms.length ? ` (${n} из ${q.ms.length})` : '')).join(', ')}${p.from.size ? ' ← ' + names([...p.from]) : ''}`) }; });
  for (const q of A) for (const [i, p] of Object.entries(q.ports)) { for (const f of p.from) if (f !== q) edges.push({ from: id.get(f), to: id.get(q), hand: false, label: ru(i) }); if (p.how.hand || p.how.chest) for (const f of A.filter(x => i in x.can).slice(0, 2)) if (f !== q) edges.push({ from: id.get(f), to: id.get(q), hand: true, label: ru(i) }); }
  const chains = R.chains.map(c => { let to = null, tos = []; return { title: ru(c.item) + (c.share === null ? ': нужны вехе' : ': лабораториям не хватает ' + pc(c.share) + ' времени'), steps: c.steps.map(s => { const at = s.at ? id.get(s.at) : to, mk = (s.makers || []).map(q => id.get(q)).filter(x => x !== undefined); if (at != null) chain.add(at); mk.forEach(x => chain.add(x)); if (at != null) if (!mk.includes(at)) for (const m of mk.slice(0, 3)) held.push({ from: m, to: tos.find(t => edges.some(e => e.from === m && e.to === t)) ?? at, hand: s.kind === 'gap', label: ru(s.item) }); if (mk.length) [to, tos] = [mk[0], mk]; return { text: tellStep(s), hand: s.kind === 'gap', link: mk.length ? mk[0] : at != null ? at : -1 }; }) }; });
  // a port in numbers: what comes in now against what the machines could take
  A.forEach((q, i) => { links[i].ports = Object.entries(q.ports).map(([k, p]) => { const most = q.product === 'lab' ? (T.want[k] || 0) : q.ms.reduce((a, m) => a + eat(m, k), 0), h = Object.entries(p.how), open = (p.how.hand || 0) + (p.how.none || 0); return { item: ru(k), most, now: q.product === 'lab' ? most * q.work : most * q.work, how: h.map(([x, n]) => HOW[x] + (n < q.ms.length ? ` (${n} из ${q.ms.length})` : '')).join(', '), from: names([...p.from]), open: open > q.ms.length / 2 ? 2 : p.how.chest ? 1 : 0 }; }); });
  const lane = b => { const l = vals(b.l).map(sum), f = vals(b.f).map(sum), i = l[0] >= l[1] ? 0 : 1, most = (kindFor(b.n).speed || .03125) * 240 * (S.W.flowTicks || 1200) / 60; return clog.has(b) ? 'clog' : !l[i] ? 'empty' : l[i] >= 3 || isUnderFull(b, l[i]) ? f[i] >= .8 * most ? 'flow' : f[i] ? 'creep' : 'stand' : 'thin'; };
  const isUnderFull = () => false, stateOf = m => { const n = sum(m.s) || 1, v = { work: (m.s.working || 0) / n, full: 0, dark: 0, short: 0 }; for (const [k, x] of Object.entries(m.s)) if (k !== 'working') v[FULL.has(k) ? 'full' : DARK.has(k) ? 'dark' : 'short'] += x / n; return v.work >= .5 ? 'work' : top(v).filter(x => x[0] !== 'work')[0][0]; };
  const ore = {}; for (const [k, n] of S.W.ore || []) (ore[n] = ore[n] || []).push(...k.split(',').map(Number));
  const box = A.filter(q => q.ms.length >= 4 && !q.drill).map(q => q.box), text = report(R).split('\n'), cut = h => { const i = text.findIndex(t => t.startsWith(h)); if (i < 0) return []; const out = []; for (let j = i + 1; j < text.length && text[j].startsWith('  '); j++) out.push(text[j].trim()); return out; };
  const V = require('./why-room.js'), room = V.grow(V.analyse(S.W)).flatMap(g => [...g.ends.map((e, i) => [e, i, 0]), ...g.sides.map((e, i) => [e, i, 1])].filter(([e]) => e.d >= 9).map(([e, i, side]) => { const across = g.box[2] - g.box[0] >= g.box[3] - g.box[1] ? side : 1 - side, b = [g.box[0], g.box[1], g.box[2] + 1, g.box[3] + 1]; if (i) { b[across] = g.box[across + 2] + 1 + (e.at - 0); b[across + 2] = b[across] + e.d; } else { b[across + 2] = g.box[across] - e.at; b[across] = b[across + 2] - e.d; } return { box: b, d: e.d, name: g.kind, n: g.n, side, more: !e.by }; }));
  return { minute: R.minute, room, said: verdict(R), blind: BLIND, all: [0, 1, 2, 3].map(i => (i < 2 ? Math.min : Math.max)(...A.map(q => q.box[i]))), whole: [0, 1, 2, 3].map(i => (i < 2 ? Math.min : Math.max)(...box.map(b => b[i]))), goal: T ? { tech: T.tech, text: text.find(t => t.startsWith('ВЕХА')).split(': ').slice(1).join(': ') + '. ' + text.find(t => t.startsWith('ТЕМП')).replace(/^ТЕМП +/, '') + '.' } : { tech: 'все вехи взяты', text: '' }, links, chain: [...chain, ...R.foreign.flatMap(q => q.links.filter(l => l.ms.length > 3).map(l => id.get(l)))], held, edges, chains,
    clogs: R.foreign.map(q => ({ text: tellClog(q), link: id.get(q.links[0]) })), joints: R.foreign.flatMap(q => q.joints.slice(0, 2).map(j => [j[1].x, j[1].y, ru(q.item)])), labs: R.labs, open: R.open.map(o => ({ what: ru(o.item) + ' → ' + ru(o.to), n: o.n, of: o.of, minutes: o.minutes === Infinity ? null : o.minutes })), rate: T ? T.rate : 0, power: R.power, items: R.items.map(r => ({ name: ru(r.item), holds: r.holds, gives: r.gives, need: r.need, can: r.can, now: r.now })), blocks: cut('БЛОКИ'),
    ms: A.flatMap((q, i) => q.ms.map(m => { const [w, h] = dims(m.n, m.d); return [m.x, m.y, w, h, i, stateOf(m), m.p === 0 ? 1 : 0]; })), belts: S.list.filter(carries).map(b => [b.x, b.y, b.d, lane(b)]), ore, bot: R.bot ? [R.bot.x, R.bot.y] : null };
}
/* the least share of a dump's buildings that the record has put on the same tile by that minute: the record may be of another game */
function sameGame(shots, record) {
  const log = fs.readFileSync(record, 'utf8').split('\n').filter(t => t.includes('"k":"build"') || t.includes('"k":"removed"')).map(t => JSON.parse(t)), cell = (x, y) => Math.floor(x) + ',' + Math.floor(y);
  return Math.min(...shots.map(q => { const on = new Map(); for (const r of log) { if (r.t > q.S.minute * 3600) break; if (r.p) r.k === 'build' ? on.set(cell(...r.p), r.n) : on.delete(cell(...r.p)); } return q.S.list.filter(m => on.get(cell(m.x, m.y)) === m.n).length / q.S.list.length; }));
}
const milestoneMinutes = () => vals(parse('milestones.lua')).map(m => [m.tech, m.minute]);
function page(shots, record, title) {
  const W = shots[shots.length - 1].S.W, water = []; for (const [k, n] of W.barred || []) if (n === 'water') water.push(...k.split(',').map(Number));
  let run = null; if (record) { const r = require('./read-run.js').read(record), G = { build: ['build'], carry: ['packs', 'feed'], fuel: ['fuel'], make: ['collect', 'craft', 'mine'], wait: ['research', 'order'] };
    run = { file: path.basename(path.dirname(path.resolve(record))) + '/' + path.basename(record), same: sameGame(shots, record), end: r.end, legs: r.legs.map(q => ({ name: q.name, from: q.from, to: q.to, alone: q.alone, walk: q.walk, t: Object.fromEntries(Object.entries(G).map(([k, v]) => [k, v.reduce((a, x) => a + (q.time[x] || 0), 0)])) })), replay: Object.fromEntries(milestoneMinutes()), alarms: require('./read-run.js').report(r).split('ТРЕВОГИ\n')[1].split('\n').map(t => t.trim()).filter(t => t !== 'нет') }; }
  return fs.readFileSync(path.join(__dirname, 'flow-page.html'), 'utf8').replace('/*DATA*/null', () => JSON.stringify({ title, water, run, shots: shots.map(q => forPage(q.R, q.S)) }).replace(/<\//g, '<\\/'));
}
module.exports = { tellDeed, flowGraph, load, graph, split, read, report, forPage, page, rates, takes, ru, N, isFluid, outputs, productOf, goal, demand, cause, tellStep, BUSY };
/* small bases with one known fault each */
function selftest() {
  const kinds = JSON.parse(fs.readFileSync(path.join(__dirname, 'layout-kinds.json'))), E = 4, S_ = 8, W_ = 12;
  // x, y are centres; an inserter's d points to what it takes from
  const base = (ents, o = {}) => { const spans = ents.map(e => ({ from: 0, to: Infinity, by: 'hand', recipes: [], known: true, d: 0, ...e })), W = L.use({ base: 'test', kinds, ore: null, logged: false, spans, end: 100, flowTicks: 1200 });
    return { W, list: at(W, 99), bots: [{ x: 0, y: 0, has: o.bot || {} }], minute: 100, state: { step: 60, researched: Object.keys(N.technologies).filter(t => t !== 'logistics-2' && !needsTech(t, 'logistics-2')), mw: [0], minutes: [{ made: {}, used: {} }, { made: o.made || {}, used: {} }] } }; };
  const needsTech = (t, x, seen = new Set()) => (N.technologies[t].prerequisites || []).some(p => p === x || !seen.has(p) && (seen.add(p), needsTech(p, x, seen)));
  const belt = (x0, x1, y, i, flows) => { const out = []; for (let x = x0; x <= x1; x++) out.push({ n: 'transport-belt', x: x + .5, y: y + .5, d: E, l: [i ? { [i]: 4 } : {}, {}], f: [flows && i ? { [i]: 20 } : {}, {}] }); return out; };
  const lab = (x, y, short) => ({ n: 'lab', x, y, s: short.length ? { missing_science_packs: 60 } : { working: 60 }, w: [short.length ? 0 : 60], k: Object.fromEntries(short.map(k => [k, 60])) });
  const maker = (x, y, r, s, k) => ({ n: 'assembling-machine-1', x, y, r, s, w: [s.working || 0], k, p: 5 }), R_ = 'automation-science-pack', G_ = 'logistic-science-pack';
  const from = (x, y, d) => ({ n: 'inserter', x: x + .5, y: y + .5, d });
  const last = (S, item) => { const c = read(S, { goal: 'logistics-2', rate: 10 }).chains.find(q => q.item === item); return c && c.steps[c.steps.length - 1].kind; };
  const ways = (left, right) => [maker(1.5, 1.5, R_, left, right), from(3, 1, W_), ...belt(4, 9, 1, R_), from(10, 1, W_), lab(12.5, 1.5, [R_])], tests = [];
  tests.push(['the makers work all the time: machines', last(base(ways({ working: 60 })), R_), 'machines']);
  tests.push(['the makers stand with full output beside a belt: delivery', last(base(ways({ full_output: 60 })), R_), 'delivery']);
  tests.push(['no power at the makers: supply', last(base(ways({ no_power: 60 })), R_), 'supply']);
  tests.push(['nothing leads from the maker, its chest is full: gap', last(base([maker(1.5, 1.5, R_, { full_output: 60 }), lab(12.5, 1.5, [R_])]), R_), 'gap']);
  tests.push(['the bot keeps up, the maker is slow: machines behind the gap', last(base([maker(1.5, 1.5, R_, { working: 60 }), lab(12.5, 1.5, [R_])]), R_), 'machines']);
  tests.push(['nobody makes green packs: nobody', last(base([lab(12.5, 1.5, [G_])]), G_), 'nobody']);
  tests.push(['a maker short of what nobody makes: nobody', last(base(ways({ item_ingredient_shortage: 60 }, { 'iron-gear-wheel': 60 })), R_), 'nobody']);
  // steel furnaces at an iron belt whose end holds copper that comes in from the side
  const steel = (x, ok) => ({ n: 'stone-furnace', x: x + 1, y: 4, r: 'steel-plate', s: ok ? { working: 60 } : { no_ingredients: 60 }, w: [ok ? 60 : 0], k: ok ? undefined : { 'iron-plate': 60 } });
  const clog = copper => base([...belt(0, 5, 1, 'iron-plate', true), ...belt(6, 11, 1, copper ? 'copper-plate' : 'iron-plate', !copper), { n: 'transport-belt', x: 1.5, y: .5, d: S_, l: [{ 'copper-plate': 4 }, {}], f: [{}, {}] }, from(4, 2, 0), steel(4, true), from(8, 2, 0), steel(8, !copper), from(10, 2, 0), steel(10, !copper), lab(30.5, 1.5, [])]);
  const F = read(clog(true), { goal: 'logistics-2', rate: 10 }).foreign, F0 = read(clog(false), { goal: 'logistics-2', rate: 10 }).foreign;
  tests.push(['copper at the end of an iron belt: two furnaces', F.length === 1 && F[0].item + ' ' + F[0].hungry.length, 'copper-plate 2']);
  tests.push(['  and where it comes in', F[0] && F[0].joints.length === 1 && F[0].joints[0][0].x + ',' + F[0].joints[0][0].y, '1.5,0.5']);
  tests.push(['iron all the way: no clog', F0.length, 0]);
  tests.push(['need by the recipes: 10 red packs take 20 iron, 10 copper', (d => d['iron-plate'] + ' ' + d['copper-plate'])(demand({ [R_]: 10 })), '20 10']);
  // the graph alone gives the same answers
  const FG = require('./flow-graph.js'), told = ents => { const S = base(ents), g = flowGraph(read(S, { goal: 'logistics-2', rate: 10 }), S, 'test'), c = FG.holds(JSON.parse(JSON.stringify(g))).find(q => q.item === R_), bad = FG.check(g); return bad.length ? bad.join('; ') : c && c.steps[c.steps.length - 1].kind; };
  tests.push(['graph: the makers work all the time', told(ways({ working: 60 })), 'machines']);
  tests.push(['graph: the makers stand full beside a belt', told(ways({ full_output: 60 })), 'delivery']);
  tests.push(['graph: no power at the makers', told(ways({ no_power: 60 })), 'supply']);
  tests.push(['graph: nothing leads from the maker', told([maker(1.5, 1.5, R_, { full_output: 60 }), lab(12.5, 1.5, [R_])]), 'gap']);
  { const S = base([lab(12.5, 1.5, [R_])]); S.state.researched = ['steam-power', 'electronics', 'automation-science-pack']; const o = { goal: 'automation', rate: 10 }, R = read(S, o); tests.push(['no machine is open yet: by hand', R.chains[0].steps[0].kind + ' ' + FG.holds(flowGraph(R, S, 'test'))[0].steps[0].kind, 'locked locked']); }
  { const S = base([lab(12.5, 1.5, [R_])]); const R = read(S, { goal: 'production-science-pack', rate: 10 }), i = 'production-science-pack'; tests.push(['a recipe not researched is no hand work', locked({ state: { researched: ['automation'] } }, i) + ' ' + locked({ state: { researched: ['automation', i] } }, i) + '.', 'research .']); }
  { const S = base([lab(12.5, 1.5, [])]); S.state.researched = S.state.researched.filter(t => t !== 'oil-processing' && t !== 'plastics'); const R = read(S, { goal: 'plastics', rate: 10 }); tests.push(['oil-processing is opened by a deed, not by packs', R.T.deeds.map(d => d.tech + ' ' + d.item).join(), 'oil-processing crude-oil']); }
  tests.push(['graph: a maker short of what nobody makes', told(ways({ item_ingredient_shortage: 60 }, { 'iron-gear-wheel': 60 })), 'nobody']);
  // before and after: the same base; half its machines; what was carried goes by belt; more machines of what there is enough of
  { const S = base(ways({ working: 60 })), g = flowGraph(read(S, { goal: 'logistics-2', rate: 10 }), S, 'test'), as = f => { const q = JSON.parse(JSON.stringify(g)); f(q); return q; }, can = k => as(q => { q.items[R_].can *= k; for (const n of q.nodes) if (n.gives[R_]) n.gives[R_].can *= k; }), v = (a, b) => FG.diff(a, b).verdict;
    const poor = can(5 / g.items[R_].can), hand = as(q => { for (const n of q.nodes) if (n.takes[R_]) n.takes[R_].ways = { hand: Object.values(n.takes[R_].ways)[0] }; }), late = as(q => { q.goal.left[R_] += 2.5 * q.goal.rate; }), later = as(q => { q.goal.left[R_] += 4 * q.goal.rate; });
    tests.push(['compare: a base with itself', v(g, g), 'same'], ['compare: too few machines now', v(g, poor), 'worse'], ['compare: and the other way round', v(poor, g), 'better'], ['compare: a belt where the bot carried', v(hand, g), 'better'], ['compare: what the bot carries is counted', FG.diff(g, hand).items.some(q => q.b.loads > q.a.loads), true], ['compare: under 3 minutes of packs is noise', v(g, late), 'same'], ['compare: over 3 minutes is not', v(g, later), 'worse']); }
  let bad = 0; for (const [t, got, want] of tests) { const ok = got === want; if (!ok) bad++; console.log((ok ? 'ok    ' : 'WRONG ') + t + (ok ? '' : `: ${got}, not ${want}`)); }
  process.exitCode = bad ? 1 : 0;
}
/* flow-graph's diff in words */
function compare(a, b) {
  const d = require('./flow-graph.js').diff(a, b), pk = v => num(v) + ' в минуту', KIND = { nobody: 'блока нет', locked: 'только руками', research: 'не исследовано', gap: 'носит бот', delivery: 'доставка', supply: 'ток, топливо или руда', machines: 'мало машин', waits: 'ждёт' };
  const out = [], end = e => `${ru(e.item)} (${KIND[e.kind]}${e.kept ? ', успевает' : ''})`, HEAD = { same: 'РАЗНИЦЫ НЕТ', better: 'БАЗА СИЛЬНЕЕ', worse: 'БАЗА СЛАБЕЕ', mixed: 'НЕОДНОЗНАЧНО: что-то сильнее, что-то слабее' };
  out.push(`ИТОГ  ${HEAD[d.verdict]}`, `СНИМКИ  ${a.source} (минута ${num(d.minute.a)}, веха ${d.goal.a}) → ${b.source} (минута ${num(d.minute.b)}, веха ${d.goal.b}); мерка: ${pk(d.rate)}`);
  if (d.notes.includes('minutes')) out.push('ОСТОРОЖНО  минуты разные: часть разницы — просто рост базы, а не изменение');
  if (d.notes.includes('goals')) out.push(`ОСТОРОЖНО  вехи разные: обе базы меряются вехой ${d.goal.b}`); if (d.notes.includes('rates')) out.push('ОСТОРОЖНО  у вехи сменился темп: обе базы меряются новым');
  for (const n of d.notes.filter(n => n.startsWith('unsound'))) out.push(`ОШИБКА  данные снимка «${n.endsWith('a') ? 'до' : 'после'}» не сходятся, сравнению не верить`);
  if (d.weak.a) out.push(`СЛАБОЕ ЗВЕНО  ${ru(d.weak.a.item)}, хватает на ${pk(d.weak.a.hold)} → ${ru(d.weak.b.item)}, ${pk(d.weak.b.hold)}`);
  out.push(`ДЕРЖИТ  ${d.ends.stay.length ? 'как было: ' + d.ends.stay.map(end).join(', ') : ''}${d.ends.gone.length ? `${d.ends.stay.length ? '; ' : ''}ушло: ` + d.ends.gone.map(end).join(', ') : ''}${d.ends.came.length ? `${d.ends.stay.length || d.ends.gone.length ? '; ' : ''}появилось: ` + d.ends.came.map(end).join(', ') : ''}`);
  const tell = { goal: s => `веха ${s.a} → ${s.b}`, weakest: null, labs: s => `лаборатории работают ${pc(s.a)} → ${pc(s.b)}`, left: s => `осталось пакетов ${num(s.a)} → ${num(s.b)}`, hold: s => `${ru(s.item)}: машин хватает на ${num(s.a)} → ${pk(s.b)}`, carried: s => `${ru(s.item)}: носит бот ${pc(s.a)} → ${pc(s.b)} мест`, dark: s => `${ru(s.item)}: стоят без тока, топлива или руды ${pc(s.a)} → ${pc(s.b)}`, fault: s => { const [x, y] = s.fault.split(' > '); return `${s.by > 0 ? 'ушёл' : 'появился'} засор: ${ru(x)} на полосе к «${y.split('+').map(ru).join(', ')}»`; } };
  for (const [by, word] of [[1, 'СИЛЬНЕЕ'], [-1, 'СЛАБЕЕ']]) { const q = d.signs.filter(s => s.by === by && tell[s.what]); if (q.length) out.push(`${word}\n` + q.map(s => '  ' + tell[s.what](s)).join('\n')); }
  const loads = d.items.filter(q => q.a.loads !== q.b.loads); if (loads.length) out.push('НОСИТ БОТ, машин (круг длиннее или короче; хватает ли его, скажет tools/read-run.js)\n' + loads.map(q => `  ${ru(q.item)}: ${q.a.loads} → ${q.b.loads}`).join('\n'));
  const quiet = d.items.filter(q => q.changed.some(c => ['work', 'full', 'short'].includes(c))); if (quiet.length) out.push('РАБОТА МАШИН (само по себе не лучше и не хуже)\n' + quiet.map(q => `  ${ru(q.item)}: ` + [['work', 'работают'], ['full', 'полный выход'], ['short', 'ждут входа']].filter(([k]) => q.changed.includes(k)).map(([k, w]) => `${w} ${pc(q.a.state[k])} → ${pc(q.b.state[k])}`).join(', ')).join('\n'));
  out.push('ПОМНИТЬ  решает минута вехи в игре; снимок говорит только о базе в этот момент без бота'); return out.join('\n');
}
if (require.main === module) {
  if (process.argv.includes('--selftest')) { selftest(); return; }
  const a = process.argv.slice(2), opt = k => { const i = a.indexOf('--' + k); return i < 0 ? undefined : a[i + 1]; };
  if (opt('compare')) { const [x, y] = opt('compare').split(',').map(n => { const S = load(n); return flowGraph(read(S, { goal: opt('goal'), rate: Number(opt('rate')) || undefined }), S, n); }); if (!x || !y) { console.log('--compare <до>,<после>: нужны два снимка с невзятой вехой'); process.exit(1); } console.log(compare(x, y)); return; }
  if (!opt('base')) { console.log('node tools/read-base.js --base <name>[,<name>...] [--goal <technology>] [--rate <n>] [--all] [--graph <out.json>] [--page <out.html> [--run <record.jsonl>] [--title <text>]]'); process.exit(1); }
  const shots = opt('base').split(',').map(b => { const S = load(b); return { S, R: read(S, { goal: opt('goal'), rate: Number(opt('rate')) || undefined }) }; });
  if (opt('graph')) { const out = shots.map((q, i) => flowGraph(q.R, q.S, opt('base').split(',')[i])).filter(Boolean); fs.writeFileSync(opt('graph'), JSON.stringify(out.length === 1 ? out[0] : out)); console.log(opt('graph') + ', ' + Math.round(fs.statSync(opt('graph')).size / 1024) + ' KB'); }
  else if (opt('page')) { fs.writeFileSync(opt('page'), page(shots, opt('run'), opt('title') || 'База')); console.log(opt('page') + ', ' + Math.round(fs.statSync(opt('page')).size / 1024) + ' KB'); }
  else console.log(shots.map(q => report(q.R, a.includes('--all'))).join('\n\n'));
}
