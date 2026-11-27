#!/usr/bin/env node
'use strict';
/*
  Fits a player of the chain model (D.PLAYERS) to the speedruns' saves:
  every combination of the values below is played on a few maps along the
  speedrun's build order (--recipes speedrun, the rocket as the goal) for
  as long as the checkpoints take, and the combinations are ranked by the
  mean error of tools/chain/compare.js over the checkpoints up to --upto.

  With --run, one speedrun: its build order (D.RECIPE_SETS) and the error
  against its own save (compare.js runScore); with --map, on its own map
  (runmap.js: one map, so --seeds 1 is enough).

  node tools/chain/fit.js [--run zaspar|derek [--map]] [--teleport] [--research 5] [--seeds 1,2,3,4] [--upto 30] [--base bot] [--top 10]
                          [--grid "placeSeconds=0.5,1;visitSeconds=0.5,1,2"]
*/
const D = require('./data');
const S = require('./sim');
const Strategy = require('./strategy');
const {compareScore, runScore, RUNS} = require('./compare');
const {runMap} = require('./runmap');

const GRID = {
  placeSeconds: [0.3, 0.5, 1],
  visitSeconds: [0.5, 1, 2],
  fuelLoad: [11, 25, 50],
  coalMinutes: [5, 15, 30],
};

function parse(argv) {
  const args = {seeds: [1, 2, 3, 4], upTo: 30, base: 'bot', top: 10, grid: GRID};
  for (let i = 2; i < argv.length; i++) {
    const a = argv[i], value = () => argv[++i];
    if (a === '--run') args.run = value();
    else if (a === '--teleport') args.teleport = true;
    else if (a === '--map') args.map = true;
    else if (a === '--research') args.research = Number(value());
    else if (a === '--seeds') args.seeds = value().split(',').map(Number);
    else if (a === '--upto') args.upTo = Number(value());
    else if (a === '--base') args.base = value();
    else if (a === '--top') args.top = Number(value());
    else if (a === '--grid') {
      args.grid = {};
      for (const part of value().split(';')) {
        const [k, v] = part.split('=');
        args.grid[k] = v.split(',').map(Number);
      }
    } else { console.error('unknown argument ' + a); process.exit(2); }
  }
  return args;
}

function combinations(grid) {
  let list = [{}];
  for (const k in grid) list = list.flatMap(c => grid[k].map(v => ({...c, [k]: v})));
  return list;
}

function score(player, args, road) {
  D.PLAYERS.fit = player;
  const options = {...Strategy.DEFAULTS, recipes: args.run ? RUNS[args.run].set : 'speedrun', player: 'fit',
    teleport: !!args.teleport, ...(args.research ? {researchMinutes: args.research} : {})};
  let sum = 0;
  for (const seed of args.seeds) {
    const map = args.map && args.run ? runMap(require(RUNS[args.run].file), seed) : null;
    const world = S.newWorld({roadmap: road, seed, map, goals: [{item: 'rocket-part', rate: 5}]});
    world.options = options;
    S.run(world, Strategy.decide, args.upTo + 1, 0, null);
    sum += args.run ? runScore(world, args.run, args.upTo).score : compareScore(world, args.upTo).score;
  }
  return sum / args.seeds.length;
}

function main() {
  const args = parse(process.argv);
  const set = D.RECIPE_SETS[args.run ? RUNS[args.run].set : 'speedrun'];
  const road = Strategy.roadmap([{item: 'rocket-part', rate: 5}], set.research);
  const base = D.PLAYERS[args.base];
  const started = Date.now();
  const results = combinations(args.grid).map(c => ({c, score: score({...base, ...c}, args, road)}));
  results.sort((a, b) => a.score - b.score);
  console.log((args.run ? 'ошибка против ' + RUNS[args.run].name : 'ошибка сверки') + ' до ' + args.upTo + '-й мин, карты ' + args.seeds.join(',') + ', от профиля ' + args.base +
    ': ' + num(score(base, args, road)) + '; ' + results.length + ' сочетаний за ' + Math.round((Date.now() - started) / 1000) + ' с');
  for (const r of results.slice(0, args.top)) {
    console.log('  ' + num(r.score) + '  ' + Object.keys(r.c).map(k => k + '=' + r.c[k]).join(' '));
  }
}

const num = (x) => x.toFixed(3);

main();
