/*
  Where the room for later buildings came from: whether a base was built onto ground that had been left for it. Node, no
  dependencies; needs the log of the game (what was built when), so a replay's or a -Record run's base.

  For every machine, drill, beacon, boiler and engine put up at a minute T, its ground is looked at LAG minutes before:
    out      nothing built within NEAR tiles on any side: a new site
    edge     something built near, but not on two opposite sides: the base grew outwards there
    pocket   built up on two opposite sides and still free: room left between; it had waited since it was closed in
    taken    something else stood there: cleared for it (an upgrade on its own tile does not count)
  and against the machines of the same product that stood LAG minutes before:
    first    the first of its product;  next   within GAP tiles of one: the block grew where it was;  away   further off.
    For a group put up away: whether a free place of its size lay against one of the old ones.
  Rows (--rows) are the decisions: machines of a kind put up together (furnaces are one kind, boilers and engines one), 4 or more.
    on       the row goes on from the end of an older one of its kind (up to ALONG tiles off, the same tiles across)
    beside   it stands next to an older one, side by side (up to ACROSS tiles off)
    apart    neither; then whether an older one had room for it at an end or a side, and what stood in the way if not
    And what became of the ground at the ends and the sides of every row, as long (as wide) as the row itself: free when
    the row was built, at the end of the log its own kind's, another's, belts', or still empty.
  Lines (--lines) are the small reserves: a belt or a splitter's outlet that led nowhere and was led on later, and what was
    laid later into the aisles between machines that already stood.
  Room is also asked from the other end: of the pockets there were at a minute, how much was ever built on.

  node tools/why-room.js [--base <name or dump.json>] [--log <log.jsonl>]    the whole base
  node tools/why-room.js --list                                              a line for each group of machines
  node tools/why-room.js --rows | --lines
  node tools/why-room.js --outline                                           what came later: inside the base's outline of then, or out of it
  node tools/why-room.js --fill <x0,y0,x1,y1>                                how a box was filled, minute by minute
  node tools/why-room.js --grow                                              how far every row can still grow (no log needed)
  node tools/why-room.js --near <tiles> --lag <minutes>                      other limits (12 and 5)
  node tools/why-room.js --selftest

  Limits: a free place says there was room, not that it was left on purpose; poles close nothing in; ore is not told from
  other ground but for drills; what robots took down without a word is kept to the end (see explain-layout.js).
*/
const L = require('./explain-layout.js'), { RU, born } = require('./why-here.js'), { ITEM } = require('./find-blocks.js');
const { tilesOf, isMachine, isDrill, isBeacon, isPole, isFurnace, kindFor, carries, isPipe, isIns } = L;
const C = { NEAR: 12, LAG: 5, GAP: 6, WAVE: 1.5, STEP: 1, ROW: 4, ALONG: 10, ACROSS: 12, SAME: .6, AISLE: 4, ROUND: 20 };
const sum = o => Object.values(o).reduce((a, b) => a + b, 0), sorted = c => Object.entries(c).sort((a, b) => b[1] - a[1]), add = (o, k, v = 1) => { o[k] = (o[k] || 0) + v; };
const pct = (a, b) => b ? Math.round(100 * a / b) + ' %' : '-', num = v => String(Math.round(v * 10) / 10).replace('.', ','), median = a => { const s = a.slice().sort((p, q) => p - q); return s.length ? s[s.length >> 1] : NaN; };
const ofUse = e => isMachine(e.n) || isDrill(e.n) || isBeacon(e.n) || kindFor(e.n).t === 'generator';
const product = e => isDrill(e.n) ? (e.ore || '?') + ' drill' : e.r ? e.r.replace(/-from-.*/, '') : e.n;
const label = p => p.endsWith(' drill') ? 'буры: ' + (ITEM[p.slice(0, -6)] || p.slice(0, -6)) : ITEM[p] || RU[p] || p;

/* the ground minute by minute: when each tile was taken and left */
function ground(W) {
  const S = W.spans.filter(s => !isPole(s.n)).map(s => ({ s, a: born(W, s), z: s.to === Infinity ? Infinity : L.min(s.to), t: tilesOf({ ...s, d: s.d || 0 }) }));
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity; for (const q of S) for (const [x, y] of q.t) { x0 = Math.min(x0, x); y0 = Math.min(y0, y); x1 = Math.max(x1, x); y1 = Math.max(y1, y); }
  x0 -= C.NEAR + 1; y0 -= C.NEAR + 1; x1 += C.NEAR + 1; y1 += C.NEAR + 1; const w = x1 - x0 + 1, h = y1 - y0 + 1, at = (x, y) => (y - y0) * w + x - x0;
  // an upgrade keeps the tile: its span begins with the first one's birth, so the earlier ones lie inside it
  const tiles = new Map(); for (const q of S) for (const [x, y] of q.t) { const k = at(x, y); if (!tiles.has(k)) tiles.set(k, []); tiles.get(k).push(q); }
  return { W, S, x0, y0, w, h, at, tiles };
}
/* at every step: 0 out, 1 edge, 2 pocket, 3 built on; and since when a tile has been a pocket without a break */
function* times(G, end) {
  const { w, h, S } = G, n = w * h, busy = new Uint16Array(n), since = new Float32Array(n).fill(-1), kind = new Uint8Array(n);
  const on = S.flatMap(q => [[q.a, 1, q], ...(q.z < Infinity ? [[q.z, -1, q]] : [])]).sort((a, b) => a[0] - b[0]); let i = 0;
  const R = C.NEAR, west = new Uint16Array(n), north = new Uint16Array(n), east = new Uint16Array(n), south = new Uint16Array(n), far = 60000;
  for (let t = 0; t <= end; t += C.STEP) {
    for (; i < on.length && on[i][0] <= t; i++) for (const [x, y] of on[i][2].t) busy[G.at(x, y)] += on[i][1];
    for (let y = 0; y < h; y++) { let d = far; for (let x = 0, k = y * w; x < w; x++, k++) { d = busy[k] ? 0 : Math.min(far, d + 1); west[k] = d; } d = far; for (let x = w - 1, k = y * w + x; x >= 0; x--, k--) { d = busy[k] ? 0 : Math.min(far, d + 1); east[k] = d; } }
    for (let x = 0; x < w; x++) { let d = far; for (let y = 0, k = x; y < h; y++, k += w) { d = busy[k] ? 0 : Math.min(far, d + 1); north[k] = d; } d = far; for (let y = h - 1, k = y * w + x; y >= 0; y--, k -= w) { d = busy[k] ? 0 : Math.min(far, d + 1); south[k] = d; } }
    for (let k = 0; k < n; k++) { const a = west[k] <= R, b = east[k] <= R, c = north[k] <= R, d = south[k] <= R; kind[k] = busy[k] ? 3 : a && b || c && d ? 2 : a || b || c || d ? 1 : 0; if (kind[k] !== 2) since[k] = -1; else if (since[k] < 0) since[k] = t; }
    yield { t, kind, since };
  }
}

/* machines put up together: one product, near one another, one after another within WAVE minutes */
function groups(W, M, near = C.GAP + 3) {
  const by = new Map(), out = []; for (const m of M) { if (!by.has(m.p)) by.set(m.p, []); by.get(m.p).push(m); }
  for (const a of by.values()) { a.sort((p, q) => p.T - q.T); const left = new Set(a);
    for (const m of a) { if (!left.has(m)) continue; left.delete(m); const g = [m]; for (let i = 0; i < g.length; i++) for (const o of left) if (Math.abs(o.T - g[i].T) <= C.WAVE && Math.abs(o.x - g[i].x) <= near && Math.abs(o.y - g[i].y) <= near) { left.delete(o); g.push(o); } out.push(g); } }
  return out;
}
const boxOf = a => { let b = [Infinity, Infinity, -Infinity, -Infinity]; for (const m of a) for (const [x, y] of m.t) b = [Math.min(b[0], x), Math.min(b[1], y), Math.max(b[2], x), Math.max(b[3], y)]; return b; };
const apart = (a, b) => Math.max(a[0] - b[2], b[0] - a[2], a[1] - b[3], b[1] - a[3], 1) - 1;

function analyse(W) {
  const G = ground(W), seen = new Set(), M = [], end = W.end;
  // one record for a machine on its ground, whatever it was upgraded to
  for (const q of G.S) { const e = q.s; if (!ofUse(e)) continue; const k = L.family(e.n) + e.x + ',' + e.y + '@' + q.a.toFixed(2); if (seen.has(k)) continue; seen.add(k); const last = G.S.length && G.tiles.get(G.at(...q.t[0])).filter(o => L.family(o.s.n) === L.family(e.n) && Math.abs(o.a - q.a) < .01); M.push({ e, x: e.x, y: e.y, T: q.a, z: Math.max(...last.map(o => o.z)), t: q.t, p: product((last[last.length - 1] || q).s) }); }
  const need = M.slice().sort((a, b) => a.T - b.T); let i = 0; const pockets = [], hist = [];
  for (const { t, kind, since } of times(G, end + C.LAG)) {
    for (; i < need.length && need[i].T - C.LAG < t + C.STEP; i++) { const m = need[i], c = [0, 0, 0, 0]; let w = 0; for (const [x, y] of m.t) { const k = G.at(x, y); c[kind[k]]++; if (kind[k] === 2) w = Math.max(w, t - since[k]); }
      if (m.T < C.LAG) { m.ground = 'start'; continue; }
      if (c[3]) { const old = new Set(m.t.flatMap(([x, y]) => (G.tiles.get(G.at(x, y)) || []).filter(q => q.a <= t && q.z > t && q.s !== m.e).map(q => q.s))); m.old = [...old]; m.ground = 'taken'; }
      else m.ground = c[2] * 2 >= m.t.length ? 'pocket' : c[2] + c[1] ? 'edge' : 'out';
      if (m.ground === 'pocket') m.wait = w + C.LAG; }
    if (t % 10 === 0 && t <= end) { let free = 0, used = 0, built = 0, soon = 0; for (let k = 0; k < kind.length; k++) if (kind[k] === 3) built++; else if (kind[k] === 2) { free++; const n = (G.tiles.get(k) || []).filter(q => q.a > t); if (n.length) { used++; if (n.some(q => q.a <= t + 20)) soon++; } } hist.push({ t, built, free, used, soon }); }
  }
  // the same product before it
  const stood = {}; for (const m of need) (stood[m.p] = stood[m.p] || []).push(m);
  for (const m of need) { const was = stood[m.p].filter(o => o.T <= m.T - C.LAG && o.z > m.T - C.LAG), b = boxOf([m]); m.near = was.length ? Math.min(...was.map(o => apart(b, boxOf([o])))) : null; m.series = m.T < C.LAG ? 'start' : !was.length ? 'first' : m.near <= C.GAP ? 'next' : 'away'; }
  const all = groups(W, need).map(g => { const T = Math.min(...g.map(m => m.T)), c = k => { const o = {}; g.forEach(m => add(o, m[k])); return sorted(o)[0][0]; }; return { g, T, p: g[0].p, n: g.length, box: boxOf(g), ground: c('ground'), series: c('series'), wait: median(g.filter(m => m.wait).map(m => m.wait)) }; }).sort((a, b) => a.T - b.T);
  // a group put up away from its kind: did a free place of its size lie against one of the old ones
  const free = (b, t) => { for (let y = b[1]; y <= b[3]; y++) for (let x = b[0]; x <= b[2]; x++) if ((G.tiles.get(G.at(x, y)) || []).some(q => q.a <= t && q.z > t) || W.barred && W.barred.has(x + ',' + y)) return false; return true; };
  for (const q of all) if (q.series === 'away') { const t = q.T - .1, old = stood[q.p].filter(o => o.T <= q.T - C.LAG && o.z > q.T), w = q.box[2] - q.box[0] + 1, h = q.box[3] - q.box[1] + 1; q.room = false;
    for (const o of old) { const b = boxOf([o]); for (const [x, y] of [[b[2] + 2, b[1]], [b[0] - 1 - w, b[1]], [b[0], b[3] + 2], [b[0], b[1] - 1 - h]]) if (free([x, y, x + w - 1, y + h - 1], t)) { q.room = true; break; } if (q.room) break; } }
  return { W, G, M: need, all, hist };
}

/* ---- rows ---- */
const kindOf = m => { const t = kindFor(m.e.n).t; return isDrill(m.e.n) ? 'буры: ' + (ITEM[m.e.ore] || m.e.ore) : isFurnace(m.e.n) ? 'печи' : t === 'lab' ? 'лаборатории' : /boiler|generator/.test(t) ? 'электростанция' : isBeacon(m.e.n) ? 'маяки' : label(m.p); };
const shared = (a, b, i) => (Math.min(a[i + 2], b[i + 2]) - Math.max(a[i], b[i]) + 1) / Math.min(a[i + 2] - a[i] + 1, b[i + 2] - b[i] + 1), off = (a, b, i) => Math.max(a[i] - b[i + 2], b[i] - a[i + 2]) - 1;
/* what is free of a strip at a minute: null, or what stands there (the first thing met) */
function blocked(A, b, t) { const { G, W } = A; for (let y = b[1]; y <= b[3]; y++) for (let x = b[0]; x <= b[2]; x++) { if (W.barred && W.barred.has(x + ',' + y)) return 'вода или скалы'; const q = (G.tiles.get(G.at(x, y)) || []).find(q => q.a <= t && q.z > t); if (q && x >= G.x0 && x < G.x0 + G.w && y >= G.y0 && y < G.y0 + G.h) return q.s; } return null; }
function rows(A) {
  const R = groups(A.W, A.M.map(m => ({ ...m, p: kindOf(m) })), C.ACROSS + 2).filter(g => g.length >= C.ROW).map(g => { const box = boxOf(g), w = box[2] - box[0] + 1, h = box[3] - box[1] + 1; return { g, kind: g[0].p, n: g.length, T: Math.min(...g.map(m => m.T)), z: Math.max(...g.map(m => m.z)), box, i: w >= h ? 0 : 1 }; }).sort((a, b) => a.T - b.T);
  for (const r of R) { const old = R.filter(o => o.kind === r.kind && o.T < r.T - C.WAVE && o.z > r.T); r.old = old.length; if (!old.length) { r.how = 'first'; continue; }
    let best; for (const o of old) for (const i of [r.i, 1 - r.i]) { const j = 1 - i, s = shared(r.box, o.box, j), d = off(r.box, o.box, i), along = i === o.i; if (s >= C.SAME && d <= (along ? C.ALONG : C.ACROSS) && (!best || d < best.d)) best = { how: along ? 'on' : 'beside', d: Math.max(0, d), o }; }
    if (best) { Object.assign(r, best); r.after = r.T - best.o.T;
      // was anything else built round that ground while it lay free: then it was gone round, not just out of the way
      r.round = A.M.filter(m => m.T > best.o.T + C.WAVE && m.T < r.T - C.WAVE && kindOf(m) !== r.kind && apart(boxOf([m]), r.box) <= C.ROUND).length; continue; }
    r.how = 'apart'; r.why = {}; const t = r.T - .1, w = r.box[2] - r.box[0], h = r.box[3] - r.box[1]; if (r.kind.startsWith('буры')) { r.how = 'ore'; continue; }
    for (const o of old) for (const gap of [1, 2, 4, 7, 10]) for (const s of [[o.box[2] + 1 + gap, o.box[1]], [o.box[0] - 1 - gap - w, o.box[1]], [o.box[0], o.box[3] + 1 + gap], [o.box[0], o.box[1] - 1 - gap - h]]) { const c = blocked(A, [s[0], s[1], s[0] + w, s[1] + h], t); if (!c) r.room = true; else add(r.why, typeof c === 'string' ? c : carries(c) || isIns(c.n) ? 'ленты и трубы' : 'машины'); } }
  // the ground at the ends and the sides, tile by tile: at the row's birth and at the end
  const fate = { ends: {}, sides: {} }, stood = (x, y, t) => (A.G.tiles.get(A.G.at(x, y)) || []).filter(q => q.a <= t && q.z > t).pop();
  for (const r of R) if (!r.kind.startsWith('буры')) { const b = r.box, i = r.i, L = b[i + 2] - b[i] + 1, S = b[3 - i] - b[1 - i] + 1; r.ends = [];
    for (const [k, axis, len] of [['ends', i, L], ['sides', 1 - i, S]]) for (const dir of [-1, 1]) { let own = 0, all = 0; for (let u = 1; u <= len; u++) for (let v = b[1 - axis]; v <= b[3 - axis]; v++) { const c = axis === 0 ? [dir < 0 ? b[0] - u : b[2] + u, v] : [v, dir < 0 ? b[1] - u : b[3] + u], inside = c[0] >= A.G.x0 && c[0] < A.G.x0 + A.G.w && c[1] >= A.G.y0 && c[1] < A.G.y0 + A.G.h; all++;
        const wet = A.W.barred && A.W.barred.has(c.join()), was = inside && stood(c[0], c[1], r.T + C.WAVE), now = inside && stood(c[0], c[1], A.W.end); let f = wet ? 'barred' : was ? 'taken' : !now ? 'empty' : carries(now.s) || isIns(now.s.n) || isPipe(now.s.n) ? 'belts' : ofUse(now.s) && kindOf({ e: now.s, p: product(now.s) }) === r.kind ? 'own' : 'other'; add(fate[k], f); if (f === 'own') own++; }
      if (k === 'ends') r.ends.push(own / all); } }
  return { R, fate };
}
const HOW = { on: 'продолжил ряд с конца', beside: 'встал рядом, бок о бок', apart: 'ушёл на новое место', ore: 'буры на другой руде' }, FATE = { own: 'такие же', other: 'другие машины', belts: 'ленты и трубы', empty: 'осталось пусто' };
function rowReport(A, list) {
  const { R, fate } = rows(A), out = [], later = R.filter(r => r.how !== 'first'), c = {}; later.forEach(r => add(c, r.how));
  out.push(`${A.W.base}: рядов от ${C.ROW} машин ${R.length}, из них первых в своём роде ${R.length - later.length}, следующих ${later.length}`); for (const [k, v] of sorted(c)) out.push(`  ${pct(v, later.length).padStart(5)}  ${v}  ${HOW[k]}`);
  for (const k of ['on', 'beside']) { const a = later.filter(r => r.how === k); if (a.length) out.push(`${HOW[k]}: зазор медиана ${median(a.map(r => r.d))} кл., земля ждала медиана ${num(median(a.map(r => r.after)))} мин, дольше 30 мин ${a.filter(r => r.after > 30).length} из ${a.length}; за это время вокруг (до ${C.ROUND} кл.) встали чужие машины у ${a.filter(r => r.round >= 3).length}`); }
  const f = later.filter(r => r.how === 'apart'), why = {}; f.filter(r => !r.room).forEach(r => { for (const [k, v] of Object.entries(r.why)) add(why, k, v); }); out.push(`ушли на новое место ${f.length}: место у старого ряда было у ${f.filter(r => r.room).length}, не было у ${f.filter(r => !r.room).length} (мешали: ${sorted(why).map(([k, v]) => k + ' ' + pct(v, sum(why))).join(', ')})`);
  for (const [k, t] of [['ends', 'у концов ряда'], ['sides', 'по бокам ряда']]) { const o = fate[k], n = sum(o) - (o.taken || 0) - (o.barred || 0); out.push(`земля ${t}, свободная при постройке (${n} кл., занято сразу ${pct(o.taken || 0, sum(o))}): к концу ` + sorted(FATE_OF(o)).map(([q, v]) => `${FATE[q]} ${pct(v, n)}`).join(', ')); }
  const by = {}; R.forEach(r => (by[r.kind] = by[r.kind] || []).push(r)); out.push('\nкак рос каждый род (минута: машин, как встал):'); for (const [k, a] of Object.entries(by).sort((p, q) => q[1].length - p[1].length)) if (a.length > 1) out.push(`  ${k}: ` + a.map(r => `${num(r.T)}: ${r.n}${{ first: '', on: ' конец', beside: ' бок', apart: r.room ? ' новое (место было)' : ' новое (места нет)', ore: ' другая руда' }[r.how]}`).join('; '));
  if (list) for (const r of R) out.push(`${num(r.T)} | ${r.kind} ×${r.n} | [${r.box}] | ${HOW[r.how] || 'первый'}${r.d !== undefined ? `, зазор ${r.d}, через ${num(r.after)} мин, чужих вокруг ${r.round}` : ''}`);
  return out.join('\n');
}
/* How far each row can still grow: the longest free strip as wide as the row, up to FAR tiles, that begins within SKIN tiles
   of an end or a side (its own belts lie closer than that). */
function grow(A, far = 60, skin = 12) {
  const t = A.W.end - .01, live = A.M.filter(m => m.z > t && !isDrill(m.e.n)).map(m => ({ ...m, p: kindOf(m), T: 0 }));
  return groups(A.W, live, C.ACROSS + 2).filter(g => g.length >= C.ROW).map(g => { const b = boxOf(g), i = b[2] - b[0] >= b[3] - b[1] ? 0 : 1, run = (axis, dir) => { let best = { d: 0, at: 0 }, from = 1; for (let u = 1; u <= far + skin; u++) { const at = dir < 0 ? b[axis] - u : b[axis + 2] + u, q = axis === 0 ? [at, b[1], at, b[3]] : [b[0], at, b[2], at], c = blocked(A, q, t); if (c) { if (u - from > best.d) best = { d: u - from, at: from - 1, by: typeof c === 'string' ? c : RU[c.n] || c.n }; if (u > skin) return best; from = u + 1; } } return far + skin + 1 - from > best.d ? { d: Math.min(far, far + skin + 1 - from), at: from - 1, by: null } : best; };
    return { kind: g[0].p, n: g.length, box: b, len: b[i + 2] - b[i] + 1, ends: [run(i, -1), run(i, 1)], sides: [run(1 - i, -1), run(1 - i, 1)] }; }).sort((p, q) => q.n - p.n);
}
/* The outline of the base (machines but drills) at a minute, and how much of what came later stood inside it. */
function outline(A, step = 15) {
  const M = A.M.filter(m => !isDrill(m.e.n)), out = [];
  for (let t = step; t < A.W.end; t += step) { const now = M.filter(m => m.T <= t && m.z > t), later = M.filter(m => m.T > t); if (!now.length || !later.length) continue; const b = boxOf(now); out.push({ t, n: now.length, w: b[2] - b[0] + 1, h: b[3] - b[1] + 1, later: later.length, inside: later.filter(m => m.x >= b[0] && m.x <= b[2] + 1 && m.y >= b[1] && m.y <= b[3] + 1).length }); }
  return out;
}
/* what share of a box was built on at a minute */
const filled = (A, b, t) => { let n = 0, all = 0; for (let y = b[1]; y <= b[3]; y++) for (let x = b[0]; x <= b[2]; x++) { all++; if ((A.G.tiles.get(A.G.at(x, y)) || []).some(q => q.a <= t && q.z > t)) n++; } return n / all; };
const FATE_OF = o => Object.fromEntries(Object.entries(o).filter(([k]) => FATE[k]));

/* ---- lines ---- */
function lines(A) {
  const { W, G } = A, late = [], split = [], first = (x, y) => (G.tiles.get(G.at(x, y)) || []).filter(q => carries(q.s)).sort((a, b) => a.a - b.a), used = { belts: 0, splits: 0, outs: 0 };
  for (const q of G.S) { const e = q.s; if (!e.known || e.d === undefined || !carries(e) || L.isUnder(e.n) && e.u === 'input') continue; const v = L.DIRS[e.d], sp = L.isSplit(e.n); sp ? used.splits++ : used.belts++;
    for (const [x, y] of q.t) { const n = first(x + v[0], y + v[1]); if (sp) used.outs++; if (!n.length || q.t.some(([a, b]) => a === x + v[0] && b === y + v[1])) continue; const o = n[0]; if (o.a > q.a + C.LAG) (sp ? split : late).push({ e, wait: o.a - q.a, T: o.a }); } }
  // what came into the aisles: a machine that stood before on two opposite sides
  const mach = (x, y, t) => (G.tiles.get(G.at(x, y)) || []).some(q => ofUse(q.s) && q.a <= t && q.z > t), aisle = { n: 0, free: 0, old: {}, all: 0 }, seen = new Set();
  for (const q of G.S) { const e = q.s; if (!(carries(e) || isPipe(e.n)) || q.a < C.LAG) continue; const [x, y] = q.t[0], k = x + ',' + y + '@' + q.a.toFixed(1); if (seen.has(k)) continue; seen.add(k); aisle.all++; const t = q.a - C.LAG, near = (dx, dy) => { for (let i = 1; i <= C.AISLE; i++) if (mach(x + dx * i, y + dy * i, t)) return true; return false; }; if (!(near(1, 0) && near(-1, 0) || near(0, 1) && near(0, -1))) continue;
    aisle.n++; const old = (G.tiles.get(G.at(x, y)) || []).find(o => o.a <= t && o.z > t && o !== q); if (!old) aisle.free++; else add(aisle.old, old.s.n); }
  return { late, split, used, aisle };
}
function lineReport(A) {
  const q = lines(A), out = [A.W.base + ':'], w = a => `ждали медиана ${num(median(a.map(o => o.wait)))} мин, дольше 30 мин ${a.filter(o => o.wait > 30).length}`;
  out.push(`концы лент, которые никуда не вели и продолжены позже чем через ${C.LAG} мин: ${q.late.length}${q.late.length ? '; ' + w(q.late) : ''}`); out.push(`выходы разделителей, оставленные про запас и занятые позже: ${q.split.length} из ${q.used.outs} (разделителей ${q.used.splits})${q.split.length ? '; ' + w(q.split) : ''}`);
  out.push(`в проходы между стоявшими машинами (до ${C.AISLE} кл. с двух сторон) легло позже ${q.aisle.n} клеток лент и труб из ${q.aisle.all}; на пустую клетку ${pct(q.aisle.free, q.aisle.n)}, вместо: ${sorted(q.aisle.old).slice(0, 6).map(([k, v]) => (RU[k] || k) + ' ' + v).join(', ') || 'ничего'}`); return out.join('\n');
}

const GROUND = { start: 'первые минуты', out: 'новое место, рядом ничего', edge: 'у края: база росла наружу', pocket: 'карман: оставленное между постройками', taken: 'занятое: что-то снесли' };
const SERIES = { start: 'первые минуты', first: 'первая такая', next: 'вплотную к своим', away: 'отдельно от своих' };
function report(A) {
  const out = [], M = A.M.filter(m => m.ground !== 'start'), n = M.length, area = a => a.reduce((s, m) => s + m.t.length, 0), by = (k, a = M) => { const c = {}; a.forEach(m => add(c, m[k])); return sorted(c); };
  out.push(`${A.W.base}: машин, буров, маяков и котлов после ${C.LAG}-й минуты ${n}; рядом значит до ${C.NEAR} клеток, земля взята за ${C.LAG} мин до постройки`);
  out.push('\nна какую землю встали:'); for (const [k, v] of by('ground')) out.push(`  ${pct(v, n).padStart(5)}  ${v}  ${GROUND[k]}`);
  const P = M.filter(m => m.wait); if (P.length) out.push(`карман ждал: медиана ${num(median(P.map(m => m.wait)))} мин; дольше 15 мин ${pct(P.filter(m => m.wait > 15).length, P.length)}, дольше 30 мин ${pct(P.filter(m => m.wait > 30).length, P.length)}`);
  const old = {}; for (const m of M.filter(m => m.old)) for (const s of new Set(m.old.map(s => s.n))) add(old, s); if (sum(old)) out.push('что стояло на занятой земле (у скольких машин): ' + sorted(old).slice(0, 8).map(([k, v]) => `${RU[k] || k} ${v}`).join(', '));
  out.push('\nгде относительно таких же:'); for (const [k, v] of by('series')) out.push(`  ${pct(v, n).padStart(5)}  ${v}  ${SERIES[k]}`);
  const g = A.all.filter(q => q.n >= 4 && q.series === 'away'); out.push(`групп от 4 машин, поставленных отдельно от своих: ${g.length}; у ${g.filter(q => q.room).length} рядом со старыми было свободное место того же размера`);
  const kinds = {}; for (const m of M) { const k = isDrill(m.e.n) ? 'буры' : isFurnace(m.e.n) ? 'печи' : kindFor(m.e.n).t === 'lab' ? 'лаборатории' : isBeacon(m.e.n) ? 'маяки' : /boiler|generator/.test(kindFor(m.e.n).t) ? 'электростанция' : /chem|refin/.test(m.e.n) ? 'химия' : 'сборщики'; (kinds[k] = kinds[k] || []).push(m); }
  out.push('\nпо видам (новое место / край / карман / занятое; вплотную к своим):'); for (const [k, a] of Object.entries(kinds).sort((p, q) => q[1].length - p[1].length)) { const c = x => pct(a.filter(m => m.ground === x).length, a.length); out.push(`  ${k} ${a.length}: ${c('out')} / ${c('edge')} / ${c('pocket')} / ${c('taken')}; ${pct(a.filter(m => m.series === 'next').length, a.length)}`); }
  out.push('\nкарманы по минутам (застроено клеток | свободно в карманах | из них потом застроено | за 20 мин):'); for (const h of A.hist.filter(h => h.t >= 10)) out.push(`  ${String(h.t).padStart(4)}  ${h.built} | ${h.free} | ${h.used} (${pct(h.used, h.free)}) | ${pct(h.soon, h.free)}`);
  return out.join('\n');
}

function selftest() {
  let bad = 0; const kinds = JSON.parse(require('fs').readFileSync(require('path').join(__dirname, 'layout-kinds.json'))), F = 'stone-furnace', A = 'assembling-machine-1';
  const world = (a, flip) => L.use({ base: 'test', kinds, ore: null, logged: true, ghosts: [], end: 60, spans: a.map(([n, x, y, from, to, r, was]) => ({ n, x: flip ? y : x, y: flip ? x : y, d: 0, r, was, from: from * 3600, to: to === undefined || to === null ? Infinity : to * 3600, by: 'hand', recipes: [], known: true })) });
  const ask = (label, a, f) => { for (const flip of [false, true]) { let ok = false, e; try { const R = analyse(world(a, flip)); ok = f(R, (x, y) => R.M.find(m => m.x === (flip ? y : x) && m.y === (flip ? x : y) && m.T > 5)); } catch (q) { e = q; } if (!ok) { bad++; console.log('FAIL ' + label + (flip ? ', turned' : '') + (e ? ': ' + e.stack.split('\n').slice(0, 3).join(' ') : '')); } else if (!flip) console.log('ok   ' + label); } };
  const at0 = [[F, 0, 0, 1, null, 'iron-plate'], [F, 20, 0, 1, null, 'iron-plate']];
  ask('between two furnaces is a pocket, waiting since they stood', [...at0, [A, 10.5, .5, 30, null, 'pipe']], (R, m) => m(10.5, .5).ground === 'pocket' && Math.abs(m(10.5, .5).wait - 29) <= 1.5 && m(10.5, .5).series === 'first');
  ask('beside them is the edge', [...at0, [A, 26.5, .5, 30, null, 'pipe']], (R, m) => m(26.5, .5).ground === 'edge');
  ask('far off is a new site', [...at0, [A, 60.5, .5, 30, null, 'pipe']], (R, m) => m(60.5, .5).ground === 'out');
  ask('its own companions close nothing in', [...at0.slice(0, 1), [A, 5.5, .5, 30, null, 'pipe'], [A, 9.5, .5, 31, null, 'pipe'], [A, 13.5, .5, 32, null, 'pipe']], (R, m) => m(9.5, .5).ground === 'edge');
  ask('ground cleared for it is told, with what stood there', [...at0, ['iron-chest', 10.5, .5, 2, 29], [A, 10.5, .5, 30, null, 'pipe']], (R, m) => m(10.5, .5).ground === 'taken' && m(10.5, .5).old[0].n === 'iron-chest');
  ask('cleared long before is not', [...at0, ['iron-chest', 10.5, .5, 2, 9], [A, 10.5, .5, 30, null, 'pipe']], (R, m) => m(10.5, .5).ground === 'pocket');
  ask('an upgrade is no new building', [[F, 0, 0, 1, 40, 'iron-plate'], ['steel-furnace', 0, 0, 40, null, 'iron-plate', F], at0[1]], R => R.M.length === 2);
  ask('next to its kind, and away from it', [...at0, [F, 0, 4, 30, null, 'iron-plate'], [F, 50, 0, 30, null, 'iron-plate']], (R, m) => m(0, 4).series === 'next' && m(50, 0).series === 'away' && R.all.find(q => q.series === 'away').room === true);
  const ring = []; for (let x = -5; x <= 5; x++) for (let y = -5; y <= 5; y++) if (Math.abs(x) > 1 || Math.abs(y) > 1) ring.push(['iron-chest', x + .5 - .5 + .5, y + .5, 2]);
  ask('no room beside its kind', [[F, 0, 0, 1, null, 'iron-plate'], ...ring.filter(q => !(Math.abs(q[1]) < 1 && Math.abs(q[2]) < 1)), [F, 40, 0, 30, null, 'iron-plate']], R => R.all.find(q => q.series === 'away').room === false);
  const col = (x, y, t, n = 5, r = 'iron-plate') => Array.from({ length: n }, (_, i) => [F, x, y + 2 * i, t, null, r]), how = (R, t) => rows(R).R.find(r => r.T === t);
  ask('a row that goes on from the end', [...col(0, 0, 1), ...col(0, 14, 20)], R => how(R, 20).how === 'on' && how(R, 20).d === 4);
  ask('a row beside', [...col(0, 0, 1), ...col(9, 0, 20)], R => how(R, 20).how === 'beside');
  ask('a row apart, with room by the old one', [...col(0, 0, 1), ...col(60, 60, 20)], R => how(R, 20).how === 'apart' && how(R, 20).room === true);
  ask('the end of a row went to its own kind, a side to another', [...col(0, 0, 1), ...col(0, 10, 20), ...Array.from({ length: 5 }, (_, i) => [A, 3.5, .5 + 3 * i - 1, 30, null, 'pipe'])], R => { const q = rows(R).fate; return q.ends.own > 0 && !q.ends.other && q.sides.other > 0; });
  ask('how far a row can grow, past its own belt', [...col(0, 0, 1), ...Array.from({ length: 14 }, (_, i) => ['transport-belt', 2.5, i - 1.5, 1]), ...col(30, 0, 1)], R => { const q = grow(R).find(q => q.box[0] === -1 || q.box[1] === -1), d = q.sides.map(e => e.d).concat(q.ends.map(e => e.d)); return d.includes(26) && d.filter(v => v === 60).length === 3; });
  ask('inside the outline of then, or out of it', [...at0, [A, 10.5, .5, 30, null, 'pipe'], [A, 40.5, .5, 31, null, 'pipe']], R => { const q = outline(R)[0]; return q.later === 2 && q.inside === 1 && filled(R, [9, -1, 11, 1], 20) === 0; });
  ask('belts laid later between two rows', [...col(0, 0, 1), ...col(5, 0, 1), ...Array.from({ length: 10 }, (_, i) => ['transport-belt', 2.5, i - .5, 30])], R => { const q = lines(R).aisle; return q.n >= 9 && q.free === q.n; });
  console.log(bad ? bad + ' failed' : 'all right'); return bad;
}
module.exports = { analyse, report, grow, outline, filled, rows, lines, rowReport, lineReport, C, label };
if (require.main === module) {
  const [o, a] = L.options(process.argv.slice(2)), opt = k => { const i = a.indexOf(k); return i < 0 ? undefined : +a[i + 1]; }; if (a.includes('--selftest')) process.exit(selftest() ? 1 : 0);
  if (opt('--near')) C.NEAR = opt('--near'); if (opt('--lag')) C.LAG = opt('--lag');
  const W = L.load(o); if (!W.logged && !a.includes('--grow')) { console.log('журнала нет: что когда построено, неизвестно'); process.exit(1); }
  const A = analyse(W);
  if (a.includes('--outline')) for (const q of outline(A)) console.log(`${String(q.t).padStart(4)} мин | ${q.w}x${q.h}, машин ${q.n} | построено позже ${q.later}, внутри этих границ ${pct(q.inside, q.later)}`);
  else if (a.includes('--fill')) { const b = a[a.indexOf('--fill') + 1].split(',').map(Number); let was = -1; for (let t = 5; t <= W.end; t += 1) { const v = Math.round(100 * filled(A, b, t)); if (v !== was) console.log(`${t} мин: ${v} %`); was = v; } }
  else if (a.includes('--grow')) for (const q of grow(A)) { const f = e => `${e.d}${e.by ? ' до: ' + e.by : e.d ? '+' : ''}${e.at ? ' через ' + e.at : ''}`; console.log(`${q.kind} ×${q.n} | [${q.box}] | длина ${q.len} | концы ${q.ends.map(f).join(', ')} | бока ${q.sides.map(f).join(', ')}`); }
  else if (a.includes('--rows')) console.log(rowReport(A, a.includes('--all')));
  else if (a.includes('--lines')) console.log(lineReport(A));
  else if (a.includes('--list')) for (const q of A.all.filter(q => q.n >= 4)) console.log(`${num(q.T).padStart(6)} мин | ${label(q.p)} ×${q.n} | [${q.box}] | ${GROUND[q.ground]}${q.wait ? `, ждал ${num(q.wait)} мин` : ''} | ${SERIES[q.series]}${q.series === 'away' ? q.room ? ', хотя место рядом было' : ', рядом места не было' : ''}`);
  else console.log(report(A));
}
