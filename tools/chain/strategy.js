'use strict';
/*
  The strategy of the chain model: sees the whole chain from the start to
  the goal, and each time the bot is free decides what it does next.

   - roadmap(goal): every technology the goal needs - for its recipes, for
     the buildings that make them best, for the packs of those technologies
     - prerequisites first.
   - stages: the technologies of the roadmap not researched yet, then the
     goal. Each stage is a target: a trigger technology - its item made
     within RESEARCH minutes; a pack technology - labs and packs to research
     it within RESEARCH minutes; the goal - its rate. Once the goal is met
     it grows by EXPAND (development doesn't stop).
   - solve(): the chain for the current stage and the next AHEAD ones
     (building ahead: the supply of the next stage stands before it starts,
     a locked item still asks for its ingredients), worked back through the
     recipes with the best method unlocked now, plus what building the
     missing units itself takes (the plates of the drills, over BUILD_WINDOW
     minutes), plus coal for every burner and boiler and power for every
     electric building. Each link: the rate wanted, the capacity standing,
     the units to add.
   - decide(): coal by hand when the burners stand; pick up drills that
     ran dry; hand-craft what is hand-made and running low (packs, a lab);
     pick up burners the base can do without once electric units make the
     item and servicing takes too much of the bot; build the missing unit of
     the link furthest behind (the speedrun phases first with --recipes,
     then power, coal, what building itself takes, then the lowest coverage
     counting the inputs) where the map has room for it; with nothing
     buildable, mine the ore its furnace waits for.
   - search (o.search > 1): the first few builds that can start are each
     run ahead on a copy of the world, the one leaving the most invested wins.
  Nothing is tuned to a map: every number comes from the recipes, the
  targets and the bot's time.
*/
const D = require('./data');
const S = require('./sim');

const DEFAULTS = {
  researchMinutes: 5,   // a technology should take this long in the labs
  ahead: 1,             // stages built ahead
  buildWindow: 10,      // minutes to build the missing units in
  handLimit: 4,         // bot seconds a minute above which an item goes to an assembler
  handBatch: 2,         // minutes of demand a hand-craft makes
  replaceLoad: 0.4,     // share of the bot's time servicing above which burners are replaced
  powerHeadroom: 0.85,  // load of the steam engines aimed at
  expand: 1.5,          // the goal grows by this once met
  laneShare: 0.5,       // a half-lane once a plate lacks this share of one (0: none)
  maxLabs: 64,          // labs a research is sized for at most (the speedruns end with 59-64)
  recipes: null,        // build orders of the speedruns to follow (D.RECIPE_SETS)
  search: 1,            // builds tried ahead at each choice (1: the plain rule)
  horizon: 5,           // minutes each is run ahead
  rolloutDt: 2,         // seconds a step when running ahead
  robots: 0,            // construction robots to keep (0: none, the bot builds everything itself)
  fill: 0,              // 1: spare time builds towards the base the whole roadmap wants (decide 6b)
};

// The model's own strategy (no build order, o.recipes): spare time to the
// plate economy and 8 stages built ahead - rocket, 120 min, maps 1-4,
// invested 840 -> 3368 a minute (player speedrun), 797 -> 2797 (bot).
// A build order is the player's whole plan: there DEFAULTS stand, as the
// world was fitted with them (with fill, Derek's fit up to minute 30 went
// 0.10 -> 0.16).
const OWN = {
  fill: 1,
  ahead: 8,
};

const all = () => true;
// what is mined, not made: ores, crude oil, water
const RESOURCES = new Set([...D.ORES, 'crude-oil', 'water']);

// {item = rate} of `goals` ([{item, rate}])
function goalRates(goals) {
  const rates = {};
  for (const g of goals) rates[g.item] = (rates[g.item] || 0) + g.rate;
  return rates;
}

// Every technology `goals` ([{item, rate}]) need, made the best way known
// (the upgrades included), prerequisites first; with no goals every
// technology there is (the goal "research everything"). `preferred`: an
// order to follow where the prerequisites allow (a speedrun's research
// order, D.RECIPE_SETS); the rest in the order of D.TECHS.
// Technologies the model can't research: a trigger that mines what its
// map hasn't (uranium ore), and every technology after one.
function unreachable() {
  const bad = new Set();
  for (const name in D.TECHS) {
    const t = D.TECHS[name];
    if (t.trigger && t.trigger.mine && !t.trigger.mine.some(r => D.MAP.patches[r])) bad.add(name);
  }
  let size = -1;
  while (size !== bad.size) {
    size = bad.size;
    for (const name in D.TECHS) if (D.TECHS[name].prerequisites.some(p => bad.has(p))) bad.add(name);
  }
  return bad;
}

function roadmap(goals, preferred, extra = []) {
  const out = unreachable();
  const techs = goals.length === 0 ? new Set(Object.keys(D.TECHS).filter(t => !out.has(t))) : needed(goals);
  // tools of the bot itself (construction robots): researched like the goal's own
  for (const tech of extra) closure(tech, techs);
  const order = [];
  const placed = new Set();
  const place = (tech) => {
    if (placed.has(tech) || !techs.has(tech)) return;
    placed.add(tech);
    D.TECHS[tech].prerequisites.forEach(place);
    order.push(tech);
  };
  (preferred || []).forEach(place);
  let rest = Object.keys(D.TECHS);
  if (goals.length === 0) {
    // everything: production first - what the rocket takes, in its order -,
    // then the rest by science tier and cost (in the game's order weapons
    // came before automation, and the bot hand-crafted for hours)
    roadmap([{item: 'rocket-part', rate: 5}], preferred).forEach(place);
    const tier = (t) => Object.keys(D.TECHS[t].packs || {}).length;
    rest = rest.slice().sort((a, b) => tier(a) - tier(b) ||
      (D.TECHS[a].count || 0) * (D.TECHS[a].time || 0) - (D.TECHS[b].count || 0) * (D.TECHS[b].time || 0));
  }
  rest.forEach(place);
  return order;
}

// `tech` and every technology before it
function closure(tech, into = new Set()) {
  if (!into.has(tech)) { into.add(tech); D.TECHS[tech].prerequisites.forEach(p => closure(p, into)); }
  return into;
}

/*
  The technologies `goals` need, in two passes: the least - every link
  made by the cheapest building that can (a stone furnace, an assembling
  machine 1, basic oil processing for petroleum alone) -, which says what
  science packs the goals take anyway; then the best buildings whose
  technologies take no other packs (an electric drill, a steel furnace,
  assembling machine 2 for the engine; not assembling machine 3, which
  takes production packs). Upgrades are worth their research only within
  the science the goal needs.
*/
function needed(goals) {
  const least = techsFor(goals, {minimal: true});
  const packs = new Set();
  for (const t of least) for (const p in D.TECHS[t].packs || {}) packs.add(p);
  const within = (tech) => [...closure(tech)].every(x => Object.keys(D.TECHS[x].packs || {}).every(p => packs.has(p)));
  const methodOk = (id) => {
    const m = D.METHODS[id];
    const tech = m.building && S.techFor(m.building);
    return !tech || within(tech);
  };
  return techsFor(goals, {methodOk});
}

function techsFor(goals, how) {
  const o = {...DEFAULTS, all: true, ...how};
  const recipes = new Set();
  const plan = solve(null, {rates: goalRates(goals), labs: {}}, o);
  const addMethod = (id) => {
    const m = D.METHODS[id];
    if (m.building) recipes.add(m.building);
    for (const r of m.needs || []) recipes.add(r);
    for (const item in m.cost || {}) recipes.add(item);
  };
  // the building a recipe of another category than hand-crafting needs
  const machineFor = (recipe) => {
    if (recipe.category === 'crafting') return null;
    const list = recipe.category === 'smelting' ? ['stone-furnace'] : D.PREFER.craft.filter(m => m !== 'hand');
    return pick(list, recipe.main || recipe.name, all, o);
  };
  for (const e of Object.values(plan.entries)) {
    if (D.RECIPES[e.item]) recipes.add(e.item);
    if (e.method && e.method !== 'hand') addMethod(e.method);
  }
  if (plan.power.rate > 0) addMethod('steam');
  const techs = new Set();
  let size = -1;
  while (size !== recipes.size + techs.size) {
    size = recipes.size + techs.size;
    for (const r of [...recipes]) {
      const visit = (tech) => {
        if (!tech || techs.has(tech)) return;
        techs.add(tech);
        const t = D.TECHS[tech];
        t.prerequisites.forEach(visit);
        if (t.packs) { addMethod('lab'); addMethod('steam'); for (const p in t.packs) recipes.add(p); }
        if (t.trigger && t.trigger.item) recipes.add(t.trigger.item);
        if (t.trigger && t.trigger.mine && t.trigger.mine.includes('crude-oil')) addMethod('pumpjack');
      };
      visit(S.techFor(r));
      const recipe = D.RECIPES[r];
      if (!recipe) continue;
      const machine = machineFor(recipe);
      if (machine) addMethod(machine);
      for (const ing in recipe.ingredients) {
        if (ing === 'crude-oil') addMethod('pumpjack');
        else if (ing === 'water') addMethod('water-pump');
        // petroleum alone: basic oil processing at the least
        else if (ing === 'petroleum-gas' && o.minimal) recipes.add('basic-oil-processing');
        else if (D.RECIPES[ing]) recipes.add(ing);
      }
    }
  }
  return techs;
}

// The first of `list` (method ids) that can make `item`: reversed - the
// cheapest first - with o.minimal, only those o.methodOk allows.
function pick(list, item, has, o) {
  const ordered = (o.minimal ? [...list].reverse() : list).filter(m => !o.methodOk || o.methodOk(m));
  return firstUsable(ordered, item, has);
}

// The stages still ahead of `world`: [{kind, tech?, rates, labs}].
function stages(world) {
  const o = world.options;
  const list = [];
  for (const tech of world.roadmap) {
    if (world.researched.has(tech)) continue;
    const t = D.TECHS[tech];
    if (t.trigger && t.trigger.item) {
      list.push({kind: 'trigger', tech, rates: {[t.trigger.item]: t.trigger.count / o.researchMinutes}, labs: {}});
    } else if (t.trigger) {
      // mine an entity: a pumpjack on crude oil, say
      list.push({kind: 'trigger', tech, rates: {[t.trigger.mine[0]]: 60}, labs: {}});
    } else {
      // within researchMinutes, but with no more than o.maxLabs labs (the
      // rocket silo's 1000 units of 60 s would take 200 labs in 5 minutes)
      const units = t.count / Math.max(o.researchMinutes, t.count * t.time / 60 / o.maxLabs);
      const rates = {};
      for (const pack in t.packs) rates[pack] = t.packs[pack] * units;
      list.push({kind: 'research', tech, rates, labs: {[tech]: units}});
    }
  }
  if (world.goals.length > 0) list.push({kind: 'goal', rates: goalRates(world.goals), labs: {}});
  return list;
}

// The stages' targets together: the larger rate of each item (the same
// capacity serves one stage after the other).
function merge(list) {
  const spec = {rates: {}, labs: {}, who: {}};
  const label = {research: 'research', trigger: 'триггер', goal: 'goal'};
  for (const stage of list) {
    for (const item in stage.rates) {
      if (stage.rates[item] > (spec.rates[item] || 0)) spec.who[item] = label[stage.kind];
      spec.rates[item] = Math.max(spec.rates[item] || 0, stage.rates[item]);
    }
    for (const tech in stage.labs) spec.labs[tech] = Math.max(spec.labs[tech] || 0, stage.labs[tech]);
  }
  return spec;
}

function firstUsable(list, item, has) {
  return list.find(id => S.methodUsable(id, item, has)) || null;
}

/*
  The chain for `spec` ({rates: {item = a minute}, labs: {tech = units a
  minute}}) from `world` as it stands (null: from nothing, everything
  unlocked when o.all). {entries: {item = entry}, labs, power, deficits,
  handSeconds}; an entry: {item, rate, why, method, unitRate, have, add,
  groups, blocked, handSeconds}. The cost of the missing units is fed back
  as demand twice, so the plates for building are in the chain too.
*/
function solve(world, spec, o) {
  const has = o.all ? all : r => world.unlocked.has(r);
  let budget = {};
  let plan;
  for (let pass = 0; pass < 3; pass++) {
    plan = expand(world, spec, budget, has, o);
    budget = {};
    // the bot builds them no faster than it places them: a big plan's
    // plates are wanted over the minutes it takes, not over buildWindow
    let seconds = 0;
    for (const d of plan.deficits) {
      seconds += d.add * (D.MAP.baseWalk * 2 / D.MAP.walkSpeed +
        D.PLAYERS[o.player || 'bot'].placeSeconds * Object.values(d.cost).reduce((a, b) => a + b, 0));
    }
    const window = Math.max(o.buildWindow, seconds / 60);
    for (const d of plan.deficits) {
      for (const item in d.cost) budget[item] = (budget[item] || 0) + d.cost[item] * d.add / window;
    }
  }
  return plan;
}

function expand(world, spec, budget, has, o) {
  // what robots are still to build stands already, as far as the plan goes
  const units = world ? [...Object.values(world.units).filter(u => u.count > 0), ...S.pendingUnits(world)] : [];
  const replacing = world && !o.all && world.service > o.replaceLoad;
  // rates wanted, why, and who takes them (Helmod's flows: a group of
  // buildings by its product, 'research', 'goal', 'триггер', 'bot' for
  // building, 'power' and the burner groups for coal)
  const rates = {}, why = {}, takers = {};
  const want = (item, rate, reason, who) => {
    if (!(rate > 0)) return;
    rates[item] = (rates[item] || 0) + rate;
    (why[item] = why[item] || new Set()).add(reason);
    const t = takers[item] = takers[item] || {};
    t[who] = (t[who] || 0) + rate;
  };
  for (const item in spec.rates) want(item, spec.rates[item], 'target', (spec.who || {})[item] || 'goal');
  for (const item in budget) want(item, budget[item], 'build', 'bot');

  // what stands: capacity a minute of every unit making `item`; burners
  // count only while servicing them leaves the bot time enough, or no
  // method without service can make the item yet
  const standing = (item, better) => {
    let rate = 0;
    const groups = [];
    for (const u of units) {
      if (u.item !== item) continue;
      groups.push(u);
      if (replacing && better && S.isServiced(world, u)) continue;
      rate += u.count * S.unitRate(u.method, item);
    }
    return {rate, groups};
  };

  const entries = {};
  const done = new Set();
  const nextItem = () => {
    let best = null;
    for (const item in rates) {
      if (done.has(item) || item === 'coal') continue;
      if (best === null || S.depth(item) > S.depth(best)) best = item;
    }
    return best;
  };
  const entryFor = (item, rate) => {
    const e = {item, rate, why: [...(why[item] || [])], method: null, have: 0, add: 0, groups: [], handSeconds: 0};
    if (item === 'wood') {
      e.method = 'hand';
      e.handSeconds = rate / D.HAND_MINE.wood;
      return e;
    }
    if (RESOURCES.has(item)) {
      e.method = pick(D.PREFER.mine, item, has, o);
      if (!e.method) e.blocked = S.techFor(D.PREFER.mine.map(m => D.METHODS[m]).find(m => (m.resources || D.ORES).includes(item)).building);
    } else if (!D.RECIPES[item]) {
      e.blocked = 'нет рецепта';
      return e;
    } else {
      const recipe = D.RECIPES[item];
      if (!has(recipe.name)) {
        e.blocked = S.techFor(item);
      } else if (recipe.category === 'smelting') {
        // a half-lane for a large shortfall, else a furnace
        const short = rate - standing(item, true).rate;
        const lane = o.laneShare > 0 && !o.minimal && (!o.methodOk || o.methodOk('lane')) && S.methodUsable('lane', item, has) && short >= o.laneShare * D.METHODS.lane.rate;
        e.method = lane ? 'lane' : pick(D.PREFER.smelt.filter(m => m !== 'lane'), item, has, o);
      } else {
        const assembler = pick(D.PREFER.craft.filter(m => m !== 'hand'), item, has, o);
        const own = standing(item, !!assembler);
        const handSeconds = Math.max(0, rate - own.rate) / recipe.results * recipe.time;
        const automated = own.groups.some(u => D.METHODS[u.method].kind === 'craft');
        if (assembler && (recipe.category !== 'crafting' || handSeconds >= o.handLimit || automated)) {
          e.method = assembler;
        } else if (recipe.category === 'crafting') {
          e.method = 'hand';
          e.handSeconds = handSeconds;
        } else {
          // the building that makes this category is locked yet
          const maker = D.PREFER.craft.map(m => D.METHODS[m]).find(m => m.building && m.categories.includes(recipe.category));
          e.blocked = maker ? S.techFor(maker.building) : 'нет машины';
        }
      }
      // ingredients even of a locked item: its supply is built ahead; what
      // lanes smelt where it is mined takes no ore from the stock
      let crafts = rate / recipe.results;
      if (S.laneOre(item)) {
        let lanes = 0, others = 0;
        for (const u of units) {
          if (u.item !== item) continue;
          if (u.method === 'lane') lanes += u.count * S.unitRate('lane', item);
          else others += u.count * S.unitRate(u.method, item);
        }
        const rest = Math.max(0, rate - lanes);
        crafts = (e.method === 'lane' ? Math.min(rest, others) : rest) / recipe.results;
      }
      for (const ing in recipe.ingredients) {
        want(ing, crafts * recipe.ingredients[ing], e.method === 'hand' ? 'hand' : 'consumer', item);
      }
    }
    const better = e.method && !D.METHODS[e.method].serviced;
    const own = standing(item, better);
    e.have = own.rate;
    e.groups = own.groups;
    e.takers = {...(takers[item] || {})};
    if (e.method && e.method !== 'hand') {
      e.unitRate = S.unitRate(e.method, item);
      e.exact = rate / e.unitRate;  // machines, not rounded (Helmod's count)
      e.add = Math.max(0, Math.ceil((rate - e.have) / e.unitRate - 1e-6));
    } else if (e.method === 'hand') {
      e.handSeconds = Math.max(0, rate - e.have) / D.RECIPES[item].results * D.RECIPES[item].time;
    }
    return e;
  };
  /*
    The oil products, together: what petroleum gas, light and heavy oil are
    wanted (their takers are all deeper, so all known by now) becomes the
    crafts of advanced oil processing and of cracking (heavy to light,
    light to petroleum) that make all three with the least crude oil, or
    basic oil processing (petroleum gas only) before it is researched.
    Entries of these recipes are groups like any other; the oil products'
    own entries only show the demand.
  */
  const oilBlock = () => {
    const [H, L, P] = D.OIL.map(i => rates[i] || 0);
    for (const item of D.OIL) {
      done.add(item);
      if (rates[item] > 0) entries[item] = {item, rate: rates[item], why: [...(why[item] || [])], method: null, have: 0,
        add: 0, groups: [], takers: {...(takers[item] || {})}, block: true};
    }
    if (H + L + P <= 0) return;
    if (has('advanced-oil-processing') && !(o.minimal && L + H <= 0)) {
      const y = D.RECIPES['advanced-oil-processing'].products;
      const crackH = has('heavy-oil-cracking'), crackL = has('light-oil-cracking');
      const hc = D.RECIPES['heavy-oil-cracking'], lc = D.RECIPES['light-oil-cracking'];
      const hRatio = hc.products['light-oil'] / hc.ingredients['heavy-oil'];
      const lRatio = lc.products['petroleum-gas'] / lc.ingredients['light-oil'];
      const ok = (r) => {
        const hs = y['heavy-oil'] * r - H;
        if (hs < -1e-9) return false;
        const ls = y['light-oil'] * r + (crackH ? hs * hRatio : 0) - L;
        if (ls < -1e-9) return false;
        return y['petroleum-gas'] * r + (crackL ? ls * lRatio : 0) >= P - 1e-9;
      };
      let lo = 0, hi = 1;
      while (!ok(hi) && hi < 1e7) hi *= 2;
      for (let i = 0; i < 50; i++) { const mid = (lo + hi) / 2; if (ok(mid)) hi = mid; else lo = mid; }
      const r = hi;
      // crack only what the products wanted need
      const lightIn = crackL ? Math.max(0, (P - y['petroleum-gas'] * r) / lRatio) : 0;
      const heavyIn = crackH ? Math.max(0, (L + lightIn - y['light-oil'] * r) / hRatio) : 0;
      want('advanced-oil-processing', r, 'consumer', 'oil');
      if (heavyIn > 0) want('heavy-oil-cracking', heavyIn * hRatio, 'consumer', 'oil');
      if (lightIn > 0) want('light-oil-cracking', lightIn * lRatio, 'consumer', 'oil');
    } else {
      if (P > 0) want('basic-oil-processing', P, 'consumer', 'oil');
      for (const item of ['heavy-oil', 'light-oil']) {
        if (entries[item]) entries[item].blocked = S.techFor('advanced-oil-processing');
      }
    }
  };
  for (let item = nextItem(); item !== null; item = nextItem()) {
    if (D.OIL.includes(item)) { oilBlock(); continue; }
    done.add(item);
    entries[item] = entryFor(item, rates[item]);
  }

  // labs
  let labsNeeded = 0;
  for (const tech in spec.labs) {
    labsNeeded = Math.max(labsNeeded, spec.labs[tech] * D.TECHS[tech].time / 60 / D.METHODS.lab.speed);
  }
  const labs = {item: 'research', rate: labsNeeded, method: null, have: 0, add: 0, groups: [], why: ['target']};
  if (labsNeeded > 0) {
    labs.groups = units.filter(u => u.method === 'lab');
    labs.have = labs.groups.reduce((a, u) => a + u.count, 0);
    if (S.methodUsable('lab', null, has)) {
      labs.method = 'lab';
      labs.add = Math.max(0, Math.ceil(labsNeeded - 1e-6) - labs.have);
    } else {
      labs.blocked = S.techFor('lab');
    }
  }

  // coal for every burner and boiler, power for every electric building:
  // what stands and what is to be added, until it settles
  const power = {item: 'power', rate: 0, method: null, have: 0, add: 0, groups: units.filter(u => u.method === 'steam'), why: []};
  power.have = power.groups.reduce((a, u) => a + u.count, 0) * D.METHODS.steam.mw;
  const coalTakers = {...(takers.coal || {})};  // coal as an ingredient (grenades)
  for (let i = 0; i < 4; i++) {
    let kw = 0, coal = 0;
    const burn = {...coalTakers};
    const burns = (who, n) => { coal += n; burn[who] = (burn[who] || 0) + n; };
    for (const u of units) {
      const m = D.METHODS[u.method];
      if (m.kw) kw += u.count * m.kw;
      if (m.coal && m.kind !== 'power') burns(u.item, u.count * m.coal);
    }
    for (const e of [...Object.values(entries), labs]) {
      const m = e.method && D.METHODS[e.method];
      if (!m || !e.add) continue;
      if (m.kw) kw += e.add * m.kw;
      if (m.coal) burns(e.item, e.add * m.coal);
    }
    power.rate = kw / 1000;
    if (power.rate > 0) {
      power.why = ['consumer'];
      if (S.methodUsable('steam', null, has)) {
        power.method = 'steam';
        power.unitRate = D.METHODS.steam.mw;
        power.add = Math.max(0, Math.ceil(power.rate / o.powerHeadroom / D.METHODS.steam.mw - 1e-6) -
          Math.round(power.have / D.METHODS.steam.mw));
      } else {
        power.blocked = S.techFor('steam-engine');
      }
    }
    burns('power', power.rate / D.METHODS.steam.mw * D.METHODS.steam.coal);
    if (coal + (rates.coal || 0) > 0) {
      const c = rates.coal || 0;
      rates.coal = c + coal;
      why.coal = why.coal || new Set();
      why.coal.add('fuel');
      takers.coal = burn;
      entries.coal = entryFor('coal', rates.coal);
      rates.coal = c;
    }
  }
  labs.exact = labsNeeded;
  power.exact = power.rate / D.METHODS.steam.mw;

  // coverage of a link: what stands over what is wanted, no more than
  // the coverage of its ingredients (furnaces without ore make nothing)
  const effective = {};
  const coverage = (item) => {
    if (effective[item] !== undefined) return effective[item];
    const e = entries[item];
    let c = e && e.rate > 0 ? Math.min(1, e.have / e.rate) : 1;
    const recipe = D.RECIPES[item];
    if (recipe && e && e.method !== 'hand') for (const ing in recipe.ingredients) c = Math.min(c, coverage(ing));
    effective[item] = c;
    return c;
  };
  const deficits = [];
  for (const e of [...Object.values(entries), labs, power]) {
    if (e.add > 0 && e.method) {
      const own = e.rate > 0 ? e.have / e.rate : 1;
      deficits.push({item: e.item, method: e.method, add: e.add, cost: D.METHODS[e.method].cost,
        coverage: entries[e.item] ? coverage(e.item) : own, depth: e.item === 'power' || e.item === 'research' ? 99 : S.depth(e.item),
        why: e.why});
    }
  }
  // links that building itself takes (the plates of drills and furnaces,
  // the gears and circuits in them, their ore) come before the rest: the
  // base grows only as fast as they let the bot build
  const growth = new Set();
  const mark = (item) => {
    if (growth.has(item)) return;
    growth.add(item);
    const recipe = D.RECIPES[item];
    if (recipe) for (const ing in recipe.ingredients) mark(ing);
  };
  for (const e of Object.values(entries)) if (e.why.includes('build')) mark(e.item);
  // power and coal go first only while what stands lacks them (the engines
  // loaded above the headroom, the coal running out); what the plan's
  // future machines will burn is built in turn, like any other link
  const urgentPower = world && !o.all && world.power.capacity * o.powerHeadroom < world.power.mw + 0.5;
  const urgentCoal = world && !o.all && (world.stock.coal || 0) < 100 && (world.rate.coal || 0) < (world.used.coal || 0) * 1.05;
  // the links of building itself go first while a build waits for what
  // they make (world.reserve): plates to build with before more consumers
  const starved = world && !o.all && Object.keys(world.reserve || {}).length > 0;
  const rank = d => d.item === 'power' ? (urgentPower ? 0 : 3) : d.item === 'coal' ? (urgentCoal ? 1 : 3) :
    (growth.has(d.item) && (starved || !world)) ? 2 : 3;
  deficits.sort((a, b) => rank(a) - rank(b) || a.coverage - b.coverage || a.depth - b.depth);
  let handSeconds = 0;
  for (const e of Object.values(entries)) handSeconds += e.handSeconds || 0;
  return {entries, labs, power, deficits, handSeconds};
}

function craftAction(world, item, n, why) {
  const plan = S.craftPlan(world, {[item]: n}, true);
  return plan.fail ? {fail: plan.fail} : {type: 'craft', item, n, plan, why};
}


/*
  The builds that can start now, in the order of the deficits, at most
  `limit` (one a deficit: its method, or a simpler one meanwhile - a stone
  furnace while the furnace line waits for inserters, to be replaced once
  servicing it costs). A deficit that waits for plates keeps them: neither
  the builds after it nor the assembling machines take them meanwhile
  ({reserve}). {found: [action], reserved: Set, reserve: {item = n}, failed: [item]}.
*/
function builds(world, plan, limit, how = {}) {
  // how.reserved: plates already kept for other builds; how.spare: builds of
  // spare time, which take what is there and keep nothing for themselves
  const result = {found: [], reserved: new Set(how.reserved || []), reserve: {}, failed: []};
  // what robots are still to build will draw power too
  const pendingKw = S.pendingUnits(world).reduce((a, u) => a + (D.METHODS[u.method].kw || 0), 0);
  const robots = S.robotsReady(world);
  // the robots have enough to do: the next build waits (by hand it would
  // wait for the same craft queue)
  const robotsBusy = world.robotJobs.length >= D.MAP.robotJobs || S.queueLeft(world) > D.MAP.robotQueue;
  deficits: for (const d of plan.deficits) {
    if (result.found.length >= limit) break;
    const kind = D.METHODS[d.method].kind;
    // a simpler method stands in only to start a link: while none of the
    // preferred kind stands, it waits for what it takes
    // preferred kind stands; and never a burner while burners already take
    // too much of the bot's time
    const started = [...Object.values(world.units), ...S.pendingUnits(world)]
      .some(u => u.method === d.method && u.item === d.item && u.count > 0);
    const dear = world.service > world.options.replaceLoad;
    const methods = [d.method, ...(started || d.phase || d.method === 'lane' ? [] : (D.PREFER[kind] || []).filter(m => m !== d.method && m !== 'hand' && m !== 'lane' &&
      !(dear && D.METHODS[m].serviced) && S.methodUsable(m, d.item, i => world.unlocked.has(i))))];
    for (const method of methods) {
      // an electric building waits for the power to run it (built first)
      const kw = D.METHODS[method].kw;
      if (kw && (world.power.capacity - world.power.mw) * 1000 - pendingKw < kw) break;
      const where = S.placement(world, method, d.item);
      if (!where) continue;  // no patch has room
      // with robots: a blueprint where a roboport stands, else by hand with
      // a roboport for the next ones
      let byRobots = robots && S.covered(world, where.loc);
      if (byRobots && robotsBusy) break deficits;
      let roboport = robots && !byRobots;
      const cost = {...D.METHODS[method].cost};
      for (const item in where.extra) cost[item] = (cost[item] || 0) + where.extra[item];
      let p = S.buildPlan(world, roboport ? {...cost, roboport: 1} : cost);
      // no roboport to be had yet: by hand without it
      if (roboport && p.fail) { roboport = false; p = S.buildPlan(world, cost); }
      // ore to mine by hand: the bot goes itself
      if (byRobots && p.mine > 0) byRobots = false;
      if (p.fail) {
        result.failed.push(p.fail);
        // what a unit makes comes in time; a locked item never does
        if (!how.spare && method === d.method && world.unlocked.has(p.fail) && !result.reserved.has(p.fail)) {
          result.reserved.add(p.fail);
          const rich = {...world, stock: {...world.stock, [p.fail]: 1e9}};
          result.reserve[p.fail] = S.craftPlan(rich, cost).consume[p.fail] || 0;
        }
        continue;
      }
      if (Object.keys(p.consume).some(i => result.reserved.has(i))) continue;
      const e = d.item === 'power' ? plan.power : d.item === 'research' ? plan.labs : plan.entries[d.item];
      const why = d.phase ? 'спидран: ' + d.phase :
        d.item + ': ' + e.have.toFixed(1) + ' из ' + e.rate.toFixed(1) + (d.item === 'power' ? ' МВт' : '/мин') +
          (method !== d.method ? ', пока ' + d.method + ' не собрать' : '');
      result.found.push({type: 'place', method, item: d.item, loc: where.loc, extra: where.extra, plan: p, why,
        phaseKey: d.phaseKey, robots: byRobots, roboport});
      break;
    }
  }
  return result;
}

/*
  Search (o.search > 1): each of the first few builds that can start is
  tried on a copy of the world run o.horizon minutes ahead with the plain
  rule (one build at a time from the deficits); the one that leaves the
  most invested (buildings, packs researched, goals delivered, in plates
  and stone: S.invested) is built. The plain rule's choice wins ties.
*/
function search(world, found, o) {
  let best = 0, bestScore = -Infinity;
  const scores = [];
  for (let i = 0; i < found.length; i++) {
    const copy = S.clone(world);
    copy.rollout = true;
    S.start(copy, structuredClone(found[i]));
    S.run(copy, decide, o.horizon, 0, null, o.rolloutDt);
    const score = S.invested(copy).total;
    scores.push(score);
    if (score > bestScore + 1e-6) { best = i; bestScore = score; }
  }
  if (best !== 0) {
    const name = a => a.method + '→' + a.item;
    S.event(world, 'перебор: ' + name(found[best]) + ' вместо ' + name(found[0]) + ' (вложено через ' + o.horizon +
      ' мин ' + Math.round(scores[best]) + ' против ' + Math.round(scores[0]) + ')');
  }
  return found[best];
}

// The units of the speedrun phases (o.recipes, D.RECIPE_SETS) due now and
// not built yet, as deficits that go before the strategy's own.
function phaseDeficits(world) {
  const set = world.options.recipes && D.RECIPE_SETS[world.options.recipes];
  const result = [];
  for (const phase of set ? set.phases : []) {
    if (phase.after && !world.researched.has(phase.after)) continue;
    // one phase after the other, as in the speedruns: the next once this
    // one stands in full (what can't be built yet doesn't hold it up)
    if (result.length > 0) break;
    for (const u of phase.units) {
      if (!S.methodUsable(u.method, u.item, i => world.unlocked.has(i))) continue;
      // built once, as in the speedruns: what is picked up later stays so
      const key = phase.name + ':' + u.method + ':' + u.item;
      const have = (world.phaseBuilt || {})[key] || 0;
      if (have < u.count) {
        result.push({item: u.item, method: u.method, add: u.count - have, cost: D.METHODS[u.method].cost,
          phase: phase.name, phaseKey: key, share: have / u.count});
      }
    }
  }
  // the set grows evenly: none more than a quarter ahead of the unit
  // furthest behind its count (else the furnaces, stone only, all stand
  // before a drill has the plates); among those, what goes where the bot
  // stands first - a batch a trip, as the speedrunners build -, then the
  // furthest behind (the list order on a tie)
  const lowest = Math.min(...result.map(d => d.share));
  const here = (d) => { const w = S.placement(world, d.method, d.item); return w && w.loc === (world.bot.at || 'base') ? 0 : 1; };
  return result.filter(d => d.share <= lowest + 0.25).sort((a, b) => here(a) - here(b) || a.share - b.share);
}

/*
  Crafting ahead what is sure to be needed (S.setPrecraft): with a
  speedrun's build order, what the units of the phase under way still take,
  those of the two phases after it (the replays: the half-lane's belts and
  furnaces crafted from the 8th minute, before the assemblers it follows
  stood) and those of the phase whose technology the labs research now (locked
  items by their ingredients), less the stock and the queue; hand-crafts of
  them that fit the `seconds` the craft queue would stand idle while the bot
  does something else, in the order of the phases' units. The strategy's own
  plan changes as it goes, so nothing is crafted ahead for it.
*/
const PRECRAFT_FLOOR = 50;  // plates (and stone) of each kind a craft ahead leaves in the stock (0, 25, 100, 200: worse)
function precraftFor(world, seconds) {
  const o = world.options;
  const set = o.recipes && D.RECIPE_SETS[o.recipes];
  if (!set) return [];
  const left = (p, u) => u.count - ((world.phaseBuilt || {})[p.name + ':' + u.method + ':' + u.item] || 0) -
    [...(world.robotJobs || [])].filter(j => j.action.phaseKey === p.name + ':' + u.method + ':' + u.item).length;
  const due = (p) => !p.after || world.researched.has(p.after);
  const current = set.phases.find(p => due(p) && p.units.some(u => left(p, u) > 0 &&
    S.methodUsable(u.method, u.item, i => world.unlocked.has(i))));
  const researching = world.research && world.research.tech;
  const next = set.phases.find(p => p.after && !world.researched.has(p.after) && p.after === researching);
  // and the phase after the one under way, once it may start or its
  // technology is under way (the replays: the station and lab crafted while
  // the last burners went down, the half-lane's belts and furnaces while the
  // assemblers did)
  const i0 = current ? set.phases.indexOf(current) : -1;
  const ahead = i0 >= 0 ? set.phases.slice(i0 + 1, i0 + 3).filter(p => p !== next) : [];
  const order = [], need = {};
  for (const p of [current, next, ...ahead]) {
    if (!p) continue;
    for (const u of p.units) {
      const n = left(p, u);
      if (n <= 0) continue;
      for (const item in D.METHODS[u.method].cost) {
        if (!(item in need)) order.push(item);
        need[item] = (need[item] || 0) + D.METHODS[u.method].cost[item] * n;
      }
    }
  }
  // locked items by their ingredients, two levels down, in their place in the order
  for (let pass = 0; pass < 2; pass++) {
    for (let i = 0; i < order.length; i++) {
      const item = order[i];
      const r = D.RECIPES[item];
      if (!r || world.unlocked.has(r.name) || !(item in need)) continue;
      const lack = need[item] - (world.stock[item] || 0);
      delete need[item];
      if (lack <= 0) continue;
      for (const ing in r.ingredients) {
        if (!(ing in need)) order.splice(i + 1, 0, ing);
        need[ing] = (need[ing] || 0) + r.ingredients[ing] * lack / r.results;
      }
    }
  }
  const queued = (item) => world.queue.filter(q => q.action.item === item).reduce((a, q) => a + q.action.n, 0);
  const crafts = [];
  for (const item of order) {
    if (seconds < 0.5 || !(item in need)) continue;
    const r = D.RECIPES[item];
    if (!r || r.category !== 'crafting' || !world.unlocked.has(r.name)) continue;
    let n = Math.ceil(need[item] - (world.stock[item] || 0) - queued(item) - 1e-9);
    if (n < 1) continue;
    let action = null;
    // the most of it that fits the seconds
    while (n >= 1) {
      action = craftAction(world, item, n, 'заранее');
      const plan = action.plan;
      const ok = !action.fail && plan.mine === 0 && plan.craft <= seconds &&
        Object.keys(plan.consume).every(i => !/-plate$|^stone$/.test(i) || (world.stock[i] || 0) - plan.consume[i] >= PRECRAFT_FLOOR);
      if (ok) break;
      action = null;
      if (n === 1) break;
      n = Math.floor(n / 2);
    }
    if (!action) continue;
    crafts.push(action);
    seconds -= action.plan.craft;
    // the stock it takes, for the next ones
    for (const i in action.plan.consume) world.stock[i] -= action.plan.consume[i];
  }
  // given back: sim.start takes it again as each craft starts
  for (const c of crafts) for (const i in c.plan.consume) world.stock[i] += c.plan.consume[i];
  return crafts;
}
S.setPrecraft(precraftFor);

// What a build order's phase under way and the one after it will have the
// bot mine by hand ({item = n}, beyond the stock): stone, coal, wood - the
// raw cost of their units, crafted from the stock as far as it goes.
function phaseMining(world) {
  const set = world.options.recipes && D.RECIPE_SETS[world.options.recipes];
  const built = world.phaseBuilt || {};
  const need = {};
  let phases = 0;
  for (const p of set.phases) {
    if (phases >= 2) break;
    const left = p.units.filter(u => u.count > (built[p.name + ':' + u.method + ':' + u.item] || 0));
    if (left.length === 0) continue;
    phases++;
    for (const u of left) {
      const n = u.count - (built[p.name + ':' + u.method + ':' + u.item] || 0);
      const cost = {...D.METHODS[u.method].cost};
      // the station's poles to the lake, the first time
      if (D.METHODS[u.method].kind === 'power' && !world.map.lakeConnected) {
        const w = S.placement(world, u.method, u.item);
        for (const i in (w && w.extra) || {}) cost[i] = (cost[i] || 0) + w.extra[i];
      }
      for (const i in cost) need[i] = (need[i] || 0) + cost[i] * n;
    }
  }
  const mine = {};
  for (const item in need) {
    // a locked or uncraftable one says nothing about mining; the rest, as crafted from the stock
    const plan = S.craftPlan(world, {[item]: need[item]});
    if (plan.fail) continue;
    for (const m in plan.mined) if (!/-ore$/.test(m)) mine[m] = (mine[m] || 0) + plan.mined[m] - (plan.leftover[m] || 0);
  }
  return mine;
}

// The pick-up a phase of a speedrun's build order asks for (D.RECIPE_SETS
// phase `remove`: burner drills, as the saves show them gone), while it or
// an earlier phase is under way, or null.
function phaseRemoval(world) {
  const set = world.options.recipes && D.RECIPE_SETS[world.options.recipes];
  if (!set) return null;
  const removed = world.phaseRemoved || {};
  const burners = Object.values(world.units).filter(u => u.method === 'burner-drill' && u.count > 0);
  for (const p of set.phases) {
    if (p.after && !world.researched.has(p.after)) break;
    if (p.remove) {
      const want = p.remove === 'all' ? Infinity : p.remove - (removed[p.name] || 0);
      const group = burners.sort((a, b) => b.count - a.count)[0];
      if (want > 0 && group) {
        return {type: 'remove', key: S.unitKey(group.method, group.item, group.loc), n: Math.min(want, group.count),
          phaseRemove: p.name, why: 'спидран: ' + p.name};
      }
    }
    // the next phase's pick-up waits for this one's buildings
    if (!p.units.every(u => ((world.phaseBuilt || {})[p.name + ':' + u.method + ':' + u.item] || 0) >= u.count)) break;
  }
  return null;
}

function stageName(stage) {
  return !stage ? '' : stage.kind === 'goal' ? 'цель' : stage.tech;
}

/*
  What a build is for, for the record of the sequence (world.builds, by
  sim.finish): the stage under way, or - built ahead - the next one: a
  build the current stage alone wouldn't ask for. A speedrun phase and a
  drill placed again after one ran dry say so.
*/
function attribute(world, action, stage, next, o) {
  action.stageName = stageName(stage);
  if (action.phaseKey) { action.forStage = 'спидран'; return; }
  const solo = world.plan && world.plan.now || solve(world, merge([stage]), o);
  const now = action.item === 'power' ? solo.power.add > 0 : action.item === 'research' ? solo.labs.add > 0 :
    solo.deficits.some(d => d.item === action.item);
  action.forStage = now ? action.stageName : 'заранее: ' + (next ? stageName(next) : 'дальше');
}

/*
  What each rule of the strategy proposes in `world` (see the top of the
  file), in the rules' order: {rule, action, rank (the deficit's place, for
  builds), reserve (the plates kept from the assemblers, once rule 5 has
  set them), attribute (a build to note in world.builds)}. decide() takes
  the first, as the rules always did; choose() scores them all. With
  ctx.all false the generator is stopped at the first and its side effects
  are the old ones (world.reserve set where rule 5 is reached, before its
  search); with ctx.all every rule is worked out, builds of rules 5 and 6b
  for each of the first K deficits that can start, nothing searched, and
  the plates kept go with each proposal instead.
*/
const K = 12;  // builds proposed by rules 5 and 6b with ctx.all
function* proposals(world, ctx) {
  const o = world.options;
  const list = stages(world);
  const stage = list[0];
  if (!stage) {
    // the goal "research everything" is reached: the run is over
    if (!world.stop) S.event(world, 'всё изучено');
    world.stop = true;
    yield {rule: 'end', action: {type: 'wait', seconds: 5}};
    return;
  }
  if (stage.kind === 'goal' && world.goals.every(g => (world.rate[g.item] || 0) >= g.rate * 0.95)) {
    S.event(world, 'цель достигнута: ' + world.goals.map(g => g.item + ' ' + g.rate.toFixed(1)).join(', ') +
      '/мин; дальше ×' + o.expand);
    for (const g of world.goals) g.rate *= o.expand;
  }
  // construction robots, once they can be made: o.robots in the stock
  // within about 5 minutes (they aren't used up, so the demand ends there)
  // within about 5 minutes (they aren't used up, so the demand ends there),
  // and D.MAP.roboportStock roboports in hand for the places still to cover
  const robotsOn = o.robots > 0 && world.unlocked.has('construction-robot');
  const robotsLack = robotsOn ? Math.max(0, o.robots - (world.stock['construction-robot'] || 0)) : 0;
  const roboportsLack = robotsOn ? Math.max(0, D.MAP.roboportStock - (world.stock.roboport || 0)) : 0;
  const withRobots = (spec) => {
    const add = (item, n) => {
      if (n <= 0) return;
      spec.rates[item] = (spec.rates[item] || 0) + n / D.MAP.robotMinutes;
      spec.who[item] = 'bot';
    };
    add('construction-robot', robotsLack);
    add('roboport', roboportsLack);
    return spec;
  };
  const plan = solve(world, withRobots(merge(list.slice(0, 1 + o.ahead))), o);
  // the current stage first: what it lacks itself goes before what is built
  // ahead for the next ones (a big next stage - the rocket's parts - would
  // otherwise keep the bot on boilers and coal for it while the labs wait)
  const now = o.ahead > 0 ? solve(world, withRobots(merge([stage])), o) : plan;
  const first = now.deficits;
  const firstKeys = new Set(first.map(d => d.method + ':' + d.item));
  const phaseDue = phaseDeficits(world);
  plan.deficits = [...phaseDue, ...first, ...plan.deficits.filter(d => !firstKeys.has(d.method + ':' + d.item))];
  // with a build order the phase under way comes first: the stages' own
  // hand-crafts (a lab for its trigger, packs) wait until it stands, as the
  // speedrunners craft the lab and the first packs once the burners stand
  // (the replays: 6-8 min; crafted at 2-3 min they took the plates of 6
  // burner drills in the doubling of the first minutes)
  // (a phase that puts the lab down is the research's own: its packs come with it)
  const phaseFirst = phaseDue.length > 0 && !phaseDue.some(d => d.item === 'research');
  plan.now = now;
  world.plan = plan;
  world.stage = stage;
  world.next = list[1];
  ctx.stage = stage;
  ctx.next = list[1];
  if (!world.rollout) {
    world.stages = world.stages || [];
    const last = world.stages[world.stages.length - 1];
    if (!last || last.name !== stageName(stage)) world.stages.push({name: stageName(stage), t: world.t});
  }

  // 1. coal by hand while the burners stand for want of it
  const burners = Object.values(world.units).some(u => u.count > 0 && D.METHODS[u.method].coal);
  if (burners && (world.stock.coal || 0) < 5 && (world.rate.coal || 0) <= (world.used.coal || 0)) {
    yield {rule: '1', action: {type: 'mine', item: 'coal', n: 10}};
  }

  // 1b. burner drills a speedrun phase picks up (its `remove`), once it is
  // under way: a place's whole group in one trip, the biggest first
  const pick = phaseRemoval(world);
  if (pick) yield {rule: '1b', action: pick};

  // 2. a drill that ran dry: picked up, to stand again where there is ore
  for (const key in world.units) {
    // all that ran dry there, in one trip
    if (world.units[key].dead > 0) {
      yield {rule: '2', action: {type: 'remove', key, dead: true, n: world.units[key].dead}};
      break;
    }
  }

  // 3. hand-crafts running low of what is hand-made for good (a few packs
  // a minute, a lab for its trigger)
  const failed = [];
  // what the craft queue will add, and no more than half a minute of it
  // queued (the builds' crafts go into the same queue)
  const queued = item => world.queue.filter(q => q.action.item === item).reduce((a, q) => a + q.action.n, 0);
  const handCrafts = (interim, reserved) => {
    if (!o.serialCraft && S.queueLeft(world) > 30) return null;
    const list = Object.values(plan.entries).filter(e => {
      const recipe = D.RECIPES[e.item];
      if (!recipe || recipe.category !== 'crafting' || !world.unlocked.has(recipe.name) || e.rate <= 0) return false;
      if (!interim) return e.method === 'hand' && (e.why.includes('target') || e.why.includes('consumer'));
      return e.method !== 'hand' && e.why.includes('target') && e.have < e.rate * 0.5;
    });
    list.sort((a, b) => (b.why.includes('target') ? 1 : 0) - (a.why.includes('target') ? 1 : 0));
    for (const e of list) {
      const stock = (world.stock[e.item] || 0) + queued(e.item);
      if (stock >= e.rate) continue;
      const n = Math.min(50, Math.max(1, Math.ceil(e.rate * o.handBatch - stock)));
      const action = craftAction(world, e.item, n, e.item + ' кончается');
      if (action.fail) { failed.push(action.fail); continue; }
      if (reserved && Object.keys(action.plan.consume).some(i => reserved.has(i))) continue;
      return action;
    }
    return null;
  };
  const hand = phaseFirst ? null : handCrafts(false, null);
  if (hand) yield {rule: '3', action: hand};
  // the robots themselves, by hand from frames (made by assemblers for the
  // demand above), ten at a time
  if (robotsLack > queued('construction-robot') && (o.serialCraft || S.queueLeft(world) <= 30)) {
    const action = craftAction(world, 'construction-robot', Math.min(10, Math.ceil(robotsLack - queued('construction-robot'))),
      'строительные роботы');
    if (!action.fail) yield {rule: '3r', action};
    else failed.push(action.fail);
  }
  // a roboport in hand for the next place to cover; what it lacks (the
  // advanced circuits every module takes too) is kept from the assemblers
  // meanwhile, as for a build
  let robotReserve = {};
  if (robotsLack <= 0 && roboportsLack > queued('roboport') && (o.serialCraft || S.queueLeft(world) <= 30)) {
    const action = craftAction(world, 'roboport', 1, 'робопорт');
    if (!action.fail) yield {rule: '3p', action};
    else failed.push(action.fail);
    if (action.fail && world.unlocked.has(action.fail)) {
      const rich = {...world, stock: {...world.stock, [action.fail]: 1e9}};
      robotReserve = {[action.fail]: S.craftPlan(rich, {roboport: 1}, true).consume[action.fail] || 0};
    }
  }

  // 4. burners the base can do without, while servicing takes too much:
  // the farthest first, its rounds cost the most (while servicing is
  // dear, solve() doesn't count burners, so electric units are added for
  // the whole demand and the burners go as they come)
  if (world.service > o.replaceLoad) {
    rule4: for (const e of Object.values(plan.entries)) {
      const serviced = e.groups.filter(u => u.count > 0 && !u.pending && S.isServiced(world, u))
        .sort((a, b) => S.distance(world, b.loc) - S.distance(world, a.loc));
      const total = e.groups.filter(u => u.count > 0)
        .reduce((a, u) => a + u.count * S.unitRate(u.method, e.item), 0);
      // replaced: something without service makes the item already
      const replaced = e.groups.some(u => u.count > 0 && !S.isServiced(world, u));
      if (serviced.length > 0 && replaced && total - S.unitRate(serviced[0].method, e.item) >= e.rate) {
        yield {rule: '4', action: {type: 'remove', key: S.unitKey(serviced[0].method, e.item, serviced[0].loc),
          why: 'обслуживание ' + Math.round(world.service * 100) + ' % времени бота'}};
        break rule4;
      }
    }
  }

  // 5. the missing unit of the link furthest behind (or, searching, the
  // best of the first few)
  const searching = o.search > 1 && !world.rollout && !ctx.all;
  const b = builds(world, plan, searching ? o.search : 1);
  const reserve = b.reserve;
  for (const item in robotReserve) reserve[item] = (reserve[item] || 0) + robotReserve[item];
  // with ctx.all the rules after it see these plates kept too (solve() reads them),
  // and rank() puts the old ones back: only the chosen proposal keeps them
  if (ctx.all) { ctx.reserve = reserve; ctx.before = world.reserve; }
  world.reserve = reserve;
  failed.push(...b.failed);
  if (b.found.length > 0) {
    const action = b.found.length > 1 ? search(world, b.found, o) : b.found[0];
    yield {rule: '5', action, rank: 0, reserve: ctx.reserve, attribute: true};
    // the deficits after it, each with the build that would start it
    if (ctx.all) {
      const more = builds(world, plan, K).found;
      for (let i = 1; i < more.length; i++) yield {rule: '5', action: more[i], rank: i, reserve: ctx.reserve, attribute: true};
    }
  }

  // 6. what an assembler will make but doesn't yet, by hand meanwhile,
  // when a stage wants it (packs) and no build waits for its plates
  const interim = phaseFirst ? null : handCrafts(true, b.reserved);
  if (interim) yield {rule: '6', action: interim, reserve: ctx.reserve};

  // 6b. spare time (o.fill): with nothing the stages ahead lack to build,
  // the bot builds towards the base the whole roadmap wants (every stage
  // left, the goal last: the larger rate of each link) instead of waiting -
  // the raw links first, as the deficits go; no labs (a research is sized by
  // researchMinutes, more labs only stand); nothing kept for these builds,
  // and nothing taken that a build of the stages waits for
  if (o.fill) {
    const far = solve(world, withRobots(merge(list)), o);
    if (ctx.all) ctx.far = {entries: far.entries, power: far.power, labs: far.labs};
    // only the plate economy, and only what will run: a drill while its ore
    // doesn't pile up, a furnace while its ore does (else spare time built
    // hundreds of stone furnaces with no ore - a drill lacked plates, a
    // furnace is 5 stone - and steel furnaces taking the plates of builds)
    const piles = (item) => (world.stock[item] || 0) >= 100;
    const surplus = (item) => (world.rate[item] || 0) - (world.used[item] || 0);
    far.deficits = far.deficits.filter(d => {
      const kind = D.METHODS[d.method].kind;
      if (kind === 'mine') return D.ORES.includes(d.item) && !piles(d.item);
      if (kind === 'lane') return true;
      if (kind !== 'smelt') return false;
      const recipe = D.RECIPES[d.item];
      const ores = Object.keys(recipe.ingredients);
      if (!ores.every(i => D.ORES.includes(i))) return false;
      const takes = S.unitRate(d.method, d.item) / recipe.results;
      return ores.every(i => piles(i) || surplus(i) >= takes * recipe.ingredients[i]);
    });
    const f = builds(world, far, ctx.all ? K : 1, {reserved: b.reserved, spare: true});
    for (let i = 0; i < f.found.length; i++) {
      const action = f.found[i];
      action.why = 'расширение: ' + action.why;
      if (!world.rollout) action.stageName = stageName(stage), action.forStage = 'расширение';
      yield {rule: '6b', action, rank: i, reserve: ctx.reserve};
    }
  }

  // 6c. a build order's phase waiting for plates: what its units and the
  // next phase's still have to be mined for by hand - stone (from the rocks
  // while they stand, coal with it), wood for the poles - is gathered now,
  // so the builds wait for iron alone (the replays: the first 2 minutes go
  // to huge rocks - 220 coal and 210 stone - and 40 furnaces crafted ahead,
  // the wood for the station's poles is chopped before it goes down)
  if (o.recipes && (phaseFirst || phaseDue.length > 0)) {
    const mine = phaseMining(world);
    const item = Object.keys(mine).sort((a, b) => mine[b] - mine[a])[0];
    if (item && mine[item] >= 1) {
      const batch = item === 'wood' ? (S.player(world).woodBatch || 25) : 25;
      yield {rule: '6c', action: {type: 'mine', item, n: Math.ceil(Math.max(mine[item], Math.min(batch, 60)))}, reserve: ctx.reserve};
    }
  }

  // 7. nothing to do: the ore a furnace waits for, by hand (late in the
  // game too: kept to the start only, 6 maps invested 1495 a minute
  // instead of 1596 - the furnaces wait for ore while drills are built)
  for (const item of failed) {
    const recipe = D.RECIPES[item];
    if (!recipe || recipe.category !== 'smelting') continue;
    const ore = Object.keys(recipe.ingredients)[0];
    const furnace = Object.values(world.units).some(u => u.item === item && u.count > 0);
    if (furnace && D.HAND_MINE[ore] && (world.stock[ore] || 0) < 10) {
      yield {rule: '7', action: {type: 'mine', item: ore, n: 10}, reserve: ctx.reserve};
      break;
    }
  }
  yield {rule: 'wait', action: {type: 'wait', seconds: 5}, reserve: ctx.reserve};
  if (!ctx.all) return;

  // what no rule proposes but a player does (plan 2.16, the replays): only
  // to be scored, after waiting in the rules' order (OWN_WEIGHTS never take
  // them). The whole roadmap's plan for the features (6b worked it out with
  // o.fill), then:
  if (!ctx.far) {
    const far = solve(world, withRobots(merge(list)), o);
    ctx.far = {entries: far.entries, power: far.power, labs: far.labs};
  }
  // xm: stone and coal (from the rocks while they stand) and wood, by hand
  for (const item of ['stone', 'coal', 'wood']) {
    const n = item === 'wood' ? (S.player(world).woodBatch || 25) : 50;
    yield {rule: 'xm', action: {type: 'mine', item, n}, reserve: ctx.reserve};
  }
  // xp: a build of every link of the plans (the stages', the roadmap's) by
  // each method unlocked for it - another furnace than the plan's, an
  // assembler on a recipe no deficit asks for yet -, that can start now
  const seen = new Set();
  const links = new Map();
  for (const pl of [plan, ctx.far]) {
    for (const item in pl.entries) if (pl.entries[item].method) links.set(item, pl.entries[item].method);
  }
  links.set('power', 'steam');
  links.set('research', 'lab');
  for (const [item, method] of links) {
    const kind = D.METHODS[method] && D.METHODS[method].kind;
    if (!kind) continue;
    for (const m of new Set([method, ...(D.PREFER[kind] || [])])) {
      if (m === 'hand' || seen.has(m + ':' + item) || !S.methodUsable(m, item, i => world.unlocked.has(i))) continue;
      seen.add(m + ':' + item);
      const where = S.placement(world, m, item);
      if (!where) continue;
      const cost = {...D.METHODS[m].cost};
      for (const i in where.extra) cost[i] = (cost[i] || 0) + where.extra[i];
      const p = S.buildPlan(world, cost);
      if (p.fail) continue;
      yield {rule: 'xp', action: {type: 'place', method: m, item, loc: where.loc, extra: where.extra, plan: p, why: 'звено'},
        reserve: ctx.reserve, attribute: true};
    }
  }
  // xc: a hand-craft ahead of what building takes - the buildings of the
  // methods unlocked, their hook-ups, gears and circuits -, a batch of 5
  const items = new Set(['iron-gear-wheel', 'electronic-circuit']);
  for (const m of Object.values(D.METHODS)) {
    if (m.building) items.add(m.building);
    for (const i in m.cost || {}) items.add(i);
  }
  for (const item of items) {
    const recipe = D.RECIPES[item];
    if (!recipe || recipe.category !== 'crafting' || !world.unlocked.has(recipe.name)) continue;
    const action = craftAction(world, item, 5, 'впрок');
    if (!action.fail) yield {rule: 'xc', action, reserve: ctx.reserve};
  }
  // xr: a unit picked up - the largest group of each method and item
  const groups = {};
  for (const u of Object.values(world.units)) {
    if (u.count <= 0 || u.method === 'roboport') continue;
    const k = u.method + ':' + u.item;
    if (!groups[k] || groups[k].count < u.count) groups[k] = u;
  }
  for (const u of Object.values(groups)) {
    yield {rule: 'xr', action: {type: 'remove', key: S.unitKey(u.method, u.item, u.loc), n: 1}, reserve: ctx.reserve};
  }
}

// The chosen proposal's own side effects: the plates it keeps from the
// assemblers (with ctx.all; decide's generator set them already), its note.
function commit(world, p, ctx) {
  if (ctx.all && p.reserve !== undefined) world.reserve = p.reserve;
  if (p.attribute && !world.rollout) attribute(world, p.action, ctx.stage, ctx.next, world.options);
  return p.action;
}

// The bot's next action in `world`: the first rule that proposes one.
function decide(world) {
  const ctx = {all: false};
  for (const p of proposals(world, ctx)) return commit(world, p, ctx);
}


/*
  Choosing by a score (plan 2.16, stage d): every rule proposes (ctx.all),
  each proposal is described by features (features()) and scored by a
  weight a feature, sum of weight x value; the best is done, the first on a
  tie. Rules 1, 1b and 2 (coal while the burners stand for want of it, a
  build order's pick-up, a drill that ran dry) and the end of the run are
  not chosen: the first of them goes, as with decide(). OWN_WEIGHTS score
  by the rules' order alone (then the deficit's place), so choose() with
  them does what decide() does (the strategy's search, o.search, aside).
*/
const RULES = ['end', '1', '1b', '2', '3', '3r', '3p', '4', '5', '6', '6b', '6c', '7', 'wait', 'xm', 'xp', 'xc', 'xr'];
const HARD = new Set(['end', '1', '1b', '2']);
const OWN_WEIGHTS = {rank: -1};
RULES.forEach((r, i) => { OWN_WEIGHTS['rule ' + r] = -1000 * i; });

// what an action is after: the building a build puts down, the item a craft
// makes (a craft of drills and a drill's build want the same), mining an item
function intent(a) {
  if (!a) return null;
  if (a.type === 'place') return D.METHODS[a.method].building || a.method;
  if (a.type === 'craft') return a.item;
  if (a.type === 'mine') return 'mine ' + a.item;
  return a.type;
}

/*
  What the first deficits' builds take (world.plan, the first NEEDS of them,
  each its units to add): the items themselves (direct) and, crafted from
  the stock, what has to be mined for them (raw). Worked out once a decision.
*/
const NEEDS = 5;
function needsOf(world, ctx) {
  if (ctx && ctx.needs) return ctx.needs;
  const direct = {};
  for (const d of (world.plan ? world.plan.deficits : []).slice(0, NEEDS)) {
    const cost = D.METHODS[d.method].cost || {};
    const n = Math.max(1, Math.ceil(d.add || 1));
    for (const i in cost) direct[i] = (direct[i] || 0) + cost[i] * n;
  }
  const plan = S.craftPlan(world, direct);
  const needs = {direct, raw: {...plan.mined}};
  if (ctx) ctx.needs = needs;
  return needs;
}

/*
  A proposal (or any action, the player's too) as numbers, for a score:
   - rule X: 1 for the rule that proposed it (none for the player's);
   - rank: its deficit's place among the builds that can start (rules 5, 6b);
   - type X: place, craft, mine, remove, wait; kind X for a build or a
     pick-up: mine, smelt, craft (assemblers), power, research (labs), lane;
     burner: a unit the bot has to service;
   - cover: what its link has of what it wants (have / rate, at most 2), in
     the plan of the stages under way, far: the same in the plan of the
     whole roadmap (ctx.far), for a build, a craft or a pick-up; now: 1 if
     the current stage lacks that link (not only the stages ahead);
   - share: the unit's rate over what its link wants (at most 2), farShare
     the same in the whole roadmap's plan;
   - minutes: the bot's minutes of crafting and mining it takes (its plan),
     walk: the walk to its place, in hundreds of tiles;
   - plates: iron and copper plates it takes over those in stock (at most 2);
   - wanted: what the first deficits' builds still lack of the item, in
     batches of the action (a craft: of the item; mining: of what has to be
     mined for them; at most 2), stock: the item in stock, ln(1+n)/5;
   - a pick-up: service (the bot's share of servicing, for a burner), units
     (ln(1+n)/3 of its group).
*/
function features(world, p, ctx) {
  const f = {};
  const a = p.action;
  if (p.rule) f['rule ' + p.rule] = 1;
  if (p.rank !== undefined) f.rank = p.rank;
  f['type ' + a.type] = 1;
  const plan = world.plan;
  const far = ctx && ctx.far;
  const entryOf = (pl, item) => !pl ? null : item === 'power' ? pl.power : item === 'research' ? pl.labs : pl.entries[item];
  const unit = a.type === 'remove' ? world.units[a.key] : null;
  const item = a.type === 'place' || a.type === 'craft' ? a.item : unit ? unit.item : null;
  const e = item && entryOf(plan, item);
  const fe = item && entryOf(far, item);
  if (e && e.rate > 0) f.cover = Math.min(2, (e.have || 0) / e.rate);
  if (fe && fe.rate > 0) f.far = Math.min(2, (fe.have || 0) / fe.rate);
  if (item && plan && plan.now) f.now = plan.now.deficits.some(d => d.item === item) ? 1 : 0;
  const method = a.type === 'place' ? a.method : unit ? unit.method : null;
  if (method) {
    const m = D.METHODS[method];
    f['kind ' + m.kind] = 1;
    if (m.serviced) f.burner = 1;
    const rated = ['mine', 'smelt', 'craft', 'lane'].includes(m.kind);
    const rate = (en) => !en || !(en.rate > 0) ? undefined : rated ? S.unitRate(method, item) / en.rate :
      m.kind === 'power' ? m.mw / en.rate : undefined;
    const sh = rate(e), fsh = rate(fe);
    if (sh !== undefined) f.share = Math.min(2, sh);
    if (fsh !== undefined) f.farShare = Math.min(2, fsh);
  }
  if (a.type === 'place' && a.loc) f.walk = S.distance(world, a.loc) / 100;
  if (unit) {
    if (D.METHODS[unit.method].serviced) f.service = world.service || 0;
    f.units = Math.log1p(unit.count) / 3;
    f.walk = S.distance(world, unit.loc) / 100;
  }
  if (a.plan) {
    f.minutes = (a.plan.seconds || 0) / 60;
    const plates = (a.plan.consume['iron-plate'] || 0) + (a.plan.consume['copper-plate'] || 0);
    const have = (world.stock['iron-plate'] || 0) + (world.stock['copper-plate'] || 0);
    if (plates > 0) f.plates = Math.min(2, plates / Math.max(1, have));
  } else if (a.type === 'mine') {
    f.minutes = a.n / (D.HAND_MINE[a.item] || 1) / 60;
  }
  if (a.type === 'craft' || a.type === 'mine') {
    const needs = needsOf(world, ctx);
    const lack = a.type === 'craft' ? Math.max(0, (needs.direct[a.item] || 0) - (world.stock[a.item] || 0)) :
      needs.raw[a.item] || 0;
    f.wanted = Math.min(2, lack / Math.max(1, a.n));
    f.stock = Math.log1p(Math.max(0, world.stock[a.item] || 0)) / 5;
  }
  // the state, for each type of action apart (a softmax over the proposals
  // of one decision sees a feature only where it differs between them): the
  // craft queue (minutes), plates in stock (ln(1+n)/5), servicing's share
  const plates = (world.stock['iron-plate'] || 0) + (world.stock['copper-plate'] || 0);
  f[a.type + ' × queue'] = Math.min(2, S.queueLeft(world) / 60);
  f[a.type + ' × plates'] = Math.log1p(Math.max(0, plates)) / 5;
  f[a.type + ' × service'] = world.service || 0;
  return f;
}

function score(f, weights) {
  let s = 0;
  for (const k in f) s += (weights[k] || 0) * f[k];
  return s;
}

/*
  Every proposal in `world` with its features and score, the best first
  among them marked: {list: [{rule, action, rank, features, score}], best}
  (best: index into list). The world is set up as by decide (world.plan,
  the stage) but nothing is done or kept for the plates.
*/
function rank(world, weights) {
  const ctx = {all: true};
  const list = [...proposals(world, ctx)];
  if ('before' in ctx) world.reserve = ctx.before;
  let best = list.findIndex(p => HARD.has(p.rule));
  for (const p of list) { p.features = features(world, p, ctx); p.score = score(p.features, weights); }
  if (best < 0) {
    best = 0;
    for (let i = 1; i < list.length; i++) if (list[i].score > list[best].score + 1e-9) best = i;
  }
  return {list, best, ctx};
}

// The bot's next action by a score of the proposals (a decide for S.run).
function chooser(weights) {
  return function choose(world) {
    const r = rank(world, weights);
    return commit(world, r.list[r.best], r.ctx);
  };
}

/*
  The rules decide whether to build, weights which build (plan 2.16 stage
  d2): when the rules' own choice is a build of rule 5 or 6b, the build
  proposal (5, 6b, xp) with the best score goes instead; any other choice
  stays the rules'. A decide for S.run.
*/
const BUILD_RULES = new Set(['5', '6b', 'xp']);
function builder(weights) {
  return function decideBuild(world) {
    const r = rank(world, OWN_WEIGHTS);
    let p = r.list[r.best];
    if (p.action.type === 'place' && (p.rule === '5' || p.rule === '6b')) {
      let best = -Infinity;
      for (const q of r.list) {
        if (q.action.type !== 'place' || !BUILD_RULES.has(q.rule)) continue;
        const s = score(q.features, weights);
        if (s > best + 1e-9) { best = s; p = q; }
      }
    }
    return commit(world, p, r.ctx);
  };
}

module.exports = {DEFAULTS, OWN, unreachable, roadmap, stages, merge, solve, decide, goalRates, builder,
  proposals, features, rank, chooser, intent, RULES, OWN_WEIGHTS};
