'use strict';
/*
  The map of a speedrun's save (tools/dump-save.ps1, `map`) as the chain
  model's map (sim.js makeMap's shape): the chunks of each resource joined
  into patches (neighbouring chunks, diagonals too), what was mined in the
  game given back to the patches its drills mined it from (the replay's
  log; else the drills standing at the end), a drill's ore the mean of its
  tiles (no thin edge: RUN_EDGE), the
  places with coordinates (tiles from the spawn) so the bot walks straight
  between them, not by the base (sim.js travel).

   - a patch: {id, resource, distance (to its nearest chunk), tiles, richness
     (amount a tile), x, y (that nearest chunk), cx, cy (its middle)}; crude
     oil: a well a tile, richness its yield (300000 = 100 %)
   - the lake: the offshore pump nearest the spawn; trees: the nearest chunk
     with TREES trees or more; rocks: those left at the end within ROCKS_RADIUS

  node tools/chain/runmap.js zaspar|derek   prints the patches
*/
const TREES = 30;
const ROCKS_RADIUS = 200;
const CRUDE_NORMAL = 300000;
// a drill's ore from the edge of a patch (sim.js nextDeposit, D.MAP.edge 0.2:
// the bot builds from the near edge inwards): the speedrunners put theirs
// over the body of the patch, so a drill gets its tiles' mean
const RUN_EDGE = 1;
// mining speeds (ore a second) of the drills in the log
const SPEED = {'burner-mining-drill': 0.25, 'electric-mining-drill': 0.5};

/*
  Every drill of a replay's log (tools/replay-log.lua, `o` its resource):
  where it stood and how much it could have mined there - its speed for as
  long as it stood, from its build to its pick-up or the save (`endTick`).
  Robots' builds count; what robots took down isn't logged, so those stand
  to the end.
*/
function drillMining(log, endTick) {
  const standing = new Map();
  const out = [];
  for (const e of log) {
    if ((e.k === 'build' || e.k === 'robot') && SPEED[e.n] && e.o) {
      const d = {x: e.p[0], y: e.p[1], ore: e.o, speed: SPEED[e.n], from: e.t, to: endTick};
      standing.set(e.n + '@' + e.p.join(','), d);
      out.push(d);
    } else if (e.k === 'pick' && SPEED[e.n]) {
      const key = e.n + '@' + e.p.join(',');
      const d = standing.get(key);
      if (d) { d.to = e.t; standing.delete(key); }
    }
  }
  for (const d of out) d.mined = d.speed * Math.max(0, d.to - d.from) / 60;
  return out;
}

// the map of a speedrun (compare.js RUNS name): its save's dump and, where
// there is one, its replay's log
function runMapOf(name, seed) {
  const {RUNS, loadRun} = require('./compare');
  const fs = require('fs');
  const path = require('path');
  const file = path.join(__dirname, RUNS[name].file.replace(/\.json$/, '-actions.jsonl'));
  const log = fs.existsSync(file) ? fs.readFileSync(file, 'utf8').trim().split('\n').map(l => JSON.parse(l)) : null;
  return runMap(loadRun(name), seed, log);
}

function runMap(dump, seed, log) {
  const m = dump.map;
  const sx = m.spawn.x, sy = m.spawn.y;
  const centre = (c) => ({x: c.x * 32 + 16 - sx, y: c.y * 32 + 16 - sy});
  const dist = (p) => Math.round(Math.hypot(p.x, p.y));
  // chunks of each resource, joined
  const byRes = {};
  for (const c of m.chunks) for (const r in c.res) (byRes[r] = byRes[r] || []).push({c, ...c.res[r]});
  const patches = [];
  for (const resource in byRes) {
    const left = new Map(byRes[resource].map(e => [e.c.x + ',' + e.c.y, e]));
    const found = [];
    while (left.size > 0) {
      const [k0, e0] = left.entries().next().value;
      left.delete(k0);
      const group = [e0], stack = [e0];
      while (stack.length) {
        const e = stack.pop();
        for (let dx = -1; dx <= 1; dx++) for (let dy = -1; dy <= 1; dy++) {
          const k = (e.c.x + dx) + ',' + (e.c.y + dy);
          if (left.has(k)) { const n = left.get(k); left.delete(k); group.push(n); stack.push(n); }
        }
      }
      let tiles = 0, amount = 0, wx = 0, wy = 0, near = null;
      for (const e of group) {
        const p = centre(e.c);
        tiles += e.tiles; amount += e.amount; wx += p.x * e.tiles; wy += p.y * e.tiles;
        if (!near || dist(p) < dist(near)) near = p;
      }
      found.push({resource, tiles, amount, x: near.x, y: near.y, cx: Math.round(wx / tiles), cy: Math.round(wy / tiles),
        chunks: new Set(group.map(e => e.c.x + ',' + e.c.y))});
    }
    found.sort((a, b) => dist(a) - dist(b));
    found.forEach((p, i) => { p.id = resource + '#' + (i + 1); });
    patches.push(...found);
  }
  // what was mined, back to the patches: by the replay's log (`log`), as
  // each patch's drills mined - every drill's speed for as long as it
  // stood there -; without it, by the drills standing on each at the end
  // (nearest patch of the ore if none), which gives the start patches
  // nothing back (their burners are gone by then)
  const mining = log ? drillMining(log, dump.tick) : null;
  const chunkOf = (x, y) => Math.floor(x / 32) + ',' + Math.floor(y / 32);
  for (const resource in byRes) {
    const made = (dump.made[resource] || []).reduce((a, b) => a + b, 0);
    if (resource === 'crude-oil' || made <= 0) continue;
    const own = patches.filter(p => p.resource === resource);
    const drills = own.map(p => mining ?
      mining.filter(d => d.ore === resource && p.chunks.has(chunkOf(d.x, d.y))).reduce((a, d) => a + d.mined, 0) :
      m.drills.filter(d => d.target === resource && p.chunks.has(chunkOf(d.x, d.y))).length);
    const total = drills.reduce((a, b) => a + b, 0);
    // the tiles mined out are gone from the map: back too, at what a tile held
    own.forEach((p, i) => {
      const back = total > 0 ? made * drills[i] / total : (i === 0 ? made : 0);
      p.tiles += Math.round(back / (p.amount / p.tiles));
      p.amount += back;
    });
  }
  const out = patches.map(p => ({id: p.id, resource: p.resource, distance: dist(p), tiles: p.tiles, edge: RUN_EDGE,
    richness: p.resource === 'crude-oil' ? 1e12 : Math.round(p.amount / p.tiles),
    yield: p.resource === 'crude-oil' ? p.amount / p.tiles / CRUDE_NORMAL : undefined,
    x: p.x, y: p.y, cx: p.cx, cy: p.cy, used: {}, freed: [], connected: false}));
  const pumps = m.pumps.map(p => ({x: p.x - sx, y: p.y - sy})).sort((a, b) => dist(a) - dist(b));
  const waterChunk = m.chunks.filter(c => c.water > 50).map(centre).sort((a, b) => dist(a) - dist(b))[0];
  const lake = pumps[0] || waterChunk;
  const trees = m.chunks.filter(c => c.trees >= TREES).map(centre).sort((a, b) => dist(a) - dist(b))[0] || {x: 0, y: 0};
  const rockChunks = m.chunks.filter(c => c.rocks > 0 && dist(centre(c)) <= ROCKS_RADIUS);
  const rockCount = rockChunks.reduce((a, c) => a + c.rocks, 0);
  const rockNear = rockChunks.map(centre).sort((a, b) => dist(a) - dist(b))[0];
  return {seed, patches: out, lake: dist(lake), trees: dist(trees),
    rocks: {left: rockCount, distance: rockNear ? dist(rockNear) : 50},
    places: {lake: {x: lake.x, y: lake.y}, trees, rocks: rockNear || {x: 0, y: 0}, base: {x: 0, y: 0}},
    lakeConnected: false, run: true};
}

if (require.main === module) {
  const {RUNS} = require('./compare');
  const name = process.argv[2];
  const map = runMapOf(name, 0);
  console.log(RUNS[name].name + ': вода ' + map.lake + ' кл., лес ' + map.trees + ' кл., валунов осталось ' + map.rocks.left +
    ' (ближний ' + map.rocks.distance + ' кл.)');
  for (const p of map.patches.filter(p => p.distance <= 500)) {
    console.log('  ' + p.id.padEnd(16) + String(p.distance).padStart(5) + ' кл.  клеток ' + String(p.tiles).padStart(6) +
      (p.resource === 'crude-oil' ? '  выход ' + Math.round(p.yield * 100) + ' %' :
        '  запас ' + String(Math.round(p.tiles * p.richness / 1000)).padStart(6) + 'к') +
      '  (' + p.x + ', ' + p.y + ')');
  }
}

module.exports = {runMap, runMapOf, drillMining};
