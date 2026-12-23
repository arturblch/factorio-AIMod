#!/usr/bin/env node
/*
  Whether the lanes the library declares (`lanes` of blueprints/library.lua: an item rides that lane of its belt
  alone) are the lanes the layouts put the items on (Node, no dependencies; reads tools/planner/data.js, made by
  tools/planner/build-data.js).

    node tools/check-lanes.js           every blueprint with `lanes`; exit code 1 when one is wrong

  The belts of a layout are walked from what puts items on them: an inserter or a drill drops on the lane far from
  it, a belt coming in at the side puts all it carries on the near lane, a straight belt, a turn and an underground
  pair keep the lanes, a splitter gives both its belts what comes in. What comes in at a head rides the lane the
  library declares for it (an item of a head without one: both lanes). The item an inserter drops is what the
  machine it takes from makes (its recipe), else what its belt or chest holds.
  A blueprint is wrong when, at one of its ends, an item with a declared lane rides the other lane, or another item
  rides its lane: two items on one lane block each other when one of them is not taken (the labs of LabColumn need
  both packs; more green packs than red fill the green lane, and the red ones must still come).
  An item passing through on a declared lane (`passes`) is also checked at its makers: each blueprint that puts it
  on a belt end itself must put it on that lane.
  Checked in the canonical orientation: a turn keeps the lanes, a mirror of the whole base swaps both.
*/
'use strict';
const path = require('path');
global.window = {};
require(path.join(__dirname, 'planner', 'data.js'));
const D = window.PLANNER_DATA;
const B = require(path.join(__dirname, 'planner', 'blueprints.js'));
const LIB = B.library(D.blueprints, D.recipes);

const DX = [0, 1, 0, -1], DY = [-1, 0, 1, 0];
const left = d => (d + 3) % 4;          // the side on the left of a belt running d
const key = (x, y) => x + ',' + y;
const dir4 = d => Math.round((d || 0) / 4) % 4;

function check(name, seed = true) {
  const bp = LIB.get(name, { turns: 0 });
  if (!bp) return { faults: ['the library makes no blueprint of it: ' + JSON.stringify(LIB.problems.filter(p => JSON.stringify(p).includes(name)))], seen: [] };
  const lanesOf = D.blueprints[name].lanes || {};
  const belts = new Map();
  bp.buildings.forEach((b, i) => {
    const d = dir4(b.direction);
    if (b.type === 'transport-belt' || b.type === 'underground-belt')
      belts.set(key(Math.floor(b.x), Math.floor(b.y)), { d, kind: b.type === 'underground-belt' ? (b.belt_end || 'input') : 'belt', i });
    if (b.type === 'splitter') {
      const s = left(d), sx = DX[s] * 0.5, sy = DY[s] * 0.5;
      for (const k of [-1, 1]) belts.set(key(Math.floor(b.x + sx * k), Math.floor(b.y + sy * k)), { d, kind: 'splitter', i });
    }
  });
  const lanes = new Map();
  for (const k of belts.keys()) lanes.set(k, { L: new Set(), R: new Set() });
  const add = (k, lane, item) => { const l = lanes.get(k); if (l && !l[lane].has(item)) { l[lane].add(item); return true; } return false; };
  const holder = (x, y) => bp.buildings.find(o => {
    const p = B.ENTITY[o.type]; if (!p) return false;
    const w = p.w || 1, h = p.h || 1;
    return Math.abs(o.x - x) < w / 2 && Math.abs(o.y - y) < h / 2;
  });
  // what comes in at the heads, on the declared lanes
  for (const p of bp.ports) if (seed && p.kind === 'in') {
    const b = bp.buildings[p.index]; const k = key(Math.floor(b.x), Math.floor(b.y));
    const lane = lanesOf[p.item];
    if (lane) add(k, lane === 'left' ? 'L' : 'R', p.item); else { add(k, 'L', p.item); add(k, 'R', p.item); }
  }
  // what inserters and drills drop
  bp.buildings.forEach(b => {
    const proto = B.ENTITY[b.type]; if (!proto) return;
    const vec = proto.type === 'inserter' ? proto.insert : (proto.type === 'mining-drill' ? proto.drop : null);
    if (!vec) return;
    const r = B.rotate(vec, b.direction || 0);
    const tx = Math.floor(b.x + r[0]), ty = Math.floor(b.y + r[1]); const k = key(tx, ty);
    const bt = belts.get(k); if (!bt) return;
    let item = bp.resource || 'ore';
    if (proto.type === 'inserter') {
      const q = B.rotate(proto.pickup, b.direction || 0);
      const from = holder(b.x + q[0], b.y + q[1]);
      item = from && from.recipe ? from.recipe : '?';
    }
    const ox = Math.sign(Math.round(b.x - (tx + 0.5))), oy = Math.sign(Math.round(b.y - (ty + 0.5))), l = left(bt.d);
    if (ox === DX[l] && oy === DY[l]) add(k, 'R', item);          // from the left side: onto the far lane, the right
    else if (ox === -DX[l] && oy === -DY[l]) add(k, 'L', item);
    else { add(k, 'L', item); add(k, 'R', item); }
  });
  // along the belts
  const feeders = new Map();
  for (const [k, bt] of belts) {
    if (bt.kind === 'input') continue;
    const [x, y] = k.split(',').map(Number);
    const nk = key(x + DX[bt.d], y + DY[bt.d]);
    if (!feeders.has(nk)) feeders.set(nk, []);
    feeders.get(nk).push(k);
  }
  for (const [k, bt] of belts) if (bt.kind === 'input') {
    const [x, y] = k.split(',').map(Number);
    for (let j = 1; j <= 5; j++) {
      const ok = key(x + DX[bt.d] * j, y + DY[bt.d] * j), o = belts.get(ok);
      if (o && o.kind === 'output' && o.d === bt.d) { feeders.set('ug:' + ok, [k]); break; }
    }
  }
  for (let changed = true, guard = 0; changed && guard < 500; guard++) {
    changed = false;
    for (const [k, bt] of belts) {
      const [x, y] = k.split(',').map(Number);
      const ug = feeders.get('ug:' + k) || [];
      const fs = (feeders.get(k) || []).concat(ug);
      const behind = key(x - DX[bt.d], y - DY[bt.d]);
      const straight = fs.filter(f => f === behind || ug.includes(f));
      for (const f of fs) {
        const src = lanes.get(f);
        if (f === behind || ug.includes(f) || (straight.length === 0 && fs.length === 1)) {   // straight on, or a turn
          for (const it of src.L) changed = add(k, 'L', it) || changed;
          for (const it of src.R) changed = add(k, 'R', it) || changed;
        } else {                                                                              // in at the side
          const [fx, fy] = f.split(',').map(Number), l = left(bt.d);
          const lane = (fx - x === DX[l] && fy - y === DY[l]) ? 'L' : 'R';
          for (const it of [...src.L, ...src.R]) changed = add(k, lane, it) || changed;
        }
      }
      if (bt.kind === 'splitter') for (const [k2, b2] of belts) if (b2.kind === 'splitter' && b2.i === bt.i && k2 !== k) {
        const s = lanes.get(k);
        for (const it of s.L) changed = add(k2, 'L', it) || changed;
        for (const it of s.R) changed = add(k2, 'R', it) || changed;
      }
    }
  }
  const faults = [], seen = [], own = {};
  for (const p of bp.ports) if (p.kind === 'out') {
    const b = bp.buildings[p.index]; const k = key(Math.floor(b.x), Math.floor(b.y));
    const l = lanes.get(k) || { L: new Set(), R: new Set() };
    seen.push(`${p.item} L[${[...l.L].join(',')}] R[${[...l.R].join(',')}]`);
    own[p.item] = (l.L.has(p.item) ? 'left' : '') + (l.R.has(p.item) ? 'right' : '');
    const want = lanesOf[p.item];
    if (!want) continue;
    const mine = want === 'left' ? l.L : l.R, other = want === 'left' ? l.R : l.L;
    if (!mine.has(p.item)) faults.push(`${p.item}: not on its lane (${want})`);
    if (other.has(p.item)) faults.push(`${p.item}: on the other lane too`);
    for (const it of mine) if (it !== p.item) faults.push(`${p.item}: ${it} rides its lane (${want}) too`);
  }
  return { faults, seen, own };
}

let bad = 0;
for (const name of Object.keys(D.blueprints).sort()) {
  if (!D.blueprints[name].lanes) continue;
  const { faults, seen } = check(name);
  console.log((faults.length ? 'WRONG ' : 'ok    ') + name.padEnd(22) + seen.join(' | '));
  for (const f of faults) console.log('        ' + f);
  if (faults.length) bad++;
}
// An item that passes through a blueprint on a declared lane (`passes`, `lanes`: the red packs through the green
// column, whose machines put theirs on the other lane) comes from other blueprints: each that puts it on a belt end
// itself must put it on that lane, or the two items meet on one lane.
for (const name of Object.keys(D.blueprints).sort()) {
  const e = D.blueprints[name];
  const passes = [].concat(e.passes || []);
  for (const item of passes) {
    const lane = (e.lanes || {})[item];
    if (!lane) continue;
    for (const other of Object.keys(D.blueprints).sort()) {
      if (other === name || ![].concat(D.blueprints[other].sends || []).includes(item)) continue;
      const r = check(other, false);
      const put = (r.own || {})[item];
      if (put === undefined || put === '') continue;   // (passes it on only, or the library makes no blueprint of it)
      const ok = put === lane;
      console.log((ok ? 'ok    ' : 'WRONG ') + `${item} from ${other} onto the ${put || '?'} lane, through ${name} on the ${lane}`);
      if (!ok) bad++;
    }
  }
}
process.exit(bad ? 1 : 0);
