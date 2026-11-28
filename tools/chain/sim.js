'use strict';
/*
  The world of the chain model: a map of ore patches, a base (units of
  methods, one common stock, electricity, research) and the bot, stepped a
  second at a time. It knows nothing of what to build: run() asks
  `decide(world)` for the bot's next action whenever the bot is free
  (tools/chain/strategy.js).

  The bot's time is the scarce thing, as in the game. Everything it does
  away from the base costs the walk there and back (D.MAP.walkSpeed): a
  drill on a far patch, hand-mining, the steam engines by the lake. Every
  burner standing alone is visited when it has burnt its coal or its output
  is full (visitMinutes, D.PLAYERS): visitSeconds at it plus the walk to its
  place. The bot walks from where it stands to where it acts next (travel).

  Patches run dry: a drill owns a few tiles of its patch, the bot builds
  from the near edge inwards and the middle is richest, so the first
  drills stop first (unit.dead) and must be picked up and placed again. A
  patch an electric drill first stands on is hooked up: a belt and a pole
  line to the base, as long as the patch is far.

  Construction robots (options.robots > 0, once construction-robotics is
  researched and the stock holds D.MAP.robotsMin of them): where a
  roboport stands, the bot puts a build down as a blueprint from the map
  view in D.MAP.ghostSeconds and goes on; its hand-crafts go into the craft
  queue, and once they are done the robots build it, each building a
  flight from the base and back (robotSeconds), all robots in parallel
  over the builds waiting (world.robotJobs). What waits for robots counts
  as standing for the strategy (pendingUnits) but makes nothing yet.
*/
const D = require('./data');

// a unit stops while the stock holds this many of its product per building
// (a drill's output, a furnace's or an assembling machine's result slot,
// and the chest after it): made but not used, it stays where it is
const OUTPUT_CAP = {mine: 50, smelt: 100, craft: 100, lane: 500};
const FLUID_CAP = 2000;       // of a fluid: the building's own tanks and a pipe
// the recipe that makes solid fuel of each oil product (excess to the boilers)
const SOLID_FUEL_FROM = {'petroleum-gas': 'solid-fuel-from-petroleum-gas', 'light-oil': 'solid-fuel-from-light-oil',
  'heavy-oil': 'solid-fuel-from-heavy-oil'};
const SOLID_FUEL_KEEP = 500;  // solid fuel kept for rocket fuel, not burnt
const CRACKING = new Set(['heavy-oil-cracking', 'light-oil-cracking']);
const CRACK_BUFFER = 500;     // of the oil cracking leaves for the other takers
const MIN_FREE = 0.1;         // the bot never spends more than 90 % servicing
const MINE_BATCH = 25;        // the least a trip to mine by hand brings back (wood: the player's woodBatch)
const COUNTED = ['iron-plate', 'copper-plate', 'stone'];  // what "invested" adds up

// depth in the recipe tree: ores and wood 0, an item 1 + its deepest ingredient
const DEPTH = {};
function depth(item) {
  if (DEPTH[item] !== undefined) return DEPTH[item];
  const recipe = D.RECIPES[item];
  let d = 0;
  if (recipe) for (const ing in recipe.ingredients) d = Math.max(d, depth(ing) + 1);
  DEPTH[item] = d;
  return d;
}

// the name of the recipe `item` is made by (or `item`: a recipe's own name,
// a building's), what world.unlocked holds
function rname(item) {
  const recipe = D.RECIPES[item];
  return recipe ? recipe.name : item;
}

// the technology that unlocks the recipe of `name`, or null
function techFor(name) {
  const recipe = rname(name);
  for (const tech in D.TECHS) if (D.TECHS[tech].unlocks.includes(recipe)) return tech;
  return null;
}

// what a unit of `methodId` makes of `item` a minute at full work (research:
// units of technology `item` a minute; power: MW; a recipe of several
// products: its crafts)
function unitRate(methodId, item) {
  const m = D.METHODS[methodId];
  if (m.kind === 'mine') {
    if (m.rate) return m.rate;
    if (item === 'crude-oil') return 600 * D.MAP.oilYield;
    return m.speed * 60;
  }
  if (m.kind === 'lane') return m.rate;
  if (m.kind === 'power') return m.mw;
  if (m.kind === 'research') return m.speed * 60 / D.TECHS[item].time;
  const recipe = D.RECIPES[item];
  return m.speed * 60 / recipe.time * recipe.results;
}

function isServiced(world, unit) {
  const m = D.METHODS[unit.method];
  return m.serviced || (m.kind === 'power' && !world.unlocked.has('inserter'));
}

// Whether `methodId` can make `item` with the recipes `has` (a function).
function methodUsable(methodId, item, has) {
  const m = D.METHODS[methodId];
  const power = has('steam-engine') && has('small-electric-pole');
  if (m.kw && !power) return false;
  if (m.building && !has(rname(m.building))) return false;
  if (m.needs && !m.needs.every(n => has(rname(n)))) return false;
  if (m.kind === 'mine') return (m.resources || D.ORES).includes(item);
  if (m.kind === 'lane') return laneOre(item) !== null && has(rname(item));
  if (m.kind === 'smelt' || m.kind === 'craft') {
    const recipe = D.RECIPES[item];
    if (!recipe || !has(recipe.name)) return false;
    if (m.kind === 'smelt') return recipe.category === 'smelting';
    return m.categories.includes(recipe.category);
  }
  return true;
}

// the ore a lane smelts into `item` where it is mined, or null
function laneOre(item) {
  const recipe = D.RECIPES[item];
  if (!recipe || recipe.category !== 'smelting') return null;
  const ings = Object.keys(recipe.ingredients);
  return ings.length === 1 && D.ORES.includes(ings[0]) ? ings[0] : null;
}

// plates, stone, coal and wood that `n` of `item` take, down the recipes
// (steel to iron plates, bricks to stone)
const BASE = new Set(['iron-plate', 'copper-plate', 'stone', 'coal', 'wood', 'iron-ore', 'copper-ore', 'crude-oil',
  'water', ...D.OIL]);
function rawCost(item, n, into = {}) {
  const recipe = D.RECIPES[item];
  if (BASE.has(item) || !recipe) {
    into[item] = (into[item] || 0) + n;
    return into;
  }
  for (const ing in recipe.ingredients) rawCost(ing, recipe.ingredients[ing] * n / recipe.results, into);
  return into;
}

// --- the map

function rng(seed) {
  let s = (seed * 2654435761) >>> 0 || 1;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

function makeMap(seed) {
  const random = rng(seed);
  const between = ([a, b]) => a + (b - a) * random();
  const patches = [];
  const add = (resource) => {
    for (const kind of D.MAP.patches[resource]) {
      for (let i = 0; i < kind.count; i++) {
        patches.push({id: resource + '#' + (patches.filter(p => p.resource === resource).length + 1), resource,
          distance: Math.round(between(kind.distance)), tiles: Math.round(between(kind.tiles)),
          richness: Math.round(between(kind.richness)), used: {}, freed: [], connected: false});
      }
    }
  };
  D.ORES.forEach(add);
  const lake = Math.round(between(D.MAP.lake)), trees = Math.round(between(D.MAP.trees));
  // drawn after the lake and trees, so the maps of the ores stay as they were
  Object.keys(D.MAP.patches).filter(r => !D.ORES.includes(r)).forEach(add);
  const rocks = {left: Math.round(between(D.MAP.rocks.count)), distance: Math.round(between(D.MAP.rocks.distance))};
  return {seed, patches, lake, trees, rocks, lakeConnected: false};
}

// rocks it takes to mine `n` of `item` by hand from the rocks still
// standing (`left`, the map's by default), 0 when they give none of it
function rocksFor(world, item, n, left = world.map.rocks.left) {
  const y = D.MAP.rocks.yield[item];
  return y && left > 0 ? Math.min(left, Math.ceil(n / y - 1e-9)) : 0;
}

// what `k` rocks give: {item = n}
function rockYield(k) {
  const out = {};
  for (const item in D.MAP.rocks.yield) out[item] = k * D.MAP.rocks.yield[item];
  return out;
}

function patch(world, id) { return world.map.patches.find(p => p.id === id); }

function distance(world, loc) {
  if (loc === 'base') return D.MAP.baseWalk;
  if (loc === 'lake') return world.map.lake;
  if (loc === 'trees') return world.map.trees;
  if (loc === 'rocks') return world.map.rocks.distance;
  const p = patch(world, loc);
  return p ? p.distance : D.MAP.baseWalk;
}

// what a walk costs against the map's distances: the player's walkScale
// (a shorter route, a map with its patches nearer), 0 with --teleport (a
// cheat to measure what walking costs)
const walkScale = (world) => world.options && world.options.teleport ? 0 : (player(world).walkScale ?? 1);

function walk(world, loc) { return walkScale(world) * 2 * distance(world, loc) / D.MAP.walkSpeed; }

// The seconds from where the bot stands to `loc` (by the base, or a few
// steps where it is); the bot is there afterwards.
function travel(world, loc) {
  const from = world.bot.at || 'base';
  world.bot.at = loc;
  if (from === loc) return walkScale(world) * D.MAP.stepTiles / D.MAP.walkSpeed;
  // a speedrun's map knows where things are: straight there
  const a = place(world, from), b = place(world, loc);
  const tiles = a && b ? Math.max(D.MAP.stepTiles, Math.hypot(a.x - b.x, a.y - b.y)) : distance(world, from) + distance(world, loc);
  const seconds = walkScale(world) * tiles / D.MAP.walkSpeed;
  world.walked = (world.walked || 0) + seconds;  // for reports
  return seconds;
}

// where `loc` is on a speedrun's map ({x, y} tiles from the spawn), or null
function place(world, loc) {
  if (!world.map.places) return null;
  if (world.map.places[loc]) return world.map.places[loc];
  const p = patch(world, loc);
  return p && p.x !== undefined ? p : null;
}

// how the character does things by hand (D.PLAYERS, --player)
function player(world) { return D.PLAYERS[(world && world.options && world.options.player) || 'bot']; }

// minutes between the visits a burner standing alone asks for (D.PLAYERS)
function visitMinutes(world, u) {
  const P = player(world);
  const m = D.METHODS[u.method];
  if (m.kind === 'power') return P.powerMinutes;
  if (m.kind === 'mine' && u.item === 'coal') return P.coalMinutes;
  let every = m.coal > 0 ? P.fuelLoad / m.coal : Infinity;
  if (m.kind === 'smelt') every = Math.min(every, P.furnaceHolds / unitRate(u.method, u.item));
  return every;
}

// where the bot mines `item` by hand: the nearest patch of it, the trees
function handSource(world, item) {
  if (item === 'wood') return 'trees';
  let best = null;
  for (const p of world.map.patches) if (p.resource === item && (!best || p.distance < best.distance)) best = p;
  return best ? best.id : 'base';
}

function slots(p, method) { return Math.floor(p.tiles / D.MAP.owned[method]); }

// the ore a drill of `method` placed next on patch `p` gets
function nextDeposit(p, method) {
  if (p.freed.length > 0) return p.freed[p.freed.length - 1];
  const n = slots(p, method);
  const k = p.used[method] || 0;
  const share = n > 1 ? k / (n - 1) : 1;
  // a patch may say how thin its edge is (a speedrun's map: runmap.js), else the bot's map
  const edge = p.edge ?? D.MAP.edge;
  return D.MAP.owned[method] * p.richness * (edge + (2 - 2 * edge) * share);
}

/*
  Where a unit of `method` making `item` goes, and what hooking it up
  takes: {loc, extra: {item = count}, distance}, or null when no patch has
  room. A drill: the nearest patch of its ore with room (an electric one
  first on patches hooked up already, else the cheapest to hook up: a belt
  for the ore and poles to the base); the steam engines by the lake (poles
  to the base, the first time); the rest in the base.
*/
function placement(world, method, item) {
  const m = D.METHODS[method];
  if (m.kind === 'power') {
    const extra = world.map.lakeConnected ? {} : {'small-electric-pole': Math.ceil(world.map.lake / D.MAP.poleReach)};
    return {loc: 'lake', extra, distance: world.map.lake};
  }
  // a burner furnace smelts by its drills, the drill dropping the ore into
  // it: on the nearest patch of its ore
  const smelted = laneOre(item);
  if (m.kind === 'smelt' && m.serviced && smelted) {
    const p = world.map.patches.filter(x => x.resource === smelted).sort((x, y) => x.distance - y.distance)[0];
    if (p) return {loc: p.id, extra: {}, distance: p.distance};
  }
  if (m.kind !== 'mine' && m.kind !== 'lane') return {loc: 'base', extra: {}, distance: D.MAP.baseWalk};
  // water: an offshore pump by the lake, a pipe to the base
  if (item === 'water') return {loc: 'lake', extra: {}, distance: world.map.lake};
  const ore = m.kind === 'lane' ? laneOre(item) : item;
  // what robots are still to build holds its tiles already
  const waiting = (id, lane) => (world.robotJobs || []).filter(j => j.action.loc === id &&
    (lane ? j.action.method === 'lane' : j.action.method === method)).length;
  let best = null;
  for (const p of world.map.patches) {
    if (p.resource !== ore) continue;
    if (m.kind === 'lane') {
      if ((p.used['electric-drill'] || 0) + m.drills * (1 + waiting(p.id, true)) > slots(p, 'electric-drill')) continue;
    } else {
      const w = waiting(p.id, false);
      if (p.freed.length <= w && (p.used[method] || 0) + w - p.freed.length >= slots(p, method)) continue;
    }
    const hook = m.kw && !p.connected;
    const extra = hook ? {[m.hook || 'transport-belt']: p.distance,
      'small-electric-pole': Math.ceil(p.distance / D.MAP.poleReach)} : {};
    // a half-lane sends its plates to the base on a belt of its own
    if (m.kind === 'lane' && !hook) extra['transport-belt'] = p.distance;
    // the walk now and every round after, and the hook-up in belts and poles
    const price = p.distance + (hook ? p.distance * 3 : 0);
    if (!best || price < best.price) best = {loc: p.id, extra, distance: p.distance, price};
  }
  return best;
}

// --- the world

function newWorld(options) {
  return {
    t: 0,
    // a speedrun's own map (runmap.js), or one made from the seed
    map: options.map ? structuredClone(options.map) : makeMap(options.seed || 1),
    stock: {...D.START_STOCK},
    made: {},
    units: {},          // key -> {method, item, loc, count, dead, drills}
    unlocked: new Set(D.START_RECIPES),
    researched: new Set(),
    research: null,     // {tech, progress}
    roadmap: options.roadmap || [],
    goals: options.goals || [],
    bot: {action: null},
    rate: {},           // made a minute, a moving average over about a minute
    used: {},           // used a minute, the same way
    handMade: {},       // hand-crafted since the last step
    botTime: {},        // seconds by what the bot did
    power: {mw: 0, capacity: 0, satisfaction: 1},
    service: 0,         // share of the bot's time servicing
    packsUsed: {},      // packs the labs took
    delivered: {},      // goal items that left the base
    connections: {},    // belts and poles that hook patches and the lake up
    reserve: {},        // what the bot keeps for a build (stepBase)
    queue: [],          // hand-crafts under way: [{action, left}]
    robotJobs: [],      // builds waiting for robots: [{action, work (robot-seconds), ready}]
    flow: {},           // item -> who takes it -> a minute (moving average)
    botUse: {},         // what the bot took since the last step: item -> {bot: n}
    idle: {},           // group (product) -> reason -> building-seconds standing, time -> building-seconds
    events: [],
    onEvent: options.onEvent || (() => {}),
  };
}

function event(world, text) {
  const e = {t: world.t, text};
  world.events.push(e);
  world.onEvent(e);
}

function unitKey(method, item, loc) { return method + ':' + item + '@' + loc; }

function complete(world, tech) {
  world.researched.add(tech);
  for (const recipe of D.TECHS[tech].unlocks) world.unlocked.add(recipe);
  event(world, 'изучено: ' + tech);
  // the refineries on basic oil processing switch to the advanced recipe (in
  // the game a click each; left on basic they took half the crude oil, and
  // no light oil came of it for the rocket fuel)
  if (world.unlocked.has('advanced-oil-processing')) {
    for (const key of Object.keys(world.units)) {
      const u = world.units[key];
      if (u.item !== 'basic-oil-processing' || u.count <= 0) continue;
      const to = unitKey(u.method, 'advanced-oil-processing', u.loc);
      const v = world.units[to] = world.units[to] ||
        {method: u.method, item: 'advanced-oil-processing', loc: u.loc, count: 0, dead: 0, working: 0};
      v.count += u.count;
      event(world, 'перегонка: ' + u.count + ' ' + u.method + ' на продвинутую');
      delete world.units[key];
    }
  }
}

// One step of `dt` seconds of the base: electricity, service, every unit in
// recipe order (what makes ore first), research and triggers. Returns the
// share of the bot's time that is free.
function stepBase(world, dt) {
  const made = {}, used = {};
  const add = (item, n) => {
    world.stock[item] = (world.stock[item] || 0) + n;
    made[item] = (made[item] || 0) + n;
    world.made[item] = (world.made[item] || 0) + n;
  };
  // `who` takes it: a group of buildings (by its product), 'research',
  // 'power', 'goal' or the bot ('bot', from start())
  const flows = world.botUse;
  world.botUse = {};
  const take = (item, n, who) => {
    world.stock[item] = (world.stock[item] || 0) - n;
    used[item] = (used[item] || 0) + n;
    const f = flows[item] = flows[item] || {};
    f[who] = (f[who] || 0) + n;
  };
  for (const item in flows) for (const who in flows[item]) used[item] = (used[item] || 0) + flows[item][who];
  // what stands idle and why, in building-seconds: by group, by reason
  const idle = (u, reason, share) => {
    if (share <= 1e-9) return;
    const g = world.idle[u.item] = world.idle[u.item] || {};
    g[reason] = (g[reason] || 0) + share * u.count * dt;
    u.why[reason] = (u.why[reason] || 0) + share;
  };
  const units = Object.values(world.units).filter(u => u.count > 0);
  // what the buildings may take: the stock less what the bot keeps for a
  // build (coal for burners is never kept from them)
  const available = (item) => Math.max(0, (world.stock[item] || 0) -
    (item === 'coal' ? 0 : world.reserve[item] || 0));

  // electricity: boilers burn coal for what the consumers draw
  let kw = 0, steam = 0;
  for (const u of units) {
    const m = D.METHODS[u.method];
    if (m.kw) kw += u.count * m.kw;
    if (m.kind === 'power') steam += u.count;
  }
  const capacity = steam * D.METHODS.steam.mw * 1000;
  const load = capacity > 0 ? Math.min(1, kw / capacity) : 0;
  let coal = steam * D.METHODS.steam.coal * load / 60 * dt;
  let fueled = 1;
  if (coal > 0) {
    // solid fuel first (12 MJ against coal's 4), what is left over the
    // rocket fuel's share of it
    const spare = Math.max(0, (world.stock['solid-fuel'] || 0) - SOLID_FUEL_KEEP);
    const solid = Math.min(spare, coal * 4 / 12);
    if (solid > 0) { take('solid-fuel', solid, 'power'); coal -= solid * 12 / 4; }
  }
  if (coal > 0) {
    fueled = Math.min(1, Math.max(0, world.stock.coal || 0) / coal);
    take('coal', coal * fueled, 'power');
  }
  const satisfaction = kw > 0 ? Math.min(1, capacity * fueled / kw) : 1;
  world.power = {mw: kw / 1000, capacity: capacity * fueled / 1000, satisfaction};

  // service: every burner standing alone when it asks (visitMinutes), the
  // walk to its place as often as the most pressing one there
  const P = player(world);
  const at = {};
  for (const u of units) {
    if (!isServiced(world, u)) continue;
    const every = visitMinutes(world, u);
    const a = at[u.loc] = at[u.loc] || {every: Infinity, visits: 0};
    a.every = Math.min(a.every, every);
    a.visits += u.count * P.visitSeconds / every;
  }
  let seconds = 0;
  for (const loc in at) seconds += walk(world, loc) / at[loc].every + at[loc].visits;
  const service = seconds / 60;
  const serviceFactor = service > 1 - MIN_FREE ? (1 - MIN_FREE) / service : 1;
  world.service = Math.min(service, 1 - MIN_FREE);

  // cracking goes last and takes only what is over a buffer: the oil its
  // input is for (lubricant, rocket fuel) comes first, as a pump with a
  // condition does it in the game
  const cracks = (u) => CRACKING.has(u.item);
  units.sort((a, b) => (cracks(a) - cracks(b)) || depth(a.item) - depth(b.item));
  // the output buffers of everything that makes an item, together: the
  // stock is what stands in all of them, so a building stops only once all
  // are full (in the game each has its own chest or belt; one judged against
  // the whole stock stopped as soon as others had made its cap)
  const room = {};
  for (const u of units) {
    const m = D.METHODS[u.method];
    if (m.kind === 'power' || m.kind === 'research' || m.kind === 'robots') continue;
    const products = m.kind === 'mine' || m.kind === 'lane' ? [u.item] : Object.keys(D.RECIPES[u.item].products);
    for (const p of products) room[p] = (room[p] || 0) + u.count * (D.FLUIDS.has(p) ? FLUID_CAP : OUTPUT_CAP[m.kind]);
  }
  // what each unit takes and makes at full work this step: its item, or every
  // product of its recipe (an oil refinery: heavy oil, light oil and petroleum gas)
  const work = (u) => {
    const m = D.METHODS[u.method];
    const pf = m.kw ? satisfaction : 1;
    const sf = isServiced(world, u) ? serviceFactor : 1;
    const f = u.count * pf * sf;
    const need = {}, outs = {};
    if (m.kind === 'mine' || m.kind === 'lane') {
      outs[u.item] = unitRate(u.method, u.item) / 60 * dt * f;
    } else {
      const recipe = D.RECIPES[u.item];
      const crafts = m.speed / recipe.time * dt * f;
      for (const p in recipe.products) outs[p] = recipe.products[p] * crafts;
      for (const ing in recipe.ingredients) need[ing] = recipe.ingredients[ing] * crafts;
    }
    if (m.coal) need.coal = (need.coal || 0) + m.coal / 60 * dt * f;
    return {m, pf, sf, f, need, outs};
  };
  const skip = (u) => ['power', 'research', 'robots'].includes(D.METHODS[u.method].kind);
  // a fluid short for all its takers is shared by what each would take, not
  // first come first served: in recipe order the solid fuel took all the light
  // oil before the rocket fuel (which takes solid fuel and light oil), and the
  // silo stood for good. Every maker of a fluid comes before its takers in
  // recipe order, so what stands when the first taker comes is all there is.
  // Items stay first come first served (the order the world was fitted with:
  // sharing them too cost the engine goal a sixth of what it invested).
  // Cracking keeps its own rule (last, over a buffer).
  const wanted = {}, pool = {};
  for (const u of units) {
    if (skip(u) || cracks(u)) continue;
    const {need} = work(u);
    for (const item in need) if (D.FLUIDS.has(item)) wanted[item] = (wanted[item] || 0) + need[item];
  }
  const share = (u, item, need) => {
    if (cracks(u)) return Math.max(0, available(item) - CRACK_BUFFER);
    if (!wanted[item]) return available(item);
    if (pool[item] === undefined) pool[item] = available(item);
    const all = pool[item] >= wanted[item] ? available(item) : pool[item] * need / wanted[item];
    return Math.min(available(item), all);
  };
  for (const u of units) {
    u.why = {};
    if (skip(u)) continue;
    const {m, pf, sf, f, need, outs} = work(u);
    let limit = 1, short = null;
    for (const item in need) {
      const can = share(u, item, need[item]);
      if (need[item] > 0 && can / need[item] < limit) { limit = can / need[item]; short = item; }
    }
    // a full output stops the building, as in the game: any of its products
    // (a refinery whose heavy oil nobody takes stands)
    let full = false;
    u.full = false;
    // the oil products nobody takes go to solid fuel for the boilers, once
    // its recipes are open (the speedrun's cracking and solid fuel, slide
    // 33), instead of stopping the refinery
    const burnsOff = (p) => D.OIL.includes(p) && world.unlocked.has('solid-fuel-from-petroleum-gas');
    for (const p in outs) {
      if (burnsOff(p)) continue;
      // what the bot keeps for a build is in its inventory, not in the output
      const left = room[p] - Math.max(0, (world.stock[p] || 0) - (world.reserve[p] || 0));
      if (outs[p] > 0 && Math.max(0, left) / outs[p] < limit) { limit = Math.max(0, left) / outs[p]; full = true; }
      if (left <= 0) u.full = true;
    }
    const out = outs[u.item] || 0;
    // the share of the time standing, by what stopped it
    idle(u, 'электричество', 1 - pf);
    idle(u, 'обслуживание', pf * (1 - sf));
    idle(u, full ? 'выход полон' : 'нет ' + short, pf * sf * (1 - limit));
    world.idle[u.item] = world.idle[u.item] || {};
    world.idle[u.item].time = (world.idle[u.item].time || 0) + u.count * dt;
    for (const item in need) take(item, need[item] * limit, u.item);
    let produced = out * limit;
    if (m.kind === 'mine' || m.kind === 'lane') {
      // each drill mines its own tiles; one with none left stops for good
      const share = produced / u.drills.length;
      produced = 0;
      for (let i = 0; i < u.drills.length; i++) {
        const got = Math.min(share, u.drills[i]);
        u.drills[i] -= got;
        produced += got;
      }
      const left = u.drills.filter(d => d > 1e-6);
      if (left.length < u.drills.length) {
        const gone = u.drills.length - left.length;
        u.drills = left;
        u.count -= gone;
        u.dead = (u.dead || 0) + gone;
        event(world, 'выработано: ' + gone + ' ' + u.method + ' на ' + u.loc + ' (' + distance(world, u.loc) + ' кл.)');
      }
      add(u.item, produced);
    } else {
      for (const p in outs) {
        add(p, outs[p] * limit);
        const cap = u.count * FLUID_CAP + (world.reserve[p] || 0);
        if (burnsOff(p) && world.stock[p] > cap) {
          // the excess, through the chemical plants, into solid fuel
          const over = world.stock[p] - cap;
          world.stock[p] = cap;
          const recipe = D.RECIPES[SOLID_FUEL_FROM[p]];
          add('solid-fuel', over / recipe.ingredients[p] * recipe.products['solid-fuel']);
        }
      }
    }
    u.working = u.count > 0 ? f * limit / u.count : 0;
  }

  // research: the labs take packs for the technology under way
  if (!world.research) {
    for (const tech of world.roadmap) {
      const t = D.TECHS[tech];
      if (!world.researched.has(tech) && t.packs && t.prerequisites.every(p => world.researched.has(p))) {
        world.research = {tech, progress: 0};
        break;
      }
    }
  }
  if (world.research) {
    const t = D.TECHS[world.research.tech];
    let progress = 0;
    for (const u of units) {
      if (u.method === 'lab') progress += u.count * D.METHODS.lab.speed / t.time * dt * satisfaction;
    }
    const full = Math.min(progress, t.count - world.research.progress);
    progress = full;
    let short = null;
    for (const pack in t.packs) {
      if (available(pack) / t.packs[pack] < progress) { progress = available(pack) / t.packs[pack]; short = pack; }
    }
    world.idle.research = world.idle.research || {};
    for (const u of units) {
      if (u.method !== 'lab') continue;
      idle(u, 'электричество', 1 - satisfaction);
      if (full > 0) idle(u, 'нет ' + short, satisfaction * (1 - progress / full));
      world.idle.research.time = (world.idle.research.time || 0) + u.count * dt;
    }
    for (const pack in t.packs) {
      take(pack, t.packs[pack] * progress, 'research');
      world.packsUsed[pack] = (world.packsUsed[pack] || 0) + t.packs[pack] * progress;
    }
    world.research.progress += progress;
    if (world.research.progress >= t.count - 1e-9) {
      complete(world, world.research.tech);
      world.research = null;
    }
  }
  for (const tech in D.TECHS) {
    const t = D.TECHS[tech];
    if (!t.trigger || world.researched.has(tech) || !t.prerequisites.every(p => world.researched.has(p))) continue;
    // crafted enough of an item, or mined an entity (crude oil, uranium ore)
    if (t.trigger.item ? (world.made[t.trigger.item] || 0) >= t.trigger.count
      : (t.trigger.mine || []).some(e => (world.made[e] || 0) > 0)) {
      complete(world, tech);
    }
  }

  // the rocket: once the silo holds its parts it launches
  if ((world.stock['rocket-part'] || 0) >= D.ROCKET_PARTS) {
    take('rocket-part', D.ROCKET_PARTS, 'launch');
    world.launches = (world.launches || 0) + 1;
    world.launchedAt = world.launchedAt || world.t;
    event(world, 'ракета запущена');
    if (world.options && world.options.stopAtLaunch !== false) world.stop = true;
  }

  // the goals leave the base (they are what the base is for), so their
  // machines never stand full - once their stage is on: before, a pack
  // that is a goal goes to the labs (rocket parts stay in the silo)
  if (world.stage && world.stage.kind === 'goal') {
    for (const goal of world.goals) {
      if (goal.item === 'rocket-part') continue;
      const n = world.stock[goal.item] || 0;
      if (n > 0) {
        world.delivered[goal.item] = (world.delivered[goal.item] || 0) + n;
        take(goal.item, n, 'goal');
      }
    }
  }

  // made and used a minute, averaged over about a minute (hand-crafts too)
  for (const item in world.handMade) made[item] = (made[item] || 0) + world.handMade[item];
  world.handMade = {};
  const alpha = dt / 60;
  for (const item of new Set([...Object.keys(world.rate), ...Object.keys(made)])) {
    world.rate[item] = (world.rate[item] || 0) * (1 - alpha) + (made[item] || 0) * 60 / dt * alpha;
  }
  for (const item of new Set([...Object.keys(world.used), ...Object.keys(used)])) {
    world.used[item] = (world.used[item] || 0) * (1 - alpha) + (used[item] || 0) * 60 / dt * alpha;
  }
  // who takes what a minute, the same way
  for (const item of new Set([...Object.keys(world.flow), ...Object.keys(flows)])) {
    const now = flows[item] || {};
    const f = world.flow[item] = world.flow[item] || {};
    for (const who of new Set([...Object.keys(f), ...Object.keys(now)])) {
      f[who] = (f[who] || 0) * (1 - alpha) + (now[who] || 0) * 60 / dt * alpha;
    }
  }
  return 1 - world.service;
}

/*
  What the bot must do to have `need` ({item = count}) in hand: take what
  the stock has, mine by hand what can be mined (walking to the nearest
  patch or the trees), hand-craft the rest from unlocked recipes.
  {seconds, consume, crafted, mined, leftover} or {fail = item} when an
  item can be had none of these ways (plates: only furnaces make them).
  With `make` the items of `need` are crafted anew, not taken from the stock.
*/
function craftPlan(world, need, make, incoming) {
  const avail = {...world.stock};
  const later = {...(incoming || {})};
  // seconds: craft (the craft queue) + mine (walks to the ore and mining)
  const plan = {seconds: 0, craft: 0, mine: 0, consume: {}, crafted: {}, mined: {}, leftover: {}, rocks: 0, later: {}};
  const inc = (map, item, n) => { map[item] = (map[item] || 0) + n; };
  function get(item, n, fresh) {
    const use = fresh ? 0 : Math.min(Math.max(0, avail[item] || 0), n);
    if (use > 0) { avail[item] -= use; inc(plan.consume, item, use); n -= use; }
    if (n <= 1e-9) return true;
    // what the assemblers will have made by the time it is needed (buildPlan)
    const due = fresh ? 0 : Math.min(Math.max(0, later[item] || 0), n);
    if (due > 0) { later[item] -= due; inc(plan.later, item, due); n -= due; }
    if (n <= 1e-9) return true;
    // rocks first while they stand: stone and coal together, many times
    // faster than the ore (what the plan doesn't take goes to the stock)
    const k = rocksFor(world, item, n, world.map.rocks.left - plan.rocks);
    if (k > 0) {
      if (plan.rocks === 0) plan.mine += walk(world, 'rocks');
      plan.rocks += k;
      plan.mine += k * D.MAP.rocks.seconds;
      const got = rockYield(k);
      for (const r in got) {
        inc(plan.mined, r, got[r]);
        const kept = r === item ? Math.min(n, got[r]) : 0;
        if (got[r] > kept) inc(plan.leftover, r, got[r] - kept);
      }
      n -= Math.min(n, got[item]);
      plan.seconds = plan.craft + plan.mine;
      if (n <= 1e-9) return true;
    }
    if (D.HAND_MINE[item]) {
      // a trip to the ore brings back a batch; what is left goes to the stock
      if (!plan.mined[item]) plan.mine += walk(world, handSource(world, item));
      const batch = Math.max(n, item === 'wood' ? (player(world).woodBatch || MINE_BATCH) : MINE_BATCH);
      inc(plan.mined, item, batch);
      if (batch > n) inc(plan.leftover, item, batch - n);
      plan.mine += batch / D.HAND_MINE[item];
      plan.seconds = plan.craft + plan.mine;
      return true;
    }
    const recipe = D.RECIPES[item];
    if (!recipe || recipe.category !== 'crafting' || !world.unlocked.has(recipe.name)) { plan.fail = item; return false; }
    const crafts = Math.ceil(n / recipe.results - 1e-9);
    plan.craft += crafts * recipe.time;
    plan.seconds = plan.craft + plan.mine;
    inc(plan.crafted, item, crafts * recipe.results);
    if (crafts * recipe.results > n) inc(plan.leftover, item, crafts * recipe.results - n);
    for (const ing in recipe.ingredients) if (!get(ing, recipe.ingredients[ing] * crafts)) return false;
    return true;
  }
  for (const item in need) if (!get(item, need[item], make)) return plan;
  return plan;
}

/*
  Actions of the bot ({type, seconds, ...}), from decide():
   - craft {item, n, plan}: hand-craft n of item (plan from craftPlan)
   - place {method, item, loc, extra, plan}: craft what a unit and its
     hook-up take, walk there and build it
   - remove {key, dead}: pick up a unit (an exhausted drill with `dead`),
     its buildings back into the stock
   - mine {item, n}: walk to the nearest patch and mine by hand
   - wait {seconds}
  What an action takes leaves the stock when it starts, as in the game.
*/
function start(world, action) {
  const parallel = !(world.options && world.options.serialCraft);
  if (action.plan) {
    for (const item in action.plan.consume) {
      world.stock[item] -= action.plan.consume[item];
      const f = world.botUse[item] = world.botUse[item] || {};
      f.bot = (f.bot || 0) + action.plan.consume[item];
    }
    action.seconds = action.plan.seconds;
    if (action.type === 'place' && action.robots) {
      // a blueprint from the map view: the robots build it once its crafts are done
      const job = {action, work: buildingCount(action) * robotSeconds(world, action.loc),
        ready: !parallel || action.plan.craft <= 0};
      world.robotJobs.push(job);
      if (!job.ready) world.queue.push({action: {type: 'robot-craft', job}, left: action.plan.craft});
      const ghost = {type: 'ghost', seconds: D.MAP.ghostSeconds + (parallel ? 0 : action.plan.craft)};
      ghost.left = ghost.seconds;
      world.bot.action = ghost;
      return;
    }
    if (action.type === 'place') {
      const body = travel(world, action.loc) + placeTime(world, action);
      // the craft queue works while the character walks, mines and places
      action.seconds = parallel ? Math.max(action.plan.craft + queueLeft(world), action.plan.mine + body)
        : action.plan.seconds + body;
    }
    if (action.type === 'craft' && parallel && action.plan.mine === 0) {
      // into the craft queue: the bot goes on at once
      world.queue.push({action, left: action.plan.craft});
      action.queued = true;
      return;
    }
  }
  if (action.type === 'mine') {
    // from the rocks while they stand (stone and coal)
    action.rocks = rocksFor(world, action.item, action.n);
    action.seconds = action.rocks > 0 ? travel(world, 'rocks') + action.rocks * D.MAP.rocks.seconds
      : travel(world, handSource(world, action.item)) + action.n / D.HAND_MINE[action.item];
  }
  if (action.type === 'remove') action.seconds = travel(world, world.units[action.key].loc) + player(world).placeSeconds * (action.n || 1);
  action.left = Math.max(0.5, action.seconds || 0);
  world.bot.action = action;
  // the seconds of this action the craft queue would stand idle: filled with
  // what is sure to be needed (strategy.js precraft), no more than they are,
  // so nothing waits for it
  if (parallel && precraft) {
    const busy = queueLeft(world) + (action.type === 'place' && action.plan ? action.plan.craft : 0);
    const free = action.left - busy;
    if (free >= 1) for (const craft of precraft(world, free)) start(world, craft);
  }
}

// what fills the craft queue's idle seconds: fn(world, seconds) -> [craft
// action], set by the strategy (setPrecraft)
let precraft = null;
function setPrecraft(fn) { precraft = fn; }

/*
  Seconds to put a place action's buildings down where the bot stands:
  belts and pipes are dragged along at a run, a tile each (a hook-up's line
  is laid on the way there), every other building takes placeSeconds.
*/
const DRAGGED = new Set(['transport-belt', 'fast-transport-belt', 'pipe']);
function placeTime(world, action) {
  let placed = action.roboport ? 1 : 0, dragged = 0;
  for (const map of [D.METHODS[action.method].cost, action.extra || {}]) {
    for (const item in map) {
      if (DRAGGED.has(item)) dragged += map[item];
      else placed += map[item];
    }
  }
  return player(world).placeSeconds * placed + dragged / D.MAP.walkSpeed;
}

// the buildings a place action puts down: the unit's, its hook-up, a roboport
function buildingCount(action) {
  const sum = (map) => Object.values(map || {}).reduce((a, b) => a + b, 0);
  return sum(D.METHODS[action.method].cost) + sum(action.extra) + (action.roboport ? 1 : 0);
}

// --- construction robots (see the top of the file)

function robotCount(world) { return Math.floor(world.stock['construction-robot'] || 0); }

function robotsReady(world) {
  return !!(world.options && world.options.robots > 0) && world.unlocked.has('construction-robot') &&
    robotCount(world) >= D.MAP.robotsMin;
}

// roboports `loc` takes: one a patch or the lake, the base one per
// D.MAP.roboportBuildings units (those robots are still to build too)
function roboportsNeeded(world, loc) {
  if (loc !== 'base') return 1;
  let n = 0;
  for (const u of Object.values(world.units)) if (u.loc === 'base' && u.method !== 'roboport') n += u.count;
  for (const j of world.robotJobs) if (j.action.loc === 'base') n++;
  return Math.max(1, Math.ceil(n / D.MAP.roboportBuildings));
}

function covered(world, loc) {
  const u = world.units[unitKey('roboport', 'robots', loc)];
  return (u ? u.count : 0) >= roboportsNeeded(world, loc);
}

// robot-seconds a building at `loc` takes: the flight from the base and back
function robotSeconds(world, loc) {
  return 2 * Math.max(D.MAP.robotBase, distance(world, loc)) / D.MAP.robotSpeed * D.MAP.robotOverhead;
}

// the units robots are still to build, as units of one (for the strategy)
function pendingUnits(world) {
  return (world.robotJobs || []).map(j => ({method: j.action.method, item: j.action.item, loc: j.action.loc,
    count: 1, pending: true}));
}

// `dt` seconds of the robots: all of them on the builds whose crafts are done, in order
function stepRobots(world, dt) {
  let left = robotCount(world) * dt;
  for (const job of world.robotJobs) {
    if (left <= 1e-9) break;
    if (!job.ready) continue;
    const spend = Math.min(left, job.work);
    job.work -= spend;
    left -= spend;
    world.robotTime = (world.robotTime || 0) + spend;
  }
  const done = world.robotJobs.filter(j => j.ready && j.work <= 1e-9);
  if (done.length === 0) return;
  world.robotJobs = world.robotJobs.filter(j => !(j.ready && j.work <= 1e-9));
  for (const j of done) finish(world, j.action);
}

function finish(world, action) {
  const add = (item, n) => { world.stock[item] = (world.stock[item] || 0) + n; };
  if (action.type === 'robot-craft') { action.job.ready = true; return; }
  if (action.type === 'ghost') return;
  if (action.plan) {
    for (const item in action.plan.mined) world.made[item] = (world.made[item] || 0) + action.plan.mined[item];
    if (action.plan.rocks) world.map.rocks.left = Math.max(0, world.map.rocks.left - action.plan.rocks);
    for (const item in action.plan.crafted) world.made[item] = (world.made[item] || 0) + action.plan.crafted[item];
    for (const item in action.plan.leftover) add(item, action.plan.leftover[item]);
    // what the assemblers made meanwhile goes in now
    for (const item in action.plan.later || {}) {
      const n = Math.min(Math.max(0, world.stock[item] || 0), action.plan.later[item]);
      world.stock[item] = (world.stock[item] || 0) - n;
      const f = world.botUse[item] = world.botUse[item] || {};
      f.bot = (f.bot || 0) + n;
    }
  }
  if (action.type === 'craft') {
    add(action.item, action.n);
    world.handMade[action.item] = (world.handMade[action.item] || 0) + action.n;
  }
  if (action.type === 'mine') {
    const got = action.rocks > 0 ? rockYield(action.rocks) : {[action.item]: action.n};
    if (action.rocks > 0) world.map.rocks.left = Math.max(0, world.map.rocks.left - action.rocks);
    for (const item in got) { add(item, got[item]); world.made[item] = (world.made[item] || 0) + got[item]; }
  }
  if (action.type === 'place') {
    const key = unitKey(action.method, action.item, action.loc);
    const u = world.units[key] = world.units[key] ||
      {method: action.method, item: action.item, loc: action.loc, count: 0, dead: 0, working: 0};
    u.count++;
    const m = D.METHODS[action.method];
    if (m.kind === 'lane') {
      // one unit of 15 drills: the ore of their tiles together
      const p = patch(world, action.loc);
      let ore = 0;
      for (let i = 0; i < m.drills; i++) {
        ore += nextDeposit({...p, freed: []}, 'electric-drill');
        p.used['electric-drill'] = (p.used['electric-drill'] || 0) + 1;
      }
      u.drills = u.drills || [];
      u.drills.push(ore);
      p.connected = true;
    }
    if (m.kind === 'mine') {
      const p = patch(world, action.loc);
      u.drills = u.drills || [];
      if (!p) {
        u.drills.push(Infinity);  // a pump on the lake never runs dry
      } else {
        u.drills.push(nextDeposit(p, action.method));
        if (p.freed.length > 0) p.freed.pop();
        else p.used[action.method] = (p.used[action.method] || 0) + 1;
        if (m.kw) p.connected = true;
      }
    }
    if (m.kind === 'power') world.map.lakeConnected = true;
    if (action.roboport) {
      const key = unitKey('roboport', 'robots', action.loc);
      const r = world.units[key] = world.units[key] ||
        {method: 'roboport', item: 'robots', loc: action.loc, count: 0, dead: 0, working: 0};
      r.count++;
    }
    for (const item in action.extra || {}) world.connections[item] = (world.connections[item] || 0) + action.extra[item];
    if (action.stageName !== undefined) {
      world.builds = world.builds || [];
      world.builds.push({t: world.t, method: action.method, item: action.item, loc: action.loc, stage: action.stageName,
        for: action.forStage});
    }
    if (action.phaseKey) {
      world.phaseBuilt = world.phaseBuilt || {};
      world.phaseBuilt[action.phaseKey] = (world.phaseBuilt[action.phaseKey] || 0) + 1;
    }
    if (action.why) event(world, 'построено' + (action.robots ? ' роботами' : '') + ': ' + action.method + ' → ' +
      action.item + (action.loc !== 'base' ? ' @' + action.loc + ' (' + distance(world, action.loc) + ' кл.)' : '') +
      (action.roboport ? ', с робопортом' : '') + ' (' + action.why + ')');
  }
  if (action.type === 'remove') {
    const unit = world.units[action.key];
    // n of them in one trip
    const n = Math.min(action.n || 1, action.dead ? unit.dead : unit.count);
    for (let k = 0; k < n; k++) {
      if (action.dead) {
        unit.dead--;
      } else {
        unit.count--;
        if (unit.drills && D.METHODS[unit.method].kind === 'mine') {
          // the drill with the least ore left goes; its tiles stay for another
          unit.drills.sort((a, b) => a - b);
          const p = patch(world, unit.loc);
          const left = unit.drills.shift();
          if (p) p.freed.push(left);
        }
      }
      const cost = D.METHODS[unit.method].cost;
      for (const item in cost) add(item, cost[item]);
    }
    if (action.phaseRemove) {
      world.phaseRemoved = world.phaseRemoved || {};
      world.phaseRemoved[action.phaseRemove] = (world.phaseRemoved[action.phaseRemove] || 0) + n;
    }
    if (action.why) event(world, 'снято: ' + action.key + ' (' + action.why + ')');
  }
}

/*
  The plan of a build's crafts that counts on what the assemblers standing
  make meanwhile (their capacity over what is used, while the crafts run):
  the speedrunners' 'personal' assemblers of gears and cable feed the
  hand-crafts of a half-lane as they go. Two refinements of the time.
*/
function buildPlan(world, need) {
  let plan = craftPlan(world, need);
  if (plan.fail) return plan;
  const spare = {};
  for (const u of Object.values(world.units)) {
    if (u.count <= 0 || D.METHODS[u.method].kind !== 'craft') continue;
    spare[u.item] = (spare[u.item] || 0) + u.count * unitRate(u.method, u.item);
  }
  for (const item in spare) spare[item] = Math.max(0, spare[item] - (world.used[item] || 0)) / 60;
  for (let pass = 0; pass < 2; pass++) {
    const T = plan.craft + queueLeft(world);
    const incoming = {};
    for (const item in spare) incoming[item] = spare[item] * T;
    const next = craftPlan(world, need, false, incoming);
    if (next.fail) break;
    plan = next;
  }
  return plan;
}

// seconds of hand-crafting queued
function queueLeft(world) { return world.queue.reduce((a, q) => a + q.left, 0); }

function stepBot(world, dt, free, decide) {
  // the craft queue runs whatever the character does
  let craft = dt;
  while (craft > 1e-9 && world.queue.length > 0) {
    const q = world.queue[0];
    const spend = Math.min(craft, q.left);
    q.left -= spend;
    craft -= spend;
    world.crafting = (world.crafting || 0) + spend;
    if (q.left <= 1e-9) { world.queue.shift(); finish(world, q.action); }
  }
  stepRobots(world, dt);
  world.botTime.service = (world.botTime.service || 0) + dt * (1 - free);
  let left = dt * free;
  let guard = 0;
  while (left > 1e-9 && guard++ < 100) {
    if (!world.bot.action) {
      const action = decide(world);
      if (!action) { world.botTime.idle = (world.botTime.idle || 0) + left; return; }
      start(world, action);
      if (action.queued) continue;
    }
    const action = world.bot.action;
    const spend = Math.min(left, action.left);
    action.left -= spend;
    left -= spend;
    const kind = action.type === 'place' ? 'build' : action.type;
    world.botTime[kind] = (world.botTime[kind] || 0) + spend;
    if (action.left <= 1e-9) {
      world.bot.action = null;
      finish(world, action);
    }
  }
}

// Runs `world` for `minutes` in steps of `dt` seconds, calling
// `every(world)` every `everyMinutes`.
function run(world, decide, minutes, everyMinutes, every, dt = 1) {
  const end = world.t + minutes * 60;
  while (world.t < end - 1e-9) {
    const free = stepBase(world, dt);
    stepBot(world, dt, free, decide);
    const before = world.t;
    world.t += dt;
    // a record a minute, for comparing with the speedruns (chain-model --compare)
    if (!world.rollout && Math.floor(world.t / 60) > Math.floor(before / 60)) {
      const units = {};
      for (const u of Object.values(world.units)) units[u.method] = (units[u.method] || 0) + u.count;
      world.history = world.history || [];
      world.history.push({t: world.t, units, made: {...world.made}, packsUsed: {...world.packsUsed},
        connections: {...world.connections}});
    }
    if (world.stop) break;
    if (every && everyMinutes && Math.floor(world.t / (everyMinutes * 60)) > Math.floor(before / (everyMinutes * 60))) {
      every(world);
    }
  }
}

// A copy of `world` to run ahead without touching it (strategy search).
function clone(world) {
  const {onEvent, plan, ...rest} = world;
  const copy = structuredClone(rest);
  copy.onEvent = () => {};
  copy.events = [];
  return copy;
}

/*
  What the force has put into development, in plates and stone (the
  repo's Evaluation.invested): the buildings standing (exhausted drills
  too) and their hook-ups, the packs the labs took and the goal items that
  left the base, each at the raw cost of its recipes. {total, by: {item}}.
*/
function invested(world) {
  const raw = {};
  for (const u of Object.values(world.units)) {
    const n = u.count + (u.dead || 0);
    if (n <= 0) continue;
    const cost = D.METHODS[u.method].cost;
    for (const item in cost) rawCost(item, cost[item] * n, raw);
  }
  for (const item in world.connections) rawCost(item, world.connections[item], raw);
  for (const item in world.packsUsed) rawCost(item, world.packsUsed[item], raw);
  for (const item in world.delivered) rawCost(item, world.delivered[item], raw);
  let total = 0;
  for (const item of COUNTED) total += raw[item] || 0;
  return {total, by: raw};
}

module.exports = {buildPlan, setPrecraft, travel, player, visitMinutes, robotsReady, covered, pendingUnits, rname, laneOre, depth, techFor, unitRate, isServiced, methodUsable, rawCost, makeMap, distance, walk, placement,
  newWorld, event, unitKey, craftPlan, start, finish, complete, run, clone, invested, queueLeft};
