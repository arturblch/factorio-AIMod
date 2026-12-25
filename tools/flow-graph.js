#!/usr/bin/env node
/* A base as a graph of flows: what makes what, what takes it, over what, how much is asked and how much there is. Plain data with no picture in
   it and nothing of Factorio's own: an algorithm, a report or a drawing read the same file. `read-base.js --graph` makes one from a save.

     node tools/flow-graph.js <graph.json>                        what holds the goal, read from the graph alone
     node tools/flow-graph.js --diff <before.json> <after.json>   what a change did to the base, as data (in words: read-base.js --compare)

   Numbers are pieces a minute, shares are 0..1 of the time watched.

   { format: 'flow-graph', version: 1, source, minute,
     goal:  { id, step, sink, rate, rate_from, want: {item: rate}, left: {item: pieces},
              deeds: [{tech, kind, item}] }                                 what opens by a deed (mine, craft, launch), not by pieces     sink: the `gives` of the nodes the goal is reached at; step: which goal it is, counted from the first
     items: { <item>: { need, can, now, stock, fluid, locked, of: {item: n} } }   need: worked back from `want`; can: all its makers at full work;
                                                                            of: what one piece is made of; locked: '', 'locked' (no machine can make it yet, by hand only), 'research' (no recipe yet)
     nodes: [ { id, machine, count, busy, idle,                             a block: machines of one product standing together
                gives: {item: {can, now}},
                takes: {item: {most, ways: {<way>: {n, hungry, short}}}},   n machines get it that way, hungry of them ever lack it, short: the mean time
                state: {work, full, short, dark}, why: {reason: share},     full: nobody takes the output; dark: no power, fuel or ore
                box: [x0, y0, x1, y1] } ]
     edges: [ { item, from, to, way, now } ]                                node to node; now: shared out by what the makers gave
     faults: [ { kind: 'foreign', item, nodes, at: [[x, y]] } ] }           what stands on a belt whose takers do not want it

   way: belt, direct (machine to machine), pipe: by itself. chest, hand, none: only a carrier brings it */
const fs = require('fs');
const CARRIED = new Set(['chest', 'hand', 'none']), sum = a => a.reduce((x, y) => x + y, 0), STOCK = 5; // minutes of the need in stock: more of it and the carrying is the brake

/* what is wrong with the data itself: a list of words, empty when it is sound */
function check(g) {
  const bad = [], ids = new Set(g.nodes.map(n => n.id)); if (ids.size !== g.nodes.length) bad.push('two nodes of one id');
  for (const n of g.nodes) { const s = sum(['work', 'full', 'short', 'dark'].map(k => n.state[k])); if (n.count && Math.abs(s - 1) > .02) bad.push(`${n.id}: the states add up to ${s.toFixed(2)}`);
    for (const [i, t] of Object.entries(n.takes)) { const c = sum(Object.values(t.ways).map(w => w.n)); if (c > n.count) bad.push(`${n.id}: ${c} of ${n.count} machines take ${i}`); } }
  for (const e of g.edges) { const to = g.nodes.find(n => n.id === e.to), from = g.nodes.find(n => n.id === e.from); if (!to || !from) bad.push(`an edge of ${e.item} to nowhere`); else if (!from.gives[e.item]) bad.push(`${e.from} does not make ${e.item}`); else if (!to.takes[e.item]) bad.push(`${e.to} does not take ${e.item}`); }
  for (const [i, v] of Object.entries(g.items)) { const c = sum(g.nodes.map(n => n.gives[i] ? n.gives[i].can : 0)); if (Math.abs(c - v.can) > .02 * c + .1) bad.push(`${i}: its makers can do ${c.toFixed(1)}, not ${v.can}`); }
  return bad;
}
/* from the goal up: for each thing it lacks the chain to the first link that is short of nothing itself. Kinds: nobody (no maker), locked (no machine
   can make it yet, by hand only), research (its recipe is not researched), gap (makers
   have it, only a carrier brings it and does not keep up), delivery (a way is there, the makers stand full), supply, machines */
function holds(g) {
  const by = new Map(g.nodes.map(n => [n.id, n])), sinks = g.nodes.filter(n => n.gives[g.goal.sink]), all = item => g.nodes.filter(n => n.gives[item]);
  const mean = (ns, f) => sum(ns.map(n => f(n) * n.count)) / Math.max(1, sum(ns.map(n => n.count)));
  const lackOf = (ns, item) => sum(ns.map(n => n.takes[item] ? sum(Object.values(n.takes[item].ways).map(w => w.n * w.short)) : 0)) / Math.max(1, sum(ns.map(n => n.count)));
  function link(takers, item, been) {
    let self = 0, carried = 0; for (const n of takers) for (const [way, w] of Object.entries((n.takes[item] || { ways: {} }).ways)) CARRIED.has(way) ? carried += w.hungry : self += w.hungry;
    const makers = all(item), v = g.items[item] || { need: 0, now: 0, stock: 0 }; if (!makers.length) return [{ kind: v.locked || 'nobody', item, to: takers.map(n => n.id) }];
    if (carried > self) { const step = { kind: 'gap', item, to: takers.map(n => n.id), from: makers.map(n => n.id), kept: v.stock < STOCK * v.need && mean(makers, n => n.state.full) < .5 }; return step.kept && v.now < .98 * v.need ? [step, ...maker(makers, item, been)] : [step]; }
    const near = [...new Set(g.edges.filter(e => e.item === item && !CARRIED.has(e.way) && takers.some(n => n.id === e.to && Object.entries((n.takes[item] || { ways: {} }).ways).some(([w, q]) => !CARRIED.has(w) && q.short > 0))).map(e => by.get(e.from)))];
    return maker(near.length ? near : makers, item, been);
  }
  function maker(ns, item, been) {
    const st = Object.fromEntries(['full', 'short', 'dark'].map(k => [k, mean(ns, n => n.state[k])])), step = { item, from: ns.map(n => n.id) };
    if (st.full >= .15 && st.full >= st.short && st.full >= st.dark) return [{ kind: 'delivery', ...step }];
    if (st.dark > st.short && st.dark > .1) return [{ kind: 'supply', ...step }];
    const lacks = [...new Set(ns.flatMap(n => Object.keys(n.takes)))].map(i => [i, lackOf(ns, i)]).sort((a, b) => b[1] - a[1])[0];
    if (lacks && lacks[1] > 0 && st.short >= .1 && !ns.some(n => been.includes(n.id))) return [{ kind: 'waits', ...step }, ...link(ns.filter(n => n.takes[lacks[0]]), lacks[0], [...been, ...step.from])];
    return [{ kind: 'machines', ...step }];
  }
  return Object.keys(g.goal.want).map(item => ({ item, share: lackOf(sinks, item) })).filter(q => !all(q.item).length || q.share > .05).sort((a, b) => b.share - a.share).map(q => ({ ...q, steps: link(sinks, q.item, []) }));
}
/* Two bases of about one minute, before a change and after it. Both are measured by the goal of the second. Of each product:
   hold: how many goal units a minute (packs of each colour) its machines are enough for; carried: the share of its takers' machines that
   only a carrier feeds; loads: how many machines that is (more of them: the carrier's round is longer, no better and no worse of itself); state: of its makers. The weakest link is the least hold of all. signs: what speaks for better (+1) and worse (-1);
   verdict: same, better, worse, mixed. It judges the base, not the game: a milestone's minute has the last word */
const LIM = { hold: .05, state: .1, carried: .1, minute: 2, left: 3 }; // left: in minutes of the goal's rate, as far as two games of one order lie apart
function diff(a, b) {
  const rate = b.goal.rate, ends = g => holds(g).map(c => { const s = c.steps[c.steps.length - 1]; return { for: c.item, kind: s.kind, item: s.item, kept: !!s.kept, share: c.share }; });
  const side = (g, item, need) => { const own = g.nodes.filter(n => n.gives[item]), n = sum(own.map(q => q.count)), ways = g.nodes.flatMap(q => Object.entries((q.takes[item] || { ways: {} }).ways)), all = sum(ways.map(([, w]) => w.n));
    const v = g.items[item], can = v ? v.can : sum(own.map(q => q.gives[item].can)); return { n, can, now: v ? v.now : null, hold: need > 0 ? can * rate / need : null, loads: sum(ways.filter(([w]) => CARRIED.has(w)).map(([, w]) => w.n)), carried: all ? sum(ways.filter(([w]) => CARRIED.has(w)).map(([, w]) => w.n)) / all : null, state: Object.fromEntries(['work', 'full', 'short', 'dark'].map(k => [k, n ? sum(own.map(q => q.state[k] * q.count)) / n : 0])) }; };
  const items = Object.entries(b.items).filter(([, v]) => v.need > 0).map(([item, v]) => ({ item, need: v.need, a: side(a, item, v.need), b: side(b, item, v.need) }));
  const least = k => items.reduce((m, q) => !m || q[k].hold < m.hold ? { item: q.item, hold: q[k].hold } : m, null), weak = { a: least('a'), b: least('b') };
  const sinks = g => { const s = g.nodes.filter(n => n.gives[g.goal.sink]), n = sum(s.map(q => q.count)); return { n, work: n ? sum(s.map(q => q.state.work * q.count)) / n : 0 }; }, labs = { a: sinks(a), b: sinks(b) };
  const fault = g => [...new Set(g.faults.map(f => f.item + ' > ' + [...new Set(f.nodes.flatMap(id => { const n = g.nodes.find(q => q.id === id); return n ? Object.keys(n.gives) : [id]; }))].join('+')))], fa = fault(a), fb = fault(b);
  const key = e => [e.for, e.kind, e.item].join(), ea = ends(a), eb = ends(b), same = a.goal.id === b.goal.id, left = g => Math.max(0, ...Object.values(g.goal.left)), notes = [], signs = [], sign = (by, what, more) => signs.push({ by, what, ...more });
  if (!same) notes.push('goals'); if (Math.abs(a.minute - b.minute) > LIM.minute) notes.push('minutes'); if (same && a.goal.rate !== b.goal.rate) notes.push('rates'); for (const [k, g] of [['a', a], ['b', b]]) if (check(g).length) notes.push('unsound ' + k);
  const more = (x, y, lim) => y > x * (1 + lim) + 1e-9 ? 1 : x > y * (1 + lim) + 1e-9 ? -1 : 0;
  const w = weak.a && more(weak.a.hold, weak.b.hold, LIM.hold); if (w) sign(w, 'weakest', { a: weak.a, b: weak.b });
  const fed = [...ea, ...eb].some(e => e.kind === 'gap' && b.goal.want[e.item]); if (fed) notes.push('labs stock'); // what the carrier left in them just before says nothing of the base
  else if (Math.abs(labs.b.work - labs.a.work) >= LIM.state) sign(Math.sign(labs.b.work - labs.a.work), 'labs', { a: labs.a.work, b: labs.b.work });
  if (!same && a.goal.step !== b.goal.step) sign(b.goal.step > a.goal.step ? 1 : -1, 'goal', { a: a.goal.id, b: b.goal.id });
  if (same && !notes.includes('minutes') && Math.abs(left(a) - left(b)) > LIM.left * rate) sign(left(b) < left(a) ? 1 : -1, 'left', { a: left(a), b: left(b) });
  for (const q of items) { q.changed = []; const d = more(q.a.hold, q.b.hold, LIM.hold); if (d) { q.changed.push('hold'); if (Math.min(q.a.hold, q.b.hold) < rate) sign(d, 'hold', { item: q.item, a: q.a.hold, b: q.b.hold }); }
    if (q.a.carried !== null && q.b.carried !== null && Math.abs(q.a.carried - q.b.carried) >= LIM.carried) { q.changed.push('carried'); sign(q.b.carried < q.a.carried ? 1 : -1, 'carried', { item: q.item, a: q.a.carried, b: q.b.carried }); }
    if (q.a.n && q.b.n) for (const k of ['work', 'full', 'short', 'dark']) if (Math.abs(q.a.state[k] - q.b.state[k]) >= LIM.state) q.changed.push(k);
    if (q.changed.includes('dark')) sign(q.b.state.dark < q.a.state.dark ? 1 : -1, 'dark', { item: q.item, a: q.a.state.dark, b: q.b.state.dark }); }
  for (const f of fb.filter(f => !fa.includes(f))) sign(-1, 'fault', { fault: f }); for (const f of fa.filter(f => !fb.includes(f))) sign(1, 'fault', { fault: f });
  const up = signs.some(s => s.by > 0), down = signs.some(s => s.by < 0);
  return { goal: { a: a.goal.id, b: b.goal.id }, minute: { a: a.minute, b: b.minute }, rate, notes, verdict: up && down ? 'mixed' : up ? 'better' : down ? 'worse' : 'same', signs, weak, labs, left: { a: left(a), b: left(b) }, ends: { gone: ea.filter(e => !eb.some(q => key(q) === key(e))), came: eb.filter(e => !ea.some(q => key(q) === key(e))), stay: eb.filter(e => ea.some(q => key(q) === key(e))) }, items };
}
module.exports = { check, holds, diff, CARRIED };
if (require.main === module && process.argv[2] === '--diff') console.log(JSON.stringify(diff(...process.argv.slice(3, 5).map(f => JSON.parse(fs.readFileSync(f, 'utf8')))), null, 1));
else if (require.main === module) {
  const f = process.argv[2]; if (!f) { console.log('node tools/flow-graph.js <graph.json>'); process.exit(1); }
  const g = JSON.parse(fs.readFileSync(f, 'utf8')), bad = check(g); console.log(`${g.source}, minute ${g.minute}: ${g.nodes.length} nodes, ${g.edges.length} edges; goal ${g.goal.id} at ${g.goal.rate} a minute`);
  for (const d of g.goal.deeds || []) console.log(`${d.tech}: opened by ${d.kind} ${d.item || ''}, not by packs`);
  for (const h of holds(g)) { console.log(`${h.item}: short ${Math.round(100 * h.share)} % of the time`); for (const s of h.steps) console.log(`  ${s.kind}${s.kept ? ' (kept up so far)' : ''}: ${s.item}${s.from ? ' from ' + s.from.slice(0, 3).join(', ') : ''}${s.to ? ' to ' + s.to.slice(0, 3).join(', ') : ''}`); }
  for (const q of g.faults) console.log(`fault ${q.kind}: ${q.item} at ${q.nodes.join(', ')}`); for (const b of bad) console.log('UNSOUND  ' + b); process.exitCode = bad.length ? 1 : 0;
}
