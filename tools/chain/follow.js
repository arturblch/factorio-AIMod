'use strict';
/*
  The chain model following a speedrun's actions (plan 2.16, stage c): the
  bot does what the player did (demos.js), in the player's order, instead of
  what the strategy decides, and at each of its decisions the state is
  written down with what the strategy would have done there - the data a
  decision rule is learnt from.

   - steps: the player's actions up to o.until minutes (robots' builds and
     what the model has no word for left out) in the model's words: place
     (each unit [method, item] of a series, one model build each; a
     half-lane - electric drills with a furnace line of their ore, in one
     series or two - as lane units, 15 drills and 24 furnaces each), craft
     (by hand, the recipe's item), mine (the rocks for stone, trees for wood,
     ore by hand) and remove (the units the player picked up, from the
     largest group standing). Research follows the speedrun's queue on its
     own (the roadmap), servicing is the model's.
   - order: when the bot is free the first of the next LOOK steps that can
     start now does (the player's order unless the model lacks what one
     takes); a step that can't start for DROP minutes of model time is
     dropped and counted - the world differs there.
   - a decision: the first unit of a step. Written: the model's time and the
     player's, the step, the state (stage, stock of plates and stone, the
     bot's servicing share, power, the craft queue) and what the strategy
     (Strategy.decide on the same world, its action not taken) would do and
     the deficits it sees, with the step's place among them.

  follow(world, steps, o) returns the decide function S.run takes and a
  record {decisions, done, dropped, skipped}.
*/
const D = require('./data');
const S = require('./sim');
const Strategy = require('./strategy');

const TICKS = 60;
const LOOK = 4;     // steps ahead the bot may take one from, when the next can't start
const DROP = 5;     // minutes of model time a step may wait before it is dropped
const LANE_DRILLS = 15, LANE_FURNACES = 24;
const LINE_TIME = 3;  // minutes between the drills and the furnace line of one half-lane (demos.js)
const ROCKS = /rock/;
const TREES = /tree|trunk/;
const ORE_OF = {'iron-plate': 'iron-ore', 'copper-plate': 'copper-ore', 'stone-brick': 'stone'};

// the model's item for a game recipe (most share the name)
const byRecipe = {};
for (const item in D.RECIPES) byRecipe[D.RECIPES[item].name] = item;
const itemOf = r => byRecipe[r] || (D.RECIPES[r] ? r : null);

// the model's unit for a demos.js unit, or null (water pumps come with the
// station; what the model doesn't make)
function modelUnit(method, item) {
  if (method === 'water-pump') return null;
  if (method === 'steam') return {method: 'steam', item: 'power'};
  if (method === 'lab') return {method: 'lab', item: 'research'};
  if (!D.METHODS[method]) return null;
  if (method === 'assembler' || method === 'chem-plant' || method === 'refinery') {
    const i = itemOf(item);
    return i ? {method, item: i} : null;
  }
  if (item === '?' ) return null;
  return {method, item};
}

/*
  The player's actions as the model's steps. A half-lane: the furnace line
  marked `lane` by demos.js with the electric drills of its ore in the same
  series or in one put down within LINE_TIME minutes before it; the step
  stands where the series that completes it does.
*/
function steps(actions, o = {}) {
  const until = (o.until || 60) * 60 * TICKS;
  const list = [];
  const skipped = {};
  const skip = (why) => { skipped[why] = (skipped[why] || 0) + 1; };
  const player = actions.filter(a => a.t < until && a.by !== 'robot');
  // half-lanes first: the drills they take leave their series
  const take = new Map();  // action -> {ore: drills taken}
  for (const a of player) {
    if (a.type !== 'place' || !a.lane) continue;
    const ore = ORE_OF[a.lane];
    const furnaces = a.units.filter(u => /-line$/.test(u[0]) && u[1] === a.lane).reduce((s, u) => s + u[2], 0);
    const lanes = Math.max(1, Math.round(furnaces / LANE_FURNACES));
    let want = lanes * LANE_DRILLS;
    const from = [a, ...player.filter(b => b !== a && b.type === 'place' && b.t <= a.t && a.t - b.t <= LINE_TIME * 60 * TICKS).reverse()];
    for (const b of from) {
      const have = b.units.filter(u => u[0] === 'electric-drill' && u[1] === ore).reduce((s, u) => s + u[2], 0) -
        ((take.get(b) || {})[ore] || 0);
      const n = Math.min(want, Math.max(0, have));
      if (n > 0) { const t = take.get(b) || {}; t[ore] = (t[ore] || 0) + n; take.set(b, t); want -= n; }
      if (want <= 0) break;
    }
    a.lanes = {plate: a.lane, n: lanes, furnaces: Math.min(furnaces, lanes * LANE_FURNACES)};
  }
  for (const a of player) {
    if (a.type === 'place') {
      const units = [];
      const taken = {...(take.get(a) || {})};
      let lineLeft = a.lanes ? a.lanes.furnaces : 0;
      if (a.lanes) units.push({method: 'lane', item: a.lanes.plate, n: a.lanes.n});
      for (const [m, i, c] of a.units) {
        let n = c;
        if (m === 'electric-drill' && taken[i]) { const k = Math.min(n, taken[i]); n -= k; taken[i] -= k; }
        if (a.lanes && /-line$/.test(m) && i === a.lanes.plate && lineLeft > 0) { const k = Math.min(n, lineLeft); n -= k; lineLeft -= k; }
        if (n <= 0) continue;
        const u = modelUnit(m, i);
        if (!u) { skip('нет у модели: ' + m + ' ' + i); continue; }
        units.push({...u, n});
      }
      if (units.length) list.push({t: a.t, kind: 'place', units});
    } else if (a.type === 'craft') {
      const item = itemOf(a.recipe);
      if (!item || !D.RECIPES[item] || D.RECIPES[item].category !== 'crafting') { skip('крафт: ' + a.recipe); continue; }
      list.push({t: a.t, kind: 'craft', item, n: a.count});
    } else if (a.type === 'mine') {
      const from = Object.keys(a.from);
      const got = a.got;
      let item = null, n = 0;
      if (from.some(f => ROCKS.test(f))) { item = (got.stone || 0) >= (got.coal || 0) ? 'stone' : 'coal'; n = got[item] || 0; }
      else if (from.some(f => TREES.test(f))) { item = 'wood'; n = got.wood || 0; }
      else for (const i in got) if (D.HAND_MINE[i] && got[i] > n) { item = i; n = got[i]; }
      if (!item || n <= 0) { skip('добыча: ' + JSON.stringify(got)); continue; }
      list.push({t: a.t, kind: 'mine', item, n});
    } else if (a.type === 'remove') {
      const units = [];
      for (const [m, i, c] of a.units || []) {
        const u = modelUnit(m, i);
        if (u) units.push({...u, n: c});
      }
      if (units.length) list.push({t: a.t, kind: 'remove', units});
    }
  }
  return {list, skipped};
}

// the model's action for the next unit of a step now, or {wait: why}
function actionFor(world, step) {
  if (step.kind === 'craft') {
    if (!world.unlocked.has(D.RECIPES[step.item].name)) return {wait: 'закрыто'};
    const plan = S.craftPlan(world, {[step.item]: step.n}, true);
    return plan.fail ? {wait: 'нет ' + plan.fail} : {action: {type: 'craft', item: step.item, n: step.n, plan, why: 'журнал'}};
  }
  if (step.kind === 'mine') return {action: {type: 'mine', item: step.item, n: step.n, why: 'журнал'}};
  if (step.kind === 'remove') {
    // a unit the model has none of standing is left out
    while (step.units.length) {
      const u = step.units[0];
      const group = Object.values(world.units).filter(g => g.method === u.method && g.item === u.item && g.count > 0)
        .sort((a, b) => b.count - a.count)[0];
      if (group) {
        return {index: 0, action: {type: 'remove', key: S.unitKey(group.method, group.item, group.loc),
          n: Math.min(u.n, group.count), why: 'журнал'}};
      }
      step.units.shift();
    }
    return {gone: true};
  }
  // the first unit of the series that can go down now (the player put a
  // drill and its furnace down in turns: the furnace mustn't wait for the
  // second drill's plates)
  let wait = null;
  for (let index = 0; index < step.units.length; index++) {
    const u = step.units[index];
    if (!S.methodUsable(u.method, u.item, i => world.unlocked.has(i))) { wait = wait || 'закрыто'; continue; }
    const where = S.placement(world, u.method, u.item);
    if (!where) { wait = wait || 'нет места'; continue; }
    const cost = {...D.METHODS[u.method].cost};
    for (const item in where.extra) cost[item] = (cost[item] || 0) + where.extra[item];
    const plan = S.buildPlan(world, cost);
    if (plan.fail) { wait = wait || 'нет ' + plan.fail; continue; }
    return {index, action: {type: 'place', method: u.method, item: u.item, loc: where.loc, extra: where.extra, plan,
      why: 'журнал'}};
  }
  return {wait};
}

// a step done one unit further (place: one build; remove: the units taken)
function advance(step, r) {
  if (step.kind === 'craft' || step.kind === 'mine') return true;
  const u = step.units[r.index];
  u.n -= step.kind === 'remove' ? r.action.n : 1;
  if (u.n <= 0) step.units.splice(r.index, 1);
  return step.units.length === 0;
}

const name = a => !a ? 'ничего' : a.type === 'place' ? 'place ' + a.method + ' ' + a.item :
  a.type === 'craft' || a.type === 'mine' ? a.type + ' ' + a.item :
  a.type === 'remove' ? 'remove ' + a.key.split('@')[0].replace(':', ' ') : a.type;
// what an action is after: the building a build puts down, the item a craft
// makes (a craft of drills and a drill's build want the same), mining an item
const intent = Strategy.intent;
const stepName = s => s.kind === 'place' || s.kind === 'remove' ? s.kind + ' ' + s.units[0].method + ' ' + s.units[0].item :
  s.kind + ' ' + s.item;

const KEPT = ['iron-plate', 'copper-plate', 'stone', 'coal', 'wood', 'iron-gear-wheel', 'electronic-circuit', 'steel-plate'];

function follow(world, list, o = {}) {
  const queue = list.map(s => ({...s, label: stepName(s), units: s.units && s.units.map(u => ({...u}))}));
  const record = {decisions: [], done: 0, dropped: [], total: queue.length, waits: {}, bound: {craft: 0, body: 0}};
  let lastPlace = null;  // the build started last: did its crafts or its walk and placing take the time
  function state(world) {
    const stock = {};
    for (const i of KEPT) if (world.stock[i]) stock[i] = Math.round(world.stock[i]);
    return {stock, service: +world.service.toFixed(3), power: {mw: +world.power.mw.toFixed(2),
      capacity: +world.power.capacity.toFixed(2)}, queue: Math.round(S.queueLeft(world)),
      research: world.research ? world.research.tech : null};
  }
  return {record, decide(world) {
    if (lastPlace && lastPlace.action.seconds !== undefined) {
      const {action, crafts} = lastPlace;
      record.bound[action.seconds - crafts < 1e-6 ? 'craft' : 'body'] += action.seconds;
      lastPlace = null;
    }
    record.walked = world.walked || 0;
    if (queue.length === 0) { world.stop = true; return {type: 'wait', seconds: 5}; }
    // what the strategy would do here (its action is not taken, nor its plates kept from the assemblers)
    let own = null;
    // every rule's proposal with its features (Strategy.rank: nothing is done or kept)
    let ranked = null;
    const pick = () => {
      if (own) return own;
      ranked = Strategy.rank(world, Strategy.OWN_WEIGHTS);
      own = ranked.list[ranked.best].action;
      world.stop = false;
      return own;
    };
    const round = f => { const o = {}; for (const k in f) o[k] = +f[k].toFixed(3); return o; };
    // a step locked by research the model hasn't done yet waits for it
    // without holding the next ones up (the model's research is behind the player's)
    for (let k = 0, looked = 0; k < queue.length && looked < LOOK; k++) {
      const step = queue[k];
      const first = step.started === undefined;
      const r = actionFor(world, step);
      if (r.gone) { queue.splice(k, 1); record.dropped.push({t: world.t, step: step.label, why: 'нечего снимать'}); k--; continue; }
      if (r.wait === 'закрыто') { step.why = r.wait; continue; }
      looked++;
      if (r.wait) {
        step.waiting = step.waiting ?? world.t;
        step.why = r.wait;
        if (world.t - step.waiting > DROP * 60) {
          queue.splice(k, 1);
          record.dropped.push({t: world.t, demoT: step.t / TICKS, step: step.label, why: r.wait});
          k--;
        }
        continue;
      }
      if (first) {
        const a = pick();
        const plan = world.plan;
        const deficits = (plan ? plan.deficits : []).slice(0, 12).map(d => {
          const e = d.item === 'power' ? plan.power : d.item === 'research' ? plan.labs : plan.entries[d.item];
          return {method: d.method, item: d.item, add: +(d.add || 0).toFixed(2),
            have: e ? +(e.have || 0).toFixed(2) : null, rate: e ? +(e.rate || 0).toFixed(2) : null};
        });
        const want = r.action.type === 'place' ? r.action.method + ' ' + r.action.item : null;
        record.decisions.push({t: Math.round(world.t), demoT: Math.round(step.t / TICKS), out: k, step: step.label,
          action: name(r.action), own: name(a), ownWhy: a && a.why, same: name(a) === name(r.action), sameIntent: intent(a) === intent(r.action),
          rank: want ? deficits.findIndex(d => d.method + ' ' + d.item === want) : null,
          stage: world.stage ? (world.stage.kind === 'goal' ? 'цель' : world.stage.tech) : null,
          deficits, state: state(world),
          // the candidates (the strategy's best: chosen), the player's action described the same way,
          // and which candidate does what the player did (exact: the same action; match: that one, else
          // the first wanting the same - a craft of drills for a drill's build; -1: none)
          candidates: ranked.list.map(c => ({rule: c.rule, name: name(c.action), intent: intent(c.action),
            features: round(c.features)})),
          chosen: ranked.best,
          player: {name: name(r.action), intent: intent(r.action), features: round(Strategy.features(world, {action: r.action}, ranked.ctx))},
          exact: ranked.list.findIndex(c => name(c.action) === name(r.action)),
          match: (() => {
            const i = ranked.list.findIndex(c => name(c.action) === name(r.action));
            return i >= 0 ? i : ranked.list.findIndex(c => intent(c.action) === intent(r.action));
          })()});
        step.started = world.t;
      }
      if (r.action.type === 'place') lastPlace = {action: r.action, crafts: r.action.plan.craft + S.queueLeft(world)};
      if (advance(step, r)) { queue.splice(k, 1); record.done++; }
      return r.action;
    }
    // nothing can start: what the next step waits for
    const why = queue[0] && queue[0].why || '?';
    record.waits[why] = (record.waits[why] || 0) + 2;
    record.left = queue.map(q => q.label + (q.why ? ' (' + q.why + ')' : ''));
    return {type: 'wait', seconds: 2};
  }};
}

// What a follow run came to: the steps done and dropped, how far the model
// fell behind the player, and how often the strategy chose as the player did.
function summary(record) {
  const lines = [];
  const d = record.decisions;
  lines.push(`шагов ${record.total}: сделано ${record.done}, выброшено ${record.dropped.length}, осталось ` +
    `${record.total - record.done - record.dropped.length}`);
  const why = {};
  for (const x of record.dropped) why[x.why] = (why[x.why] || 0) + 1;
  if (record.dropped.length) lines.push('выброшено: ' + Object.entries(why).map(([k, v]) => k + ' ' + v).join(', '));
  const lag = [];
  for (const m of [5, 10, 20, 30, 45, 60]) {
    const x = d.filter(e => e.demoT <= m * 60).pop();
    if (x) lag.push(`${m} → ${(x.t / 60).toFixed(1)}`);
  }
  lines.push('отставание (минута игрока → минута модели): ' + lag.join(', '));
  if (record.left && record.left.length) {
    const left = {};
    for (const l of record.left) left[l] = (left[l] || 0) + 1;
    lines.push('осталось: ' + Object.entries(left).map(([k, v]) => k + (v > 1 ? ' ×' + v : '')).join(', '));
  }
  const waits = Object.entries(record.waits).sort((a, b) => b[1] - a[1]).slice(0, 6);
  if (waits.length) lines.push('ждал (мин): ' + waits.map(([k, v]) => k + ' ' + (v / 60).toFixed(1)).join(', '));
  const b = record.bound;
  lines.push(`стройка (мин): ждала крафта ${(b.craft / 60).toFixed(1)}, ходьба и установка ${(b.body / 60).toFixed(1)}; всего ходьбы ${((record.walked || 0) / 60).toFixed(1)}`);
  const out = d.filter(e => e.out > 0).length;
  lines.push(`решений ${d.length}, не по порядку игрока ${out}`);
  const kinds = {};
  for (const e of d) {
    const k = e.step.split(' ')[0];
    const s = kinds[k] = kinds[k] || {n: 0, same: 0, intent: 0, inDef: 0, rank: 0, ownKinds: {}, matched: 0, cands: 0};
    if (e.match >= 0) s.matched++;
    if (e.exact >= 0) s.exactIn = (s.exactIn || 0) + 1;
    s.cands += (e.candidates || []).length;
    s.n++;
    if (e.same) s.same++;
    if (e.sameIntent) s.intent++;
    if (e.rank !== null && e.rank >= 0) { s.inDef++; s.rank += e.rank; }
    const ok = e.own.split(' ')[0];
    s.ownKinds[ok] = (s.ownKinds[ok] || 0) + 1;
  }
  for (const [k, s] of Object.entries(kinds)) {
    lines.push(`  ${k}: ${s.n}, стратегия выбрала то же ${(100 * s.same / s.n).toFixed(0)} %, с той же целью ${(100 * s.intent / s.n).toFixed(0)} %, ` +
      `среди ${(s.cands / s.n).toFixed(1)} кандидатов то же ${(100 * (s.exactIn || 0) / s.n).toFixed(0)} %, ` +
      `та же цель ${(100 * s.matched / s.n).toFixed(0)} %` +
      (k === 'place' ? `, звено игрока среди нехваток стратегии ${(100 * s.inDef / s.n).toFixed(0)} %` +
        (s.inDef ? ` (среднее место ${(s.rank / s.inDef + 1).toFixed(1)})` : '') : '') +
      '; стратегия: ' + Object.entries(s.ownKinds).map(([a, b]) => a + ' ' + b).join(', '));
  }
  return lines.join('\n');
}

module.exports = {steps, follow, summary, modelUnit};
