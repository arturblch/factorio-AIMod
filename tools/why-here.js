/*
  Why an object stands on this very tile where explain-layout.js says only "packed" or "chosen". Node, no dependencies.

  Across (x) and along (y) are asked apart, and each axis by its two sides. What closes a side:
    own     its own link breaks, however it is moved (alone, with its own inserters, with its run of belt or pipe)
    held    the links would stand but a neighbour is in the way: the neighbour is pushed on, with all it runs into, until a
            link of somebody breaks or a belt stops the row. That one is the holder, not the neighbour
            (whatever was built later than the object is left out of the push: it was not there to hold anything)
    slide   the whole row could be pushed on and nothing breaks: only the wish to have no gap closes the side
    later   what is in the way was built later (more than WAVE minutes): the side was open when the object was put there
    swap    it could change places with the neighbour;  open: an equal tile is free
  An axis: link (own both sides, or a line of belt), wedged (closed both sides, one by a holder), leaned (closed on one side
  at most, the row could slide on the other), choice (some side later, swap or open). The object's class is its loosest axis.
  A choice is then compared with the tile it was not put on, by CRITERIA; each speaks for the place, against it, or is silent.
  "same as the others" is weak: it says why this one is not out of line, not why the line is here; so the line itself is moved
  too (row): if it runs into something at one of the copies, that is the reason, else only the likeness is left.

  node tools/why-here.js [box] [minute]            how many of each class, who holds, what speaks for a choice
  node tools/why-here.js <box> [minute] --list     a line for each object
  node tools/why-here.js <x,y> [minute]            one object in full, with the original it was copied from
  node tools/why-here.js --blocks <blocks.json>    a line for each block (its last stage)
  node tools/why-here.js --selftest
  Any of them: --base <name or dump.json> [--log <log.jsonl>], as in explain-layout.js. box: x0,y0,x1,y1; without one the
  base is split into blocks by find-blocks.js, a line for each. Without a minute: the end. Without a log what was built
  earlier or later is not known: "later" never comes up, and three of the criteria are silent.

  Limits: those of explain-layout.js; a criterion says a fact fits the place, not that the player thought of it.
*/
const L = require('./explain-layout.js');
const { links, broken, grid, at, inBox, tilesOf, swap, covers, dims, ownInserters, runOf, carries, isIns, isPole, isPipe, isDuct, isMachine, isDrill, isWell, isBelt, isSplit, ELECTRIC, reach, family, kindFor, oreAt, min, MOVES, DIRS, name } = L;
/* CODE: also run by the page of layout-page.js, which has the names above of its own */
const WAVE = 1.5, PUSH = 200;
const RU = { 'transport-belt': 'лента', 'fast-transport-belt': 'быстрая лента', 'underground-belt': 'подземка', splitter: 'разделитель', inserter: 'манипулятор', 'long-handed-inserter': 'длинный манипулятор', 'fast-inserter': 'быстрый манипулятор', 'burner-inserter': 'горелочный манипулятор',
  'small-electric-pole': 'столб', 'medium-electric-pole': 'средний столб', 'big-electric-pole': 'большой столб', 'stone-furnace': 'каменная печь', 'steel-furnace': 'стальная печь', 'assembling-machine-1': 'сборщик 1', 'assembling-machine-2': 'сборщик 2', lab: 'лаборатория', beacon: 'маяк',
  'chemical-plant': 'химзавод', 'oil-refinery': 'нефтезавод', 'electric-mining-drill': 'электробур', 'burner-mining-drill': 'горелочный бур', pipe: 'труба', 'pipe-to-ground': 'подземная труба', 'storage-tank': 'бак', pump: 'насос', boiler: 'котёл', 'steam-engine': 'паровая машина', 'rocket-silo': 'шахта', roboport: 'станция дронов', 'wooden-chest': 'сундук', 'iron-chest': 'сундук', 'steel-chest': 'сундук', 'passive-provider-chest': 'сундук снабжения', 'storage-chest': 'сундук хранения', 'requester-chest': 'сундук запроса', 'buffer-chest': 'буферный сундук', 'active-provider-chest': 'сундук выдачи',
  'fast-splitter': 'быстрый разделитель', 'fast-underground-belt': 'быстрая подземка', 'express-transport-belt': 'экспресс-лента', 'express-underground-belt': 'экспресс-подземка', 'express-splitter': 'экспресс-разделитель', 'bulk-inserter': 'пакетный манипулятор', substation: 'подстанция', 'assembling-machine-3': 'сборщик 3', 'electric-furnace': 'электропечь', pumpjack: 'станок-качалка', 'offshore-pump': 'береговой насос', 'gun-turret': 'турель', 'laser-turret': 'лазерная турель', radar: 'радар', 'solar-panel': 'солнечная панель', accumulator: 'аккумулятор' };
const LINK = { takes: 'берёт', gives: 'кладёт', taken: 'из него берут', given: 'в него кладут', drops: 'сброс руды', well: 'скважина под ним', ore: 'приём руды', next: 'продолжение ленты', prev: 'подвод ленты', stop: 'разделение полос', pair: 'пара под землёй', power: 'питание потребителя', powered: 'своё питание', wire: 'провод', pipe: 'жидкость', beam: 'действие маяка' };
const SIDE = { N: 'север', E: 'восток', S: 'юг', W: 'запад' }, CLASS = { link: 'связь', wedged: 'зажато', leaned: 'прижато', choice: 'выбор' }, ORDER = ['link', 'wedged', 'leaned', 'choice'];
const CRITERIA = { was: 'было занято раньше', need: 'понадобилось позже', reserve: 'другую клетку заняли позже', ore: 'больше руды под буром', power: 'питает больше', row: 'у других копий та клетка занята', alike: 'только одинаковость ряда' };
const ru = e => `${RU[e.n] || e.n} (${e.x}; ${e.y})`, mins = v => v.toFixed(1).replace('.', ',') + ' мин';
const line = e => carries(e) || isPipe(e.n);

/* the minute the object was first put on its tile: before its upgrades, and for a robot's work when the blueprint was laid */
function born(W, e) {
  if (e.born !== undefined) return e.born;
  if (!W.byPos) { W.byPos = new Map(); for (const s of W.spans) { const k = s.x + ',' + s.y; if (!W.byPos.has(k)) W.byPos.set(k, []); W.byPos.get(k).push(s); }
    W.laid = new Map(); for (const g of W.ghosts || []) { const k = g.n + '@' + g.x + ',' + g.y; if (!W.laid.has(k)) W.laid.set(k, []); W.laid.get(k).push(g.t); } }
  let s = e; for (let i = 0; i < 6 && s.was && family(s.was) === family(s.n); i++) { const o = (W.byPos.get(s.x + ',' + s.y) || []).find(q => q.n === s.was && Math.abs(q.to - s.from) < 3); if (!o) break; s = o; }
  if (s.born !== undefined) return s.born;
  if (e.age !== undefined) return e.age;
  const t = s.by === 'robot' ? (W.laid.get(s.n + '@' + s.x + ',' + s.y) || []).filter(q => q <= s.from).pop() : undefined;
  return e.age = min(t === undefined ? s.from : t);
}

/* the ground at a minute, ready for questions */
function ground(W, box, minute) {
  const list = at(W, minute).filter(e => inBox(e, [box[0] - 30, box[1] - 30, box[2] + 30, box[3] + 30]));
  const cells = new Map(); let far = 12; for (const e of list) { const k = Math.floor(e.x / 8) + ',' + Math.floor(e.y / 8); if (!cells.has(k)) cells.set(k, []); cells.get(k).push(e); if (isPole(e.n)) far = Math.max(far, kindFor(e.n).wire + 3); }
  return { W, minute, list, cells, far, g: grid(list), own: new Map(), then: new Map() };
}
/* all that a group moved by a tile or few can have to do with, in the order of the list */
function around(G, group) {
  let [a, b, c, d] = [Infinity, Infinity, -Infinity, -Infinity]; for (const e of group) { a = Math.min(a, e.x); b = Math.min(b, e.y); c = Math.max(c, e.x); d = Math.max(d, e.y); }
  const out = [], f = G.far + 5; for (let i = Math.floor((a - f) / 8); i <= Math.floor((c + f) / 8); i++) for (let j = Math.floor((b - f) / 8); j <= Math.floor((d + f) / 8); j++) { const q = G.cells.get(i + ',' + j); if (q) for (const e of q) out.push(e); }
  return out.sort((p, q) => p.id - q.id);
}
const mine = (G, e) => { if (!isMachine(e.n) && !isDrill(e.n)) return []; if (!G.own.has(e)) G.own.set(e, ownInserters(e, G.g, G.list)); return G.own.get(e); };
/* the links a group loses when it moves, and what is in its way */
function shift(G, group, dx, dy) {
  const own = new Set(group), g = { get: k => { const o = G.g.get(k); return own.has(o) ? undefined : o; } }, rest = around(G, group).filter(o => !own.has(o));
  const all = (a, b) => group.flatMap(e => links(e, g, rest, a, b).map(l => ({ ...l, id: e.id + '/' + l.id, e }))), hit = new Set();
  for (const e of group) for (const [x, y] of tilesOf(e, dx, dy)) { const o = g.get(x + ',' + y); if (o) hit.add(o); }
  return { hit: [...hit], lost: broken(all(0, 0), all(dx, dy), rest) };
}
/* a straight run of pipe through e along an axis */
function pipeRun(G, e, ax) { const v = ax === 'x' ? [1, 0] : [0, 1], run = [e]; for (const s of [1, -1]) for (let i = 1; ; i++) { const o = G.g.get(Math.floor(e.x + v[0] * i * s) + ',' + Math.floor(e.y + v[1] * i * s)); if (!o || !isPipe(o.n)) break; run.push(o); } return run; }
/* the axes along which a belt or a pipe is one tile of a line */
function along(G, e) {
  if (carries(e)) return e.d === undefined ? [] : [e.d === 0 || e.d === 8 ? 'y' : 'x'];
  if (!isPipe(e.n)) return []; const out = new Set();
  for (const l of links(e, G.g, G.list)) if (l.to && l.to !== e) { const [w, h] = dims(l.to.n, l.to.d); out.add(Math.abs(l.to.x - e.x) - w / 2 > Math.abs(l.to.y - e.y) - h / 2 ? 'x' : 'y'); }
  return [...out];
}

function side(G, e, k) {
  const [dx, dy] = MOVES[k], ax = dx ? 'x' : 'y', groups = [[e]], own = mine(G, e);
  if (own.length) groups.push([e, ...own]);
  if (carries(e) && !isSplit(e.n) && e.d !== undefined) groups.push(runOf(e, G.g)); else if (isPipe(e.n)) groups.push(pipeRun(G, e, ax === 'x' ? 'y' : 'x'));
  const tries = groups.map(s => ({ s, ...shift(G, s, dx, dy) })), good = tries.filter(t => !t.lost.length), clear = good.find(t => !t.hit.length);
  if (clear) { let room = 1; while (room < 4 && (q => !q.lost.length && !q.hit.length)(shift(G, clear.s, dx * (room + 1), dy * (room + 1)))) room++; return { type: 'open', room }; }
  const other = line(e) ? null : swap(e, dx, dy, around(G, [e])); if (other) return { type: 'swap', by: other, step: dims(e.n, e.d)[ax === 'x' ? 0 : 1] };
  if (!good.length) { const t = tries.sort((a, b) => a.lost.length - b.lost.length)[0]; return { type: 'own', link: t.lost[0].kind, to: t.lost[0].to, all: [...new Set(t.lost.map(l => l.kind))] }; }
  const t = good.sort((a, b) => a.hit.length - b.hit.length)[0], age = born(G.W, e), late = t.hit.filter(o => born(G.W, o) > age + WAVE);
  if (late.length === t.hit.length) return { type: 'later', by: late.sort((a, b) => born(G.W, a) - born(G.W, b))[0], first: t.hit.length };
  // push the row on
  const depth = new Map(t.s.map(o => [o, 0])), queue = [...t.s]; let young;
  for (let i = 0; i < queue.length && queue.length < PUSH; i++) for (const [x, y] of tilesOf(queue[i], dx, dy)) {
    const o = G.g.get(x + ',' + y); if (!o || depth.has(o)) continue; if (born(G.W, o) > age + WAVE) { young = young || o; continue; } const n = depth.get(queue[i]) + 1;
    if (line(o)) return { type: 'held', by: o, steps: n, link: 'line', row: queue.length };
    for (const q of [o, ...mine(G, o)]) if (!depth.has(q)) { depth.set(q, n); queue.push(q); }
  }
  const lost = shift(G, queue, dx, dy).lost.filter(l => !l.to || born(G.W, l.to) <= age + WAVE).sort((a, b) => depth.get(a.e) - depth.get(b.e))[0];
  return lost ? { type: 'held', by: lost.e, steps: depth.get(lost.e), link: lost.kind, to: lost.to, row: queue.length } : { type: 'slide', row: queue.length, young };
}

/* ---- the place against the tile it was not put on: > 0 for, < 0 against ---- */
const twinsOf = (G, e) => G.list.filter(o => o !== e && family(o.n) === family(e.n) && (!isIns(e.n) || reach(o.n) === reach(e.n)) && Math.abs(o.x - e.x) < 30 && Math.abs(o.y - e.y) < 30);
/* where the object stands from the nearest machine: two objects are copies of one another only if this is the same */
function seat(G, e) {
  if (e.seat !== undefined) return e.seat; let best = null, far = Infinity;
  for (const o of G.list) if (o !== e && (isMachine(o.n) || isDrill(o.n)) && Math.abs(o.x - e.x) < 7 && Math.abs(o.y - e.y) < 7) { const q = Math.hypot(o.x - e.x, o.y - e.y) + (o.y - e.y) * 1e-3 + (o.x - e.x) * 1e-4; if (q < far) { far = q; best = o; } }
  return e.seat = best ? `${family(best.n)} ${best.x - e.x} ${best.y - e.y}` : '';
}
/* has the place twins at an even step on the axis: both sides, or two on one side */
function even(twins, x, y, ax) {
  const row = new Set(twins.filter(o => Math.abs((ax === 'x' ? o.y - y : o.x - x)) < .1).map(o => Math.round((ax === 'x' ? o.x - x : o.y - y) * 2) / 2));
  for (let p = 2; p <= 14; p++) if (row.has(p) && row.has(-p) || row.has(p) && row.has(2 * p) || row.has(-p) && row.has(-2 * p)) return p; return 0;
}
/* tiles of the drill's own ore in its reach if it stood dx, dy away; what is left at the save, so a drill has eaten of its own */
function oreUnder(e, dx, dy) {
  if (!e.ore || !oreAt) return null; const R = kindFor(e.n).radius, x = e.x + dx, y = e.y + dy; let n = 0;
  for (let i = Math.floor(x - R); i <= Math.floor(x + R); i++) for (let j = Math.floor(y - R); j <= Math.floor(y + R); j++) { const o = oreAt(i, j); if (o === undefined) return null; if (o === e.ore) n++; } return n;
}
function compare(G, e, k, s) {
  const step = s.step || 1, dx = MOVES[k][0] * step, dy = MOVES[k][1] * step, ax = dx ? 'x' : 'y', out = [], say = (id, v, text) => out.push({ id, v, text });
  const tiles = new Set(tilesOf(e, dx, dy).map(String)), here = new Set(tilesOf(e).map(String)), age = born(G.W, e);
  const onto = o => tilesOf(o).some(p => tiles.has(String(p)) && !here.has(String(p)));
  // what stood there when the object was put down and is gone now, and what came there while it still stands
  if (s.type === 'open') { const near = G.W.spans.filter(o => Math.abs(o.x - e.x) < 9 && Math.abs(o.y - e.y) < 9 && !(o.x === e.x && o.y === e.y));
    const was = near.find(o => born(G.W, o) < age && min(o.to) > age && min(o.to) <= G.minute && onto(o)); if (was) say('was', 1, `там стоял ${ru(was)}, снят на ${mins(min(was.to))}`);
    const next = near.filter(o => min(o.from) > G.minute && o.from < e.to && onto(o)).sort((a, b) => a.from - b.from)[0]; if (next) say('reserve', 1, `там позже встал ${ru(next)}, ${mins(min(next.from))}`); }
  if (s.type === 'later') say('reserve', 1, `там позже встал ${ru(s.by)}, ${mins(born(G.W, s.by))}, на ${mins(born(G.W, s.by) - age)} позже`);
  if (s.type === 'swap' && Math.abs(born(G.W, s.by) - age) > WAVE) { if (born(G.W, s.by) < age) say('was', 1, `место уже занимал ${ru(s.by)}`); else say('reserve', 1, `там позже встал ${ru(s.by)}`); }
  // a link it gets later on this tile and would not on the other
  const end = Math.min(min(e.to), G.W.end) - .05; if (end > G.minute + .5 && s.type !== 'swap') { const t = end.toFixed(1); if (!G.then.has(t)) G.then.set(t, ground(G.W, [e.x, e.y, e.x, e.y], end)); let T = G.then.get(t), o = T.list.find(q => q.x === e.x && q.y === e.y);
    if (!o) { T = ground(G.W, [e.x, e.y, e.x, e.y], end); G.then.set(t, T); o = T.list.find(q => q.x === e.x && q.y === e.y); }
    const lost = o && shift(T, [o], dx, dy).lost, now = new Set(shift(G, [e], dx, dy).lost.map(l => l.kind)), fresh = lost && lost.find(l => !now.has(l.kind)); if (fresh) say('need', 1, `к ${mins(end)} держит новая связь: ${LINK[fresh.kind]}${fresh.to ? ', ' + ru(fresh.to) : ''}`); }
  if (isPole(e.n)) { const n = p => G.list.filter(o => ELECTRIC(o.n) && covers(p, o)).length, a = n(e), b = n({ ...e, x: e.x + dx, y: e.y + dy }); if (a !== b) say('power', a - b, `накрывает ${a}, там накрывал бы ${b}`); }
  if (isDrill(e.n) && !isWell(e.n)) { const a = oreUnder(e, 0, 0), b = oreUnder(e, dx, dy); if (a !== null && a !== b) say('ore', a - b, `под буром ${a} кл. своей руды, там было бы ${b}`); }
  if (!line(e)) {
    const all = twinsOf(G, e), tw = all.filter(o => o !== s.by), a = even(tw, e.x, e.y, ax), b = even(tw, e.x + dx, e.y + dy, ax), beside = (x, y) => tw.filter(o => ax === 'y' ? Math.abs(o.y - y) < .1 && Math.abs(o.x - x) < 12 : Math.abs(o.x - x) < .1 && Math.abs(o.y - y) < 12);
    const here = beside(e.x, e.y).length, there = beside(e.x + dx, e.y + dy).length, v = Math.sign((a ? 1 : 0) - (b ? 1 : 0)) || Math.sign(here - there);
    // the copies: the same thing turned the same way at the same side of its machine, in its row and its column, all moved at once
    const row = v > 0 && s.type === 'open' ? [e, ...all.filter(o => o.n === e.n && o.d === e.d && seat(G, o) === seat(G, e) && (Math.abs(o.x - e.x) < .1 || Math.abs(o.y - e.y) < .1) && Math.abs(born(G.W, o) - age) <= WAVE)] : [];
    if (row.length > 1) { const stop = row.map(o => shift(G, [o], dx, dy)).map((q, i) => ({ o: row[i], ...q })).filter(q => q.hit.some(h => !row.includes(h) && born(G.W, h) <= age + WAVE) || q.lost.length); if (stop.length >= row.length / 5) { const q = stop[0], h = q.hit.find(h => !row.includes(h)); say('row', stop.length, `у ${stop.length} из ${row.length} таких же сдвиг невозможен, например у (${q.o.x}; ${q.o.y}): ${h ? 'там ' + ru(h) : 'рвётся «' + LINK[q.lost[0].kind] + '»'}`); } }
    if (v) say('alike', v, v > 0 ? `такие же стоят ${a ? `с шагом ${a}` : 'в одну линию'}, этот выбился бы из ряда` : `с такими же ровно стоял бы как раз там`);
  }
  return out;
}

function axis(G, e, ax, lines) {
  if (lines.includes(ax)) return { cls: 'link', line: true };
  const keys = ax === 'x' ? ['W', 'E'] : ['N', 'S'], sides = keys.map(k => ({ k, ...side(G, e, k) })), t = sides.map(s => s.type), closed = q => q === 'own' || q === 'held';
  const cls = t.some(q => q === 'open' || q === 'swap' || q === 'later') ? 'choice' : t.includes('slide') ? 'leaned' : t.includes('held') ? 'wedged' : 'link', out = { cls, sides };
  if (cls === 'choice') { out.facts = []; for (const s of sides) if (!closed(s.type) && s.type !== 'slide') for (const f of compare(G, e, s.k, s)) out.facts.push({ ...f, k: s.k });
    // the first criterion that speaks for the place, and none against it by the same measure, is taken as the reason
    out.why = Object.keys(CRITERIA).find(id => { const f = out.facts.filter(q => q.id === id); return f.some(q => q.v > 0) && f.every(q => q.v > 0); }) || null; }
  return out;
}
/* why one object stands here */
function why(G, e) {
  if (e.d === undefined && (isIns(e.n) || carries(e) || isDuct(e.n))) return { e, cls: 'unknown', x: {}, y: {} };
  const lines = along(G, e), x = axis(G, e, 'x', lines), y = axis(G, e, 'y', lines), cls = ORDER[Math.max(ORDER.indexOf(x.cls), ORDER.indexOf(y.cls))], free = [x, y].filter(a => a.cls === 'choice');
  return { e, cls, x, y, reasons: free.map(a => a.why).filter(Boolean), open: free.some(a => !a.why) };
}
const HOLD = s => s.link === 'line' ? `дальше идёт ${ru(s.by)}` : `порвётся чужая связь «${LINK[s.link]}»: ${ru(s.by)}${s.to ? ' — ' + ru(s.to) : ''}`;
function sideText(s) {
  if (s.type === 'own') return `рвётся своя связь: ${s.all.map(k => LINK[k]).join(', ')}${s.to ? ` (${ru(s.to)})` : ''}`;
  if (s.type === 'held') return `стоит сосед; если толкнуть ряд, ${HOLD(s)}${s.steps > 1 ? ` (${s.steps}-й в ряду)` : ''}`;
  if (s.type === 'slide') return `стоит сосед, но весь ряд (${s.row} об.) отошёл бы без потерь: держит только плотность${s.young ? `; позже за ним встал ${ru(s.young)}` : ''}`;
  if (s.type === 'later') return `сейчас занято: ${ru(s.by)}, но при постановке было свободно`;
  if (s.type === 'swap') return `можно поменяться местами: ${ru(s.by)}`; return `свободно, связи целы на ${s.room}${s.room === 4 ? '+' : ''} кл.`;
}
function axisText(a) {
  if (a.line) return ['связь: клетка линии, без неё линия разорвана'];
  const T = { link: 'своя связь с обеих сторон', wedged: 'зажато: ряд некуда подвинуть', leaned: 'прижато: ряд мог бы отойти, но появилась бы щель', choice: a.why ? 'выбор, довод: ' + CRITERIA[a.why] : 'выбор без найденной причины' };
  return [T[a.cls], ...a.sides.map(s => `  ${SIDE[s.k]}: ${sideText(s)}`), ...(a.facts || []).map(f => `  ${f.v > 0 ? 'за' : 'против'} (${SIDE[f.k]}): ${f.text}`)];
}
/* the counts of many answers; lines of belt and pipe apart, as each of their tiles counts */
function count(R) {
  const c = { n: 0, line: 0, unknown: 0, cls: {}, holders: {}, reasons: {}, none: 0, facts: {} }, add = (o, k) => { o[k] = (o[k] || 0) + 1; };
  for (const r of R) {
    if (r.cls === 'unknown') { c.unknown++; continue; } if (line(r.e)) { c.line++; continue; } c.n++; add(c.cls, r.cls);
    if (r.cls === 'wedged' || r.cls === 'leaned') { const s = [r.x, r.y].filter(a => a.cls === r.cls).flatMap(a => a.sides).filter(q => q.type === 'held' || q.type === 'own').sort((a, b) => (a.steps || 0) - (b.steps || 0)); const q = s.find(p => p.type === 'held') || s[0]; add(c.holders, !q ? 'никто: ряд свободен с обеих сторон' : q.type === 'own' ? 'своя связь с другой стороны' : (q.link === 'line' ? 'лента или труба за рядом' : 'чужая связь: ' + LINK[q.link]) + (r.box && !inBox(q.by, r.box) ? ' (вне блока)' : '')); }
    if (r.cls === 'choice') { if (r.open || !r.reasons.length) c.none++; else add(c.reasons, r.reasons.sort((a, b) => Object.keys(CRITERIA).indexOf(b) - Object.keys(CRITERIA).indexOf(a))[0]); for (const f of [...(r.x.facts || []), ...(r.y.facts || [])]) { c.facts[f.id] = c.facts[f.id] || [0, 0]; c.facts[f.id][f.v > 0 ? 0 : 1]++; } }
  }
  return c;
}
/* END OF CODE */

/* the way back from a pasted object to the one the player built: [minute of the paste, x, y] for each copy */
function originals(W, e) {
  const out = []; let [x, y, t0] = [e.x, e.y, Infinity];
  for (let i = 0; i < 5; i++) {
    const g = W.ghosts.filter(q => q.x === x && q.y === y && q.t < t0 && family(q.n) === family(e.n)).pop(); if (!g) break;
    const l = L.lineage(W, 15, g.t)[0]; if (!l || l.hit < l.n * .9) break; [x, y] = l.back(x, y); t0 = g.t; out.push([min(g.t), x, y]);
  }
  return out;
}
function run(W, box, minute) { const G = ground(W, box, minute); return G.list.filter(e => inBox(e, box)).map(e => ({ ...why(G, e), box })); }
const pct = (a, b) => b ? Math.round(100 * a / b) + '%' : '-', sorted = o => Object.entries(o).sort((a, b) => b[1] - a[1]);
function report(c) {
  const out = [`объектов без лент и труб: ${c.n}; клеток линий: ${c.line}; направление неизвестно: ${c.unknown}`];
  for (const k of ORDER) out.push(`${CLASS[k].padEnd(8)} ${String(c.cls[k] || 0).padStart(4)}  ${pct(c.cls[k] || 0, c.n)}`);
  if (sorted(c.holders).length) out.push('кто держит зажатые и прижатые:', ...sorted(c.holders).map(([k, v]) => `  ${v}  ${k}`));
  if (c.cls.choice) out.push('довод за выбранное место:', ...sorted(c.reasons).map(([k, v]) => `  ${v}  ${CRITERIA[k]}`), `  ${c.none}  не найден`, 'насколько довод различает место и соседнюю клетку (за / против):', ...sorted(c.facts).map(([k, v]) => `  ${CRITERIA[k]}: ${v.join(' / ')}`));
  return out.join('\n');
}

/* small grounds whose answer is known */
function selftest(turned = false, bad = 0) {
  const F = 'steel-furnace', I = 'inserter', B = 'transport-belt', P = 'small-electric-pole', A = 'assembling-machine-2', KINDS = JSON.parse(require('fs').readFileSync(require('path').join(__dirname, 'layout-kinds.json')));
  const SWAP = { 0: 12, 12: 0, 4: 8, 8: 4 };
  const world = a => L.use({ kinds: KINDS, ore: null, end: 100, ghosts: [], spans: a.map(q => turned ? [q[0], q[2], q[1], SWAP[q[3]], ...q.slice(4)] : q).map(([n, x, y, d, from = 0, to = Infinity, was]) => ({ n, x, y, d, from: from * 3600, to: to === Infinity ? to : to * 3600, by: 'hand', recipes: [], was })) });
  const ask = (label, a, m, [x, y], test) => { if (turned) { [x, y] = [y, x]; label += ', turned'; } const W = world(a); let r = run(W, [x - .01, y - .01, x + .01, y + .01], m)[0], ok = false; if (turned && r) r = { ...r, x: r.y, y: r.x }; try { ok = !!r && test(r); } catch (q) { ok = false; } if (!ok) { bad++; console.log('FAIL', label, r && JSON.stringify({ cls: r.cls, x: r.x, y: r.y }, (k, v) => k === 'by' || k === 'to' ? v && ru(v) : v)); } else console.log('ok  ', label); };
  const belt = (x, y0, y1) => { const o = []; for (let y = y0; y <= y1; y++) o.push([B, x + .5, y + .5, 0]); return o; };
  const cell = (y, t = 0) => [[F, 3, y + 1, 0, t], [I, 1.5, y + .5, 12, t], [I, 4.5, y + .5, 12, t]];
  // belts at x 0 and 5, furnaces between them: x is a link, y depends on what is above and below
  const two = [...belt(0, -5, 20), ...belt(5, -5, 20)], bar = y => [1, 2, 3, 4].map(x => [B, x + .5, y + .5, 4]);
  ask('a furnace alone can go either way along the belts', [...two, ...cell(4), [P, 1.5, 5.5]], 1, [3, 5], r => r.x.cls === 'link' && r.y.cls === 'choice');
  ask('three furnaces between two bars are wedged, by the bar', [...two, ...bar(3), ...cell(4), ...cell(6), ...cell(8), ...bar(10)], 1, [3, 7], r => r.y.cls === 'wedged' && r.y.sides.every(s => s.link === 'line' && s.steps === 2));
  ask('against one bar the row is leaned', [...two, ...bar(3), ...cell(4), ...cell(6), ...cell(8)], 1, [3, 7], r => r.y.cls === 'leaned' && r.y.sides[0].type === 'held' && r.y.sides[1].type === 'slide' && r.cls === 'leaned');
  ask('a neighbour built later is no cause', [...two, ...bar(3), ...cell(4), ...cell(6, 9)], 10, [3, 5], r => r.y.sides[1].type === 'later' && r.y.why === 'reserve');
  ask('a neighbour of the same minute is', [...two, ...bar(3), ...cell(4), ...cell(6, 1)], 10, [3, 5], r => r.y.sides[1].type === 'slide');
  ask('an upgrade does not make it younger', [...two, ...bar(3), ['stone-furnace', 3, 5, 0, 0, 8], [F, 3, 5, 0, 8, Infinity, 'stone-furnace'], ...cell(4).slice(1), ...cell(6)], 10, [3, 7], r => r.y.sides[0].type === 'held');
  ask('what stood there first and is gone is the reason', [...two, ...cell(4, 5), ['iron-chest', 1.5, 5.5, 0, 0, 7], [P, 1.5, 3.5]], 10, [1.5, 4.5], r => r.y.why === 'was');
  ask('what comes there later is told', [...two, ...cell(4), [P, 1.5, 3.5], [P, 1.5, 5.5, 0, 20]], 10, [1.5, 4.5], r => r.y.why === 'reserve');
  ask('an even step speaks for the place', [...two, ...cell(0), ...cell(4), ...cell(8), [P, 1.5, 5.5 - 2]], 1, [1.5, 4.5], r => r.y.why === 'alike');
  ask('and against one that breaks it', [...two, ...cell(0), [F, 3, 5, 0], [I, 1.5, 5.5, 12], ...cell(8)], 1, [1.5, 5.5], r => r.y.facts.some(f => f.id === 'alike' && f.v < 0) && !r.y.why);
  ask('a taken tile at one copy holds the whole row', [...two, ...cell(0), ...cell(4), ...cell(8), [P, 1.5, 9.5]], 1, [1.5, 4.5], r => r.y.why === 'row');
  ask('one at another tile of its machine is no copy', [...two, ...cell(0), ...cell(4), ...cell(8), [I, 1.5, 9.5, 12]], 1, [1.5, 4.5], r => r.y.facts.some(f => f.id === 'row' && f.text.startsWith('у 1 из 3 ')));
  ask('a pole that covers more here', [[P, .5, .5], [P, -3.5, .5], [I, -1.5, .5, 4], [I, -1.5, 1.5, 4], [I, 2.5, 1.5, 4], [P, 5.5, 1.5]], 1, [.5, .5], r => r.x.why === 'power');
  ask('a direct insertion holds both machines across', [[A, 1.5, 1.5, 0], [I, 3.5, 1.5, 12], [A, 5.5, 1.5, 0]], 1, [3.5, 1.5], r => r.x.cls === 'link' && r.y.cls === 'choice');
  ask('a belt tile is a link along and does not count as packed', two, 1, [.5, 5.5], r => r.y.line);
  // the look into a later minute must leave this one as it was
  { const W = world([...two, ...cell(4), ...cell(6), [P, 1.5, 3.5], [P, 1.5, 9.5, 0, 20], [P, 1.5, 12.5, 0, 0, 5]].map(q => q[0] === P && q.length === 3 ? [...q, 0] : q)), box = [0, 0, 6, 9], one = run(W, box, 10).map(r => r.cls).join(), ids = at(W, 10).map(e => e.id); if (new Set(ids).size !== ids.length || one !== run(W, box, 10).map(r => r.cls).join()) { bad++; console.log('FAIL numbers of objects'); } else console.log('ok   numbers of objects stay'); }
  const by = [[F, 3, 5, 0], [P, 3.5, 6.5, 0], [I, 5.5, 4.5, 0]];
  ask('the holder is the pole behind, by its consumer', by, 1, [3, 5], r => r.y.sides[1].type === 'held' && r.y.sides[1].by.n === P && r.y.sides[1].link === 'power');
  ask('a consumer that came later held nothing', [by[0], by[1], [I, 5.5, 4.5, 0, 9]], 10, [3, 5], r => r.y.sides[1].type === 'slide');
  ask('nor did a later object behind the neighbour', [...two, ...cell(4), ...cell(6), ...bar(8).map(q => [...q, 9])], 10, [3, 5], r => r.y.sides[1].type === 'slide' && r.y.sides[1].young);
  // everything above again with x and y changed places: which way a base is laid must not matter
  if (!turned) return selftest(true, bad);
  console.log(bad ? bad + ' failed' : 'all right'); return bad;
}
/* a block as find-blocks.js makes it, or by hand: its last stage */
function block(W, b) { const m = b.stages && b.stages.length ? b.stages[b.stages.length - 1].m : W.end - .02, own = b.members && new Set(b.members); return { m, R: run(W, b.box, m).filter(r => !own || own.has(r.e.x + ',' + r.e.y)) }; }
function blockLine(name, m, c) { return `${name} @${+m.toFixed(1)} | ${c.n} об. | ${ORDER.map(k => CLASS[k] + ' ' + pct(c.cls[k] || 0, c.n)).join(', ')} | без причины ${pct(c.none, c.n)} | ${sorted(c.reasons).map(([k, v]) => CRITERIA[k] + ' ' + v).join(', ')}`; }
module.exports = { ground, why, run, count, born, axisText, block, blockLine, report, RU };
if (require.main === module) {
  const [o, a] = L.options(process.argv.slice(2)), opt = k => { const i = a.indexOf(k); return i < 0 ? undefined : a[i + 1]; };
  if (a.includes('--selftest')) process.exit(selftest() ? 1 : 0);
  if (a.includes('--help')) { console.log('node tools/why-here.js [--base <name or dump.json>] [--log <log.jsonl>] [<x0,y0,x1,y1> [--list] | <x,y>] [minute] | --blocks <blocks.json> [--only id,id] | --selftest'); process.exit(0); }
  const W = L.load(o), old = opt('--at'), free = a.filter((q, i) => !q.startsWith('--') && !(i && /^--(at|blocks|only)$/.test(a[i - 1]))), nums = (free[0] || '').split(',').map(Number);
  const box = nums.length === 4 ? nums : null, p = old ? old.split(',').map(Number) : nums.length === 2 ? nums : null, last = box || nums.length === 2 ? free[1] : free[0], m = last === undefined || last === '' ? W.end - .02 : +last;
  if (!W.logged) console.log('журнала нет: что построено раньше или позже, неизвестно');
  if (p) {
    const G = ground(W, [p[0], p[1], p[0], p[1]], m), e = G.g.get(Math.floor(p[0]) + ',' + Math.floor(p[1])); if (!e) { console.log('там пусто'); process.exit(1); }
    const r = why(G, e), from = originals(W, e); console.log(`${ru(e)}${e.r ? ', ' + e.r : ''}${W.logged ? `: поставлен на ${mins(born(W, e))}, ${e.by === 'robot' ? 'роботом' : 'рукой'}` : ''}\nитог: ${CLASS[r.cls] || 'направление неизвестно'}`);
    if (r.cls !== 'unknown') console.log(['по горизонтали — ' + axisText(r.x).join('\n'), 'по вертикали — ' + axisText(r.y).join('\n')].join('\n'));
    if (from.length) console.log('копия: ' + from.map(q => `${mins(q[0])} с места (${q[1]}; ${q[2]})`).join(' <- ') + '; решение принято там');
  } else if (box) {
    const R = run(W, box, m);
    if (a.includes('--list')) for (const r of R) console.log(`${ru(r.e)} | ${CLASS[r.cls] || '?'} | x ${CLASS[r.x.cls] || '?'} | y ${CLASS[r.y.cls] || '?'}${r.cls === 'choice' ? ' | ' + (r.open ? 'причина не найдена' : r.reasons.map(q => CRITERIA[q]).join(', ')) : ''}`);
    else console.log(report(count(R)));
  } else {
    const total = [], only = opt('--only'), list = a.includes('--blocks') ? JSON.parse(require('fs').readFileSync(opt('--blocks'), 'utf8')) : require('./find-blocks.js').find(W, m);
    for (const b of list) { if (only && !only.split(',').includes(b.id)) continue; const { m: at, R } = block(W, b); total.push(...R); console.log(blockLine(b.name, at, count(R))); }
    console.log('\nВСЕ\n' + report(count(total)));
  }
}
