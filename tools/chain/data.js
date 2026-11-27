'use strict';
/*
  Data of the chain model (tools/chain-model.js).

  Recipes, technologies and the numbers of the machines come from the game
  itself: tools/chain/factorio-2.1.json, made by tools/chain/import.js from
  `factorio --dump-data` of Steam Factorio 2.1.24, base only - the whole
  tree, from the burner drill to the rocket silo. What is written here by
  hand: the methods (a building with what hooks it up: inserters, belts,
  pipes, a pole), the map, the speedruns' build orders and checkpoints.
  Simplified on purpose: one common stock (items and fluids) instead of
  belts, chests, pipes and tanks.
*/
const GAME = require('./factorio-2.1.json');

// Where one item has several recipes, the one the model makes it with.
// The oil products are made together (strategy.js oilBlock): advanced oil
// processing and cracking, or basic oil processing before it.
const RECIPE_CHOICE = {
  'solid-fuel': 'solid-fuel-from-light-oil',
  'heavy-oil': 'advanced-oil-processing',
  'light-oil': 'advanced-oil-processing',
  'petroleum-gas': 'advanced-oil-processing',
};
const OIL = ['heavy-oil', 'light-oil', 'petroleum-gas'];

/*
  RECIPES: by recipe name, and by product for every product a recipe of
  another name makes (RECIPE_CHOICE first). {name, time, ingredients:
  {item = n}, products: {item = n}, results: n of the main product (1 for a
  recipe of several products), main, category, fluids: Set}.
*/
const RECIPES = {};
const FLUIDS = new Set();
function shape(name, r) {
  const ingredients = {}, products = {}, fluids = new Set();
  for (const x of r.ingredients) { ingredients[x.name] = (ingredients[x.name] || 0) + x.amount; if (x.fluid) fluids.add(x.name); }
  for (const x of r.results) { products[x.name] = (products[x.name] || 0) + x.amount; if (x.fluid) fluids.add(x.name); }
  for (const f of fluids) FLUIDS.add(f);
  const main = r.main || (r.results.length === 1 ? r.results[0].name : null);
  return {name, time: r.time, ingredients, products, results: main ? products[main] : 1, main, category: r.category, fluids};
}
for (const name in GAME.recipes) RECIPES[name] = shape(name, GAME.recipes[name]);
for (const item in RECIPE_CHOICE) RECIPES[item] = RECIPES[RECIPE_CHOICE[item]];
for (const name in GAME.recipes) {
  const r = RECIPES[name];
  if (r.main && !RECIPES[r.main]) RECIPES[r.main] = r;
}
FLUIDS.add('water');
FLUIDS.add('crude-oil');

// enabled at the start of a game (recipe names)
const START_RECIPES = Object.keys(GAME.recipes).filter(n => GAME.recipes[n].enabled);

/*
  TECHS: {prerequisites, unlocks: [recipe], trigger: {item, count} | {mine:
  [entity]} | none, count, time, packs: {pack = n}} - every technology but
  the infinite ones and those a rocket launch triggers (space science).
*/
const TECHS = {};
for (const name in GAME.technologies) {
  const t = GAME.technologies[name];
  if (t.infinite || (t.trigger && t.trigger.other)) continue;
  TECHS[name] = t;
}
for (const name in TECHS) TECHS[name].prerequisites = TECHS[name].prerequisites.filter(p => TECHS[p]);

const MACHINES = GAME.machines;
const machine = (name, field) => MACHINES[name][field];
// coal a minute a burner of `kw` burns (4 MJ a coal)
const coal = (kw) => kw * 60 / 4000;
const INSERTER_KW = 13.2;

// what the character mines by hand, a second (mining time 1 at hand speed
// 0.5; a tree takes 0.55 s, 1.1 s by hand, for 4 wood: 3 a second with the
// steps between trees, trees.lua)
const HAND_MINE = {'iron-ore': 0.5, 'copper-ore': 0.5, coal: 0.5, stone: 0.5, wood: 3};
// what drills mine (wood only by hand; crude oil by pumpjacks, water by pumps)
const ORES = ['iron-ore', 'copper-ore', 'coal', 'stone'];

/*
  Methods: how an item gets made, by a building and what hooks it up.
   - kind: mine (an ore, crude oil, water), smelt, craft, research (labs), power (steam)
   - speed: mining speed (ore a second) or crafting speed; rate: a minute, for pumps
   - resources: what a mining method mines (default ORES)
   - coal: coal a minute at full work (burners; 4 MJ a coal)
   - kw: electricity at full work, inserters included (13.2 kW each)
   - serviced: the bot refuels it and empties it (a burner standing alone)
   - needs: recipes that must be unlocked besides the building's
   - cost: what one unit takes to build; hook: what hooks a far patch up (a
     tile of it a tile of distance)
  Speeds and energy are the game's (MACHINES); the hook-ups are guesses.
*/
const assembler = (building, inserters) => ({kind: 'craft', building, speed: machine(building, 'crafting_speed'),
  kw: machine(building, 'energy_usage') + inserters * INSERTER_KW, categories: machine(building, 'crafting_categories'),
  needs: ['inserter', 'small-electric-pole'],
  cost: {[building]: 1, inserter: inserters, 'small-electric-pole': 1}});
const METHODS = {
  'burner-drill': {kind: 'mine', building: 'burner-mining-drill', speed: machine('burner-mining-drill', 'mining_speed'),
    coal: coal(machine('burner-mining-drill', 'energy_usage')), serviced: true, cost: {'burner-mining-drill': 1}},
  'electric-drill': {kind: 'mine', building: 'electric-mining-drill', speed: machine('electric-mining-drill', 'mining_speed'),
    kw: machine('electric-mining-drill', 'energy_usage'), needs: ['small-electric-pole'],
    cost: {'electric-mining-drill': 1, 'transport-belt': 2, 'small-electric-pole': 1}, hook: 'transport-belt'},
  // a pumpjack on a well: 10 crude oil a second at 100 % yield (D.MAP.oilYield)
  'pumpjack': {kind: 'mine', building: 'pumpjack', resources: ['crude-oil'], kw: machine('pumpjack', 'energy_usage'),
    needs: ['small-electric-pole'], cost: {pumpjack: 1, pipe: 5, 'small-electric-pole': 1}, hook: 'pipe'},
  // an offshore pump: 1200 water a second, no power
  'water-pump': {kind: 'mine', building: 'offshore-pump', resources: ['water'],
    rate: machine('offshore-pump', 'pumping_speed') * 60 * 60, cost: {'offshore-pump': 1, pipe: 10}},
  'stone-furnace': {kind: 'smelt', building: 'stone-furnace', speed: machine('stone-furnace', 'crafting_speed'),
    coal: coal(machine('stone-furnace', 'energy_usage')), serviced: true, cost: {'stone-furnace': 1}},
  // on a belt with inserters, coal coming on the belt: no walks for the bot
  'furnace-line': {kind: 'smelt', building: 'stone-furnace', speed: machine('stone-furnace', 'crafting_speed'),
    coal: coal(machine('stone-furnace', 'energy_usage')), kw: 2 * INSERTER_KW, needs: ['inserter', 'small-electric-pole'],
    cost: {'stone-furnace': 1, inserter: 2, 'transport-belt': 2, 'small-electric-pole': 1}},
  'steel-furnace-line': {kind: 'smelt', building: 'steel-furnace', speed: machine('steel-furnace', 'crafting_speed'),
    coal: coal(machine('steel-furnace', 'energy_usage')), kw: 2 * INSERTER_KW, needs: ['inserter', 'small-electric-pole'],
    cost: {'steel-furnace': 1, inserter: 2, 'transport-belt': 2, 'small-electric-pole': 1}},
  'electric-furnace-line': {kind: 'smelt', building: 'electric-furnace', speed: machine('electric-furnace', 'crafting_speed'),
    kw: machine('electric-furnace', 'energy_usage') + 2 * INSERTER_KW, needs: ['inserter', 'small-electric-pole'],
    cost: {'electric-furnace': 1, inserter: 2, 'transport-belt': 2, 'small-electric-pole': 1}},
  'assembler': assembler('assembling-machine-1', 2),
  'assembler-2': assembler('assembling-machine-2', 2),
  'assembler-3': assembler('assembling-machine-3', 2),
  'chem-plant': {...assembler('chemical-plant', 1), cost: {'chemical-plant': 1, inserter: 1, pipe: 5, 'small-electric-pole': 1}},
  'refinery': {...assembler('oil-refinery', 0), cost: {'oil-refinery': 1, pipe: 10, 'small-electric-pole': 1}},
  'silo': {...assembler('rocket-silo', 6), cost: {'rocket-silo': 1, inserter: 6, 'small-electric-pole': 2}},
  'hand': {kind: 'craft', hand: true, categories: ['crafting']},
  'lab': {kind: 'research', building: 'lab', speed: machine('lab', 'researching_speed'),
    kw: machine('lab', 'energy_usage') + INSERTER_KW, needs: ['inserter', 'small-electric-pole'],
    cost: {lab: 1, inserter: 1, 'small-electric-pole': 1}},
  // a boiler (1.8 MW) and the two engines it feeds: 27 coal a minute at
  // full load; the bot feeds the boiler until an inserter can
  'steam': {kind: 'power', building: 'steam-engine', mw: 1.8, coal: coal(1800), needs: ['boiler', 'offshore-pump', 'small-electric-pole'],
    cost: {boiler: 1, 'steam-engine': 2, 'offshore-pump': 1, pipe: 5, 'small-electric-pole': 1}},
};

/*
  The speedruns' half-lane (Zaspar's 2.x guide, slides 13-15; the 2.0.77
  saves put 15-16 electric drills down at 12-16 minutes): 15 electric drills
  onto one side of a belt, 24 stone furnaces taking from it, coal from a
  chest the bot fills about every 50 minutes (1600 coal). It smelts on its
  patch: plates straight from the ore, 450 a minute (15 x 30 ore, 24 x 18.75
  plates). Counted as one unit that mines and smelts; 48 inserters, belts
  along the drills, the furnaces and the coal (150; DerekMacIntyre's save
  has about 270 belts a lane by minute 30), poles; the plates go to the base
  on a belt of their own (sim.js placement).
*/
METHODS.lane = {kind: 'lane', building: 'electric-mining-drill', drills: 15, rate: 450, coal: 24 * 1.35,
  kw: 15 * 90 + 48 * 13.2, needs: ['inserter', 'small-electric-pole', 'stone-furnace'], hook: 'transport-belt',
  cost: {'electric-mining-drill': 15, 'stone-furnace': 24, inserter: 48, 'transport-belt': 150, 'small-electric-pole': 12}};

/*
  A roboport (--robots, sim.js robot builds): the construction robots of
  its network build what the bot puts down as a blueprint from the map
  view (2.x remote view). The bot places it by hand, with the first build
  where it stands; it makes nothing (unit item 'robots'). Its draw is a
  guess: 50 kW of its own and the robots it charges.
*/
METHODS.roboport = {kind: 'robots', building: 'roboport', kw: 200, needs: ['small-electric-pole'],
  cost: {roboport: 1}};

// the method to use first, if it can be used (a lane only for a large
// shortfall: strategy.js laneShare); a craft method only for the recipe
// categories it makes
const PREFER = {
  mine: ['electric-drill', 'burner-drill', 'pumpjack', 'water-pump'],
  smelt: ['lane', 'electric-furnace-line', 'steel-furnace-line', 'furnace-line', 'stone-furnace'],
  craft: ['assembler-3', 'assembler-2', 'assembler', 'chem-plant', 'refinery', 'silo', 'hand'],
};

// the rocket: parts the silo builds before it launches
const ROCKET_PARTS = machine('rocket-silo', 'rocket_parts_required');

/*
  Build orders of the speedruns, as data (--recipes speedrun | zaspar |
  derek): the research queue of Zaspar's guide and phases, each built in
  full once its condition holds ('after': a technology researched; none:
  from the start), one after the other, before the strategy's own choice;
  what can't be built yet doesn't hold the next phase up and is built when
  it can. Past the last phase the strategy decides alone.
*/
// a phase: [method, item, count] each
// `remove`: burner drills the phase picks up (as the saves show them gone), all of them: 'all'
const phase = (name, after, units, remove = 0) => ({name, after, remove,
  units: units.map(([method, item, count]) => ({method, item, count}))});
const A = 'assembler', ED = 'electric-drill', BD = 'burner-drill', SF = 'stone-furnace', FL = 'furnace-line';

/*
  The build orders of the two 2.0.77 saves, phase by phase, from what stood
  in them every 2 minutes (tools/dump-save.ps1 → tools/chain/speedruns):
  stone furnaces beyond the half-lanes' 24 are furnace lines, electric
  drills beyond the lanes' 15 stand alone; what the assemblers made is a
  guess from the items made and Zaspar's guide (slides 10-19). The burners'
  order, the first station and lab: from the replays' logs.
*/
function zaspar() {
  return [
    // the burners in the order of the replay (speedruns/*-actions.jsonl): iron
    // first - its plates double the drills every few minutes -, then coal,
    // copper and stone last (built evenly together, copper and coal came in
    // the first minutes and iron made a third of the replay's 2-6 min)
    phase('горелки: железо (4)', null, [[BD, 'iron-ore', 15], [SF, 'iron-plate', 16]]),
    phase('горелки: уголь (5)', null, [[BD, 'coal', 24]]),
    phase('горелки: медь и камень (6)', null, [[BD, 'copper-ore', 8], [SF, 'copper-plate', 8], [BD, 'stone', 4]]),
    // the replay: pump, boiler and engine at 6.3, the lab at 6.7, all crafted at 4-6 min
    phase('станция и лаборатория (7)', null, [['steam', 'power', 1], ['lab', 'research', 1]]),
    // slide 12: 2 assemblers on gears and 2 on cable 'personal', the rest on red packs
    phase('мини-наука (10)', 'automation', [[A, 'iron-gear-wheel', 2], [A, 'copper-cable', 2],
      [A, 'automation-science-pack', 3], ['steam', 'power', 3], ['lab', 'research', 2]]),
    phase('полуполоса железа (12)', 'electric-mining-drill', [['lane', 'iron-plate', 1]]),
    phase('молл 1 (14)', 'electric-mining-drill', [[A, 'iron-gear-wheel', 2], [A, 'transport-belt', 2], [A, 'inserter', 2],
      [A, 'automation-science-pack', 3], [A, 'copper-cable', 2], [A, 'electronic-circuit', 2], [ED, 'coal', 8],
      [FL, 'iron-plate', 12]]),
    phase('станция 8 (16)', 'electric-mining-drill', [['steam', 'power', 4], [ED, 'coal', 7], [ED, 'stone', 8]]),
    phase('полуполоса меди (18)', 'electric-mining-drill', [['lane', 'copper-plate', 1], [A, 'copper-cable', 4],
      [A, 'electronic-circuit', 3]]),
    phase('станция 14 (22)', 'electric-mining-drill', [['steam', 'power', 6], [ED, 'iron-ore', 27], [FL, 'iron-plate', 6]]),
    phase('железо (28)', 'electric-mining-drill', [['lane', 'iron-plate', 2], [ED, 'iron-ore', 30], [ED, 'copper-ore', 21],
      [A, 'iron-gear-wheel', 1], [A, 'inserter', 2], [A, 'transport-belt', 2]], 32),
    // slide 19: 10 assemblers of red and 12 of green packs, 32 labs
    phase('лаборатории (38)', 'logistic-science-pack', [['steam', 'power', 18], ['lab', 'research', 32],
      [A, 'automation-science-pack', 7], [A, 'logistic-science-pack', 12], [A, 'iron-gear-wheel', 2], [A, 'inserter', 4],
      [A, 'transport-belt', 2], [A, 'electronic-circuit', 6], [A, 'copper-cable', 6], [FL, 'iron-plate', 60],
      [FL, 'copper-plate', 40], [ED, 'coal', 13], [ED, 'iron-ore', 20], [ED, 'copper-ore', 10]], 'all'),
  ];
}

// DerekMacIntyre's game (tools/chain/speedruns/derek-3-28.json): the same
// guide, fewer burners, the station and the lanes later and smaller
function derek() {
  return [
    // the replay: iron first, then coal, copper and stone together (3-5 min)
    phase('горелки: железо (3)', null, [[BD, 'iron-ore', 14], [SF, 'iron-plate', 14]]),
    phase('горелки: уголь, медь и камень (6)', null, [[BD, 'coal', 20], [BD, 'copper-ore', 6], [SF, 'copper-plate', 6],
      [BD, 'stone', 4]]),
    // the replay: the station at 6.1-6.3, the lab at 6.5
    phase('станция и лаборатория (7)', null, [['steam', 'power', 1], ['lab', 'research', 1]]),
    phase('мини-наука (10–12)', 'automation', [[A, 'iron-gear-wheel', 2], [A, 'copper-cable', 2],
      [A, 'automation-science-pack', 3], ['steam', 'power', 2], ['lab', 'research', 2]]),
    phase('полуполоса железа (14)', 'electric-mining-drill', [['lane', 'iron-plate', 1]]),
    phase('молл 1 (16)', 'electric-mining-drill', [[A, 'iron-gear-wheel', 2], [A, 'transport-belt', 1], [A, 'inserter', 1]]),
    phase('станция 8 (18)', 'electric-mining-drill', [['steam', 'power', 5]]),
    phase('полуполоса меди (22)', 'electric-mining-drill', [['lane', 'copper-plate', 1], [A, 'copper-cable', 4],
      [A, 'electronic-circuit', 3], [A, 'automation-science-pack', 1]]),
    phase('железо и уголь (28)', 'electric-mining-drill', [['lane', 'iron-plate', 1], [ED, 'coal', 15]]),
    phase('больше пластин (38)', 'electric-mining-drill', [['lane', 'iron-plate', 1], ['lane', 'copper-plate', 1],
      ['steam', 'power', 2], [A, 'iron-gear-wheel', 2], [A, 'inserter', 2], [A, 'transport-belt', 1],
      [A, 'electronic-circuit', 3], [A, 'copper-cable', 2]], 7),
    phase('лаборатории (48)', 'logistic-science-pack', [['lab', 'research', 29], [A, 'logistic-science-pack', 12],
      [A, 'automation-science-pack', 6], [A, 'copper-cable', 4], [A, 'electronic-circuit', 4], [A, 'pipe', 2],
      // the furnace lines with the drills that feed them
      [A, 'iron-gear-wheel', 1], [ED, 'coal', 4], [ED, 'iron-ore', 11], [FL, 'iron-plate', 18]]),
    phase('станция 30 (58)', 'logistic-science-pack', [['steam', 'power', 20], ['lane', 'iron-plate', 2],
      ['lane', 'copper-plate', 1], [ED, 'coal', 16]], 20),
  ];
}

const RECIPE_SETS = {
  speedrun: {
   // the research queue of Zaspar's guide, slide by slide (11-48); names
   // the game hasn't are left out; the rest after it in the order of TECHS
   research: ['automation', 'electric-mining-drill', 'gun-turret', 'logistics', 'fast-inserter', 'steel-processing',
     'logistic-science-pack', 'military', 'heavy-armor', 'radar', 'stone-wall', 'military-2',
     'advanced-material-processing', 'automation-2', 'toolbelt', 'engine', 'logistics-2', 'automobilism',
     'fluid-handling', 'oil-processing', 'military-science-pack', 'research-speed-1', 'research-speed-2',
     'plastics', 'sulfur-processing', 'advanced-circuit', 'chemical-science-pack', 'modules', 'productivity-module',
     'speed-module', 'battery', 'explosives', 'advanced-oil-processing', 'lubricant', 'electric-engine', 'robotics',
     'construction-robotics', 'worker-robots-speed-1', 'worker-robots-speed-2', 'land-mine', 'mining-productivity-1',
     'cliff-explosives', 'low-density-structure', 'processing-unit', 'railway', 'advanced-material-processing-2',
     'production-science-pack', 'utility-science-pack', 'flammables', 'rocket-fuel', 'speed-module-2',
     'productivity-module-2', 'concrete', 'circuit-network', 'electric-energy-distribution-1',
     'electric-energy-accumulators', 'solar-energy', 'effect-transmission', 'productivity-module-3', 'speed-module-3',
     'rocket-silo'],
   // Zaspar's own game (tools/chain/speedruns/zaspar-1-59.json, the minute
   // each phase stood by in brackets)
   phases: zaspar(),
  },
};
RECIPE_SETS.zaspar = RECIPE_SETS.speedrun;
RECIPE_SETS.derek = {research: RECIPE_SETS.speedrun.research, phases: derek()};

/*
  What the speedruns did, for chain-model --compare: [1:59 by Zaspar, 3:28 by
  DerekMacIntyre]. Times and counts from the replays' logs, tick by tick
  (tools/replay-log.lua, speedruns/*-actions.jsonl), rates from the saves'
  statistics (compare.js upTo); before the logs every value read off the
  saves was 2 minutes late.
   - at: the minute something first stood or was made
   - count: how many stood at minute `minute`
   - rate: plates a minute made between minutes `from` and `to`
*/
const SPEEDRUN_REFERENCE = [
  {name: 'буров на угле к 8-й мин', count: 'burner-drill', minute: 8, values: [52, 44]},
  {name: 'каменных печей к 8-й мин', count: 'stone-furnace', minute: 8, values: [24, 20]},
  {name: 'станция (первый бойлер), мин', at: 'build:steam', values: [6.3, 6.2]},
  {name: 'красные колбы в лабораториях, мин', at: 'research:automation-science-pack', values: [6.8, 6.8]},
  {name: 'первые автоматы, мин', at: 'build:assembler', values: [8.5, 9]},
  {name: 'первые электробуры, мин', at: 'build:electric-drill|lane', values: [10.6, 13.6]},
  {name: 'бойлеров к 12-й мин', count: 'steam', minute: 12, values: [4, 3]},
  {name: 'бойлеров к 14-й мин', count: 'steam', minute: 14, values: [4, 3]},
  {name: 'бойлеров к 18-й мин', count: 'steam', minute: 18, values: [8, 8]},
  {name: 'бойлеров к 20-й мин', count: 'steam', minute: 20, values: [8, 8]},
  {name: 'бойлеров к 24-й мин', count: 'steam', minute: 24, values: [14, 8]},
  {name: 'железных пластин/мин, 10–20-я мин', rate: 'iron-plate', from: 10, to: 20, values: [744, 431]},
  {name: 'железных пластин/мин, 20–30-я мин', rate: 'iron-plate', from: 20, to: 30, values: [1606, 600]},
  {name: 'зелёные колбы, мин', at: 'made:logistic-science-pack', values: [31, 45]},
  {name: 'стальные печи, мин', at: 'build:steel-furnace-line', values: [41.9, 65]},
  {name: 'нефть (качалки), мин', at: 'build:pumpjack', values: [47.6, 70.9]},
  {name: 'синие колбы, мин', at: 'made:chemical-science-pack', values: [59, 91]},
  {name: 'фиолетовые колбы, мин', at: 'made:production-science-pack', values: [97, 159]},
  {name: 'жёлтые колбы, мин', at: 'made:utility-science-pack', values: [103, 167]},
  {name: 'ракетная шахта, мин', at: 'build:silo', values: [114.8, 202.5]},
  {name: 'запуск ракеты, мин', at: 'launch', values: [118.5, 204.4]},
];

// the freeplay start (pistol and ammo left out)
const START_STOCK = {'iron-plate': 8, wood: 1, 'burner-mining-drill': 1, 'stone-furnace': 1};

/*
  The map (tools/chain/sim.js makeMap): ore patches at distances from the
  middle of the base, generated from a seed. A drill owns `owned` tiles of
  its patch (a burner drill mines 2x2, electric drills stand 3 apart); the
  bot builds from the near edge inwards, as the real bot does (the nearest
  ore tile), and a patch is richest in its middle, so the first drills run
  dry first: a slot k of n holds owned x richness x (EDGE + (2 - 2 EDGE) k/(n-1)).
  The bot walks from where it is to where it acts next, by the base (the
  map knows only distances from the base); the next building where it
  stands is stepTiles away.
*/
const MAP = {
  walkSpeed: 9,          // tiles a second (running speed 0.15 a tick)
  baseWalk: 8,           // tiles to a building of the base
  stepTiles: 4,          // to the next building where the bot stands
  poleReach: 7,          // small poles (wire reach 7.5) a tile of line
  owned: {'burner-drill': 4, 'electric-drill': 9, pumpjack: 1},
  edge: 0.2,
  // crude oil: a pumpjack a well, wells never run dry in the model; the
  // yield of a well (Zaspar picks maps with ~1600 % on ~12 pumpjacks)
  oilYield: 1.3,
  patches: {
    'iron-ore': [{count: 1, distance: [20, 60], tiles: [300, 600], richness: [400, 800]},
                 {count: 3, distance: [150, 400], tiles: [600, 1500], richness: [600, 1200]}],
    'copper-ore': [{count: 1, distance: [20, 70], tiles: [200, 500], richness: [400, 800]},
                   {count: 3, distance: [150, 400], tiles: [500, 1200], richness: [600, 1200]}],
    'coal': [{count: 1, distance: [15, 60], tiles: [150, 400], richness: [400, 800]},
             {count: 3, distance: [150, 400], tiles: [400, 1000], richness: [600, 1200]}],
    'stone': [{count: 1, distance: [20, 80], tiles: [80, 200], richness: [400, 800]},
              {count: 2, distance: [150, 400], tiles: [300, 800], richness: [600, 1200]}],
    // oil fields: `tiles` are wells
    'crude-oil': [{count: 2, distance: [150, 400], tiles: [5, 9], richness: [1e12, 1e12]}],
  },
  lake: [20, 90],        // the steam engines stand by the water
  trees: [5, 20],        // wood
  // rocks near the start (the speedruns' first stone and coal): a huge rock
  // takes 3 s of mining (6 s at the character's 0.5) for 24-50 stone and
  // 24-50 coal, a big one 2 s (4 s) for 19-25 stone (decoratives.lua); half
  // of each, a hop of about 10 tiles between them
  rocks: {count: [8, 20], distance: [10, 50], seconds: 5 + 10 / 9, yield: {stone: (37 + 22) / 2, coal: 37 / 2}},
  // construction robots (--robots): a robot flies 0.06 tiles a tick (3.6 a
  // second, the speed researches left out) from the network's storage in
  // the base to the building and back, at least robotBase tiles each way,
  // robotOverhead for charging; a roboport covers about roboportBuildings
  // units of the base (its 110 x 110 construction area) and a patch or the
  // lake (placed by hand with the first build there, from roboportStock
  // made ahead); the bot puts a blueprint down in ghostSeconds without walking,
  // once it has robotsMin robots, with no more than robotJobs builds
  // waiting for robots and robotQueue seconds in its craft queue
  robotSpeed: 3.6,
  robotBase: 30,
  robotOverhead: 1.25,
  roboportBuildings: 80,
  ghostSeconds: 3,
  robotsMin: 10,
  robotJobs: 10,
  robotQueue: 60,
  roboportStock: 1,      // roboports kept in hand for the next places
  robotMinutes: 20,      // robots and roboports wanted are made over this long (few assemblers of frames)
};

/*
  Who plays (--player): how long what the character does by hand takes,
  besides walking. A burner standing alone (sim.js service) is visited
  when it has burnt the coal put into it or its output is full, whichever
  comes first; the walk to a place is paid as often as its most pressing
  burner asks.
   - placeSeconds: to place a building
   - visitSeconds: at a burner to refuel and empty it
   - fuelLoad: coal put into a burner a visit (a burner drill burns 2.25 a
     minute, a stone furnace 1.35)
   - furnaceHolds: plates a stone furnace's output holds before it stands
     (100 in the game)
   - coalMinutes: how often drills on coal, feeding each other in a ring
     (the bot's CoalRing4, the speedruns' pairs), are emptied
   - powerMinutes: how often boilers fed by hand are refuelled
   - walkScale: what a walk costs against the map's distances (default 1)
   - woodBatch: wood chopped a trip to the trees (default 25; the
     speedrunners chop a pile at once)
  'bot' is the pace the model always had (every burner about every 5
  minutes, 2 s at it); 'speedrun' (Zaspar) and 'derek' are fitted by
  tools/chain/fit.js --run X --map to their runs up to minute 30, against
  the replays' timing (2026-11-27). Both walk less than the model's paths
  say (walkScale 0.3 and 0.5): the model's walks are longer than theirs.
*/
const PLAYERS = {
  bot: {placeSeconds: 1, visitSeconds: 2, fuelLoad: 11, furnaceHolds: 100, coalMinutes: 5, powerMinutes: 5},
  speedrun: {placeSeconds: 0.5, visitSeconds: 0.3, fuelLoad: 25, furnaceHolds: 100, coalMinutes: 30, powerMinutes: 5,
    woodBatch: 100, walkScale: 0.3},
  derek: {placeSeconds: 1, visitSeconds: 1, fuelLoad: 25, furnaceHolds: 100, coalMinutes: 30, powerMinutes: 5,
    woodBatch: 100, walkScale: 0.5},
};

module.exports = {RECIPES, START_RECIPES, TECHS, HAND_MINE, ORES, METHODS, PREFER, START_STOCK, MAP, RECIPE_SETS,
  SPEEDRUN_REFERENCE, OIL, FLUIDS, MACHINES, ROCKET_PARTS, PLAYERS};
