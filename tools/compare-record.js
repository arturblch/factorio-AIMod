// Puts a run of the mod (tests/recorder.lua, run-headless.ps1 -Record) beside
// the speedrun replay's action log, window by window of game time.
//   node tools/compare-record.js <replay.jsonl> <record.jsonl> [minutes=40] [window=5]
const fs = require('fs');
const [replayPath, recordPath, minArg, winArg] = process.argv.slice(2);
const MAX = (Number(minArg) || 40) * 3600, WIN = (Number(winArg) || 5) * 3600;
const read = p => fs.readFileSync(p, 'utf8').split('\n').filter(Boolean).map(l => JSON.parse(l)).filter(o => o.t <= MAX);
const runs = { speedrun: read(replayPath), mod: read(recordPath) };
const win = t => Math.min(Math.floor(t / WIN), Math.floor(MAX / WIN) - 1);
const nwin = Math.floor(MAX / WIN);
const label = i => `${i * WIN / 3600}-${(i + 1) * WIN / 3600}`;
const add = (o, k, n = 1) => { o[k] = (o[k] || 0) + n; };
const top = (o, n = 6) => Object.entries(o).sort((a, b) => b[1] - a[1]).slice(0, n).map(([k, v]) => `${k} ${Math.round(v)}`).join(', ');
const BUILDINGS = /drill|furnace|boiler|engine|pole|lab|assembling|inserter|belt|chest|offshore|pipe|splitter|underground|radar|turret|wall/;

function stats(L) {
  const W = [...Array(nwin)].map(() => ({ dist: 0, moving: 0, samples: 0, queue: 0, got: {}, picks: {}, crafts: {}, builds: {}, removed: {}, ghosts: {}, put: 0, take: 0, tasks: {} }));
  let prev = null;
  for (const o of L) {
    const w = W[win(o.t)];
    switch (o.k) {
      case 'at': {
        w.samples++;
        if (o.q > 0) w.queue++;
        if (prev) { const d = Math.hypot(o.p[0] - prev[0], o.p[1] - prev[1]); w.dist += d; if (d > 2) w.moving++; }
        prev = o.p; break;
      }
      case 'got': add(w.got, o.n, o.c); break;
      case 'pick': {
        const kind = o.ty === 'tree' ? 'tree' : o.ty === 'simple-entity' ? 'rock' : o.ty === 'resource' ? 'ore:' + o.n : BUILDINGS.test(o.n) ? 'building' : o.ty;
        add(w.picks, kind); if (kind === 'building') add(w.removed, o.n); break;
      }
      case 'craft': add(w.crafts, o.n, o.c); break;
      case 'build': case 'robot': if (o.n === 'entity-ghost') add(w.ghosts, o.g); else add(w.builds, o.n); break;
      case 'removed': add(w.removed, o.n); break;
      case 'put': w.put++; break;
      case 'take': w.take++; break;
    }
  }
  // the mod: time on top of the stack by task class
  let last = null;
  for (const o of L.filter(o => o.k === 'task').concat([{ t: MAX, k: 'task', n: 'end' }])) {
    if (last) {
      for (let t = last.t; t < o.t;) {
        const end = Math.min(o.t, (Math.floor(t / WIN) + 1) * WIN);
        add(W[win(t)].tasks, last.n.split(' ')[0], (end - t) / 60);
        t = end;
      }
    }
    last = o;
  }
  return W;
}

const S = { speedrun: stats(runs.speedrun), mod: stats(runs.mod) };
const research = L => L.filter(o => o.k === 'researched').map(o => `${(o.t / 3600).toFixed(1)} ${o.n}`).join('; ');
for (const name of ['speedrun', 'mod']) console.log(`research ${name}: ${research(runs[name])}`);
console.log();
for (let i = 0; i < nwin; i++) {
  console.log(`=== minutes ${label(i)}`);
  for (const name of ['speedrun', 'mod']) {
    const w = S[name][i];
    console.log(`  ${name}: walked ${Math.round(w.dist)} tiles (moving ${Math.round(100 * w.moving / Math.max(1, w.samples))} %), craft queue busy ${Math.round(100 * w.queue / Math.max(1, w.samples))} %` +
      (name === 'speedrun' ? `, put ${w.put} take ${w.take}` : ''));
    console.log(`    built: ${top(w.builds, 8)}`);
    if (Object.keys(w.ghosts).length) console.log(`    ghosts laid: ${top(w.ghosts, 6)}`);
    if (Object.keys(w.removed).length) console.log(`    removed: ${top(w.removed, 6)}`);
    console.log(`    mined: ${top(w.picks, 6)} | got ${top(w.got, 6)}`);
    console.log(`    crafted: ${top(w.crafts, 8)}`);
    if (Object.keys(w.tasks).length) console.log(`    on top (s): ${top(w.tasks, 8)}`);
  }
}
// census at the end of each window
const census = (L, t) => L.filter(o => o.k === 'assemblers' && o.t <= t).pop();
console.log();
for (let i = 1; i <= nwin; i++) {
  console.log(`=== standing at minute ${i * WIN / 3600}`);
  for (const name of ['speedrun', 'mod']) {
    const c = census(runs[name], i * WIN);
    if (!c) continue;
    console.log(`  ${name}: drills ${JSON.stringify(c.drills)} furnaces ${JSON.stringify(c.furnaces)} labs ${c.labs} assemblers ${JSON.stringify(c.by)}`);
  }
}
