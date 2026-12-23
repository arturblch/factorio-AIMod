/*
  Splits a base into blocks by itself, for any base explain-layout.js can load. Node, no dependencies.

  The rule is the one the first replay's blocks were cut by, hand to hand first:
    1. machines that hand an item to one another (an inserter from one to the other, a drill on a furnace, engines on a boiler)
       are never parted
    2. machines of one product (or drills of one ore) that stand within GAP tiles of one another are one block
    3. two groups that stand in one another (most of the smaller one's box lies in the other's) are one block
  A block has LEAST machines or more; what is left over is not told of. Belts and poles belong to the block they stand in.
  The text of a block says only what was counted: machines, minutes, who hands what to whom, belts and pipes over its edge.

  node tools/find-blocks.js [minute] [--base <name or dump.json>] [--log <log.jsonl>]            a line for each block
  node tools/find-blocks.js [minute] ... --json <out.json>                                       for layout-page.js and why-here.js
  node tools/find-blocks.js --against <blocks.json> [minute] ...                                 how well they meet blocks cut by hand
*/
const L = require('./explain-layout.js'), { RU } = require('./why-here.js');
const { at, grid, links, dims, isMachine, isDrill, isWell, isBeacon, isIns, isPole, isPipe, carries, kindFor, family, inBox, min } = L;
const GAP = 4, LEAST = 4;
const ITEM = { 'iron-plate': 'железо', 'copper-plate': 'медь', 'steel-plate': 'сталь', 'stone-brick': 'кирпич', 'iron-gear-wheel': 'шестерни', 'copper-cable': 'кабель', 'electronic-circuit': 'зелёные схемы', 'advanced-circuit': 'красные схемы', 'processing-unit': 'синие схемы', 'plastic-bar': 'пластик', sulfur: 'сера', 'sulfuric-acid': 'кислота', battery: 'батареи',
  'engine-unit': 'двигатели', 'electric-engine-unit': 'электродвигатели', 'flying-robot-frame': 'каркасы роботов', 'low-density-structure': 'лёгкая конструкция', 'rocket-fuel': 'ракетное топливо', 'automation-science-pack': 'красная наука', 'logistic-science-pack': 'зелёная наука', 'chemical-science-pack': 'синяя наука', 'production-science-pack': 'фиолетовая наука', 'utility-science-pack': 'жёлтая наука', 'military-science-pack': 'военная наука',
  'iron-ore': 'железная руда', 'copper-ore': 'медная руда', coal: 'уголь', stone: 'камень', 'crude-oil': 'нефть', concrete: 'бетон', rail: 'рельсы', 'iron-stick': 'прутья', 'solid-fuel-from-light-oil': 'твёрдое топливо', 'solid-fuel-from-petroleum-gas': 'твёрдое топливо из газа', 'advanced-oil-processing': 'переработка нефти', 'basic-oil-processing': 'переработка нефти', 'heavy-oil-cracking': 'крекинг тяжёлой нефти', 'light-oil-cracking': 'крекинг лёгкой нефти', lubricant: 'смазка', 'transport-belt': 'ленты', inserter: 'манипуляторы', 'productivity-module': 'модули продуктивности', 'speed-module': 'модули скорости', 'electric-furnace': 'электропечи', 'rocket-part': 'детали ракеты', grenade: 'гранаты', 'land-mine': 'мины', 'productivity-module-3': 'модули продуктивности 3', 'productivity-module-2': 'модули продуктивности 2', furnace: 'печи без дела', 'assembling-machine': 'сборщики без рецепта' };
const machine = e => isMachine(e.n) || isDrill(e.n) || kindFor(e.n).t === 'generator';
const product = e => isDrill(e.n) ? 'ore:' + (e.ore || '?') : kindFor(e.n).t === 'lab' ? 'lab' : e.r || family(e.n);
const label = e => { const p = product(e); return p.startsWith('ore:') ? 'добыча: ' + (ITEM[p.slice(4)] || p.slice(4)) : p === 'lab' ? 'лаборатории' : kindFor(e.n).t === 'generator' || kindFor(e.n).t === 'boiler' ? 'электростанция' : ITEM[p] || RU[p] || p; };

function find(W, minute) {
  const list = at(W, minute); const g = grid(list), M = list.filter(machine), up = new Map(M.map(e => [e, e]));
  const root = e => { while (up.get(e) !== e) { up.set(e, up.get(up.get(e))); e = up.get(e); } return e; }, join = (a, b) => up.set(root(a), root(b));
  const hands = [];
  for (const e of list) {
    if (isIns(e.n) && e.d !== undefined) { const l = links(e, g, []), a = l.find(q => q.kind === 'takes'), b = l.find(q => q.kind === 'gives'); if (a && b && up.has(a.to) && up.has(b.to)) { join(a.to, b.to); hands.push([a.to, b.to]); } }
    else if (isDrill(e.n) && !isWell(e.n) && e.d !== undefined) for (const l of links(e, g, [])) if (l.kind === 'drops' && up.has(l.to)) { join(e, l.to); hands.push([e, l.to]); }
    if (/^(generator|boiler)$/.test(kindFor(e.n).t)) for (const l of links(e, g, [])) if (l.kind === 'pipe' && up.has(l.to) && /^(generator|boiler)$/.test(kindFor(l.to.n).t)) join(e, l.to);
  }
  const gap = (a, b) => { const [w, h] = dims(a.n, a.d), [w2, h2] = dims(b.n, b.d); return Math.max(Math.abs(a.x - b.x) - (w + w2) / 2, Math.abs(a.y - b.y) - (h + h2) / 2); };
  const by = new Map(); for (const e of M) { const k = product(e); if (!by.has(k)) by.set(k, []); by.get(k).push(e); }
  for (const a of by.values()) { a.sort((p, q) => p.x - q.x); for (let i = 0; i < a.length; i++) for (let j = i + 1; j < a.length && a[j].x - a[i].x < 16; j++) if (gap(a[i], a[j]) <= (isWell(a[i].n) ? 40 : GAP)) join(a[i], a[j]); }
  let groups = new Map(); for (const e of M) { const r = root(e); if (!groups.has(r)) groups.set(r, []); groups.get(r).push(e); }
  const boxOf = a => { let b = [Infinity, Infinity, -Infinity, -Infinity]; for (const e of a) { const [w, h] = dims(e.n, e.d); b = [Math.min(b[0], e.x - w / 2), Math.min(b[1], e.y - h / 2), Math.max(b[2], e.x + w / 2), Math.max(b[3], e.y + h / 2)]; } return b; };
  let G = [...groups.values()].filter(a => a.length >= LEAST || a.some(e => kindFor(e.n).t === 'rocket-silo')).map(a => ({ a, box: boxOf(a) }));
  const area = b => Math.max(0, b[2] - b[0]) * Math.max(0, b[3] - b[1]), common = (a, b) => area([Math.max(a[0], b[0]), Math.max(a[1], b[1]), Math.min(a[2], b[2]), Math.min(a[3], b[3])]);
  for (let again = true; again;) { again = false; for (let i = 0; i < G.length && !again; i++) for (let j = i + 1; j < G.length && !again; j++) if (common(G[i].box, G[j].box) > .5 * Math.min(area(G[i].box), area(G[j].box))) { G[i].a.push(...G[j].a); G[i].box = boxOf(G[i].a); G.splice(j, 1); again = true; } }
  // every other object belongs to the block of the machine nearest to it, if that is near enough to have to do with it
  const near = new Map(); for (const q of G) for (const e of q.a) { const k = Math.floor(e.x / 8) + ',' + Math.floor(e.y / 8); if (!near.has(k)) near.set(k, []); near.get(k).push([e, q]); }
  for (const q of G) q.members = q.a.map(e => e.x + ',' + e.y);
  for (const e of list) if (!machine(e)) { let best = 3.01, to = null; const cx = Math.floor(e.x / 8), cy = Math.floor(e.y / 8); for (let i = -1; i <= 1; i++) for (let j = -1; j <= 1; j++) for (const [m, q] of near.get((cx + i) + ',' + (cy + j)) || []) { const d = gap(e, m); if (d < best) { best = d; to = q; } } if (to) { to.members.push(e.x + ',' + e.y); if (isIns(e.n) || isPole(e.n) || isBeacon(e.n) || best < 1.01) (to.wide = to.wide || []).push(e); } }
  const W_ = W, out = G.map(q => describe(W_, minute, q, boxOf([...q.a, ...(q.wide || [])]), hands)); out.sort((a, b) => a.first - b.first || b.members.length - a.members.length); out.forEach((b, i) => { b.id = 'b' + (i + 1); });
  const seen = {}; for (const b of out) seen[b.name] = (seen[b.name] || 0) + 1; const no = {}; for (const b of out) if (seen[b.name] > 1) { no[b.name] = (no[b.name] || 0) + 1; b.name += ' №' + no[b.name]; }
  return out;
}
const num = v => String(+v.toFixed(1)).replace('.', ',');
function describe(W, minute, q, b, hands) {
  const box = [b[0] + .01, b[1] + .01, b[2] - .01, b[3] - .01], c = {}, own = new Set(q.a); for (const e of q.a) { const k = label(e); c[k] = (c[k] || 0) + 1; }
  const parts = Object.entries(c).sort((x, y) => y[1] - x[1]), cap = t => t[0].toUpperCase() + t.slice(1), from = q.a.map(e => min(e.from)).sort((x, y) => x - y), hand = q.a.filter(e => e.by === 'hand').length;
  const pairs = {}; for (const [a, t] of hands) if (own.has(a) && own.has(t)) { const k = a.r === t.r && a.n === t.n ? `${label(a)}: из машины в такую же` : `${label(a)} → ${label(t)}`; pairs[k] = (pairs[k] || 0) + 1; }
  const p = L.ports(W, box, minute), flow = {}; for (const l of p.cut) { const k = (l.kind === 'pipe' || l.kind === 'pair' && l.way === 'both' ? 'труба' : l.kind === 'beam' ? 'маяк' : 'лента или манипулятор') + (l.way === 'in' ? ' внутрь' : l.way === 'out' ? ' наружу' : ''); flow[k] = (flow[k] || 0) + 1; }
  const done = from[from.length - 1], mid = from[Math.floor(from.length / 2)], stages = [];
  if (W.logged) { if (from[0] < done - 3) stages.push({ m: +(mid + .1).toFixed(1), note: 'Стоит половина машин' }); if (done < minute - 1) stages.push({ m: +(done + .5).toFixed(1), note: 'Стоят все машины' }); } stages.push({ m: +minute.toFixed(2), note: 'Последняя минута' });
  return { group: parts[0][0].startsWith('добыча') ? 'Добыча' : /железо|медь|сталь|кирпич/.test(parts[0][0]) && q.a.some(e => kindFor(e.n).t === 'furnace') ? 'Плавка' : /наука|лаборатории/.test(parts[0][0]) ? 'Наука' : parts[0][0] === 'электростанция' ? 'Электричество' : 'Цеха',
    name: cap(parts.slice(0, 3).map(x => x[0]).join(' + ')), box: box.map(v => +v.toFixed(2)), first: from[0], inside: p.sum.inside, cut: p.sum.cut, machines: q.a.length, members: q.members,
    made: (W.logged ? `${num(from[0])}–${num(done)} мин, ${hand === q.a.length ? 'рукой' : hand ? `рукой ${hand} из ${q.a.length} машин` : 'роботами по чертежу'}. ` : '') + parts.map(x => `${x[0]}: ${x[1]}`).join(', ') + '.',
    why: [...Object.entries(pairs).sort((x, y) => y[1] - x[1]).slice(0, 5).map(([k, n]) => [cap(k), `Передача из рук в руки, ${n} раз`, 'измерено']), ...parts.filter(x => x[1] > 1).slice(0, 4).map(([k, n]) => [cap(k), `${n} машин стоят не дальше ${GAP} клеток друг от друга`, 'измерено'])],
    out: [], ports: Object.entries(flow).map(([k, n]) => `${cap(k)}: ${n}`), place: `Связей внутри ${p.sum.inside}, через границу ${p.sum.cut}. Почему блок стоит именно здесь, программа не определяет.`, stages };
}
/* how much of the machines of a block cut by hand lies in one found block, and the other way round */
function against(W, minute, hand) {
  const found = find(W, minute), M = at(W, minute).filter(machine), out = [];
  for (const b of hand) { const mine = M.filter(e => inBox(e, b.box)), c = new Map(); for (const e of mine) for (const f of found) if (f.members.includes(e.x + ',' + e.y)) c.set(f, (c.get(f) || 0) + 1); const best = [...c].sort((x, y) => y[1] - x[1])[0]; out.push({ name: b.name, n: mine.length, in: best ? best[1] : 0, of: best ? best[0].machines : 0, found: best ? best[0].name : '—' }); }
  return out;
}
module.exports = { ITEM, find };
if (require.main === module) {
  const [o, a] = L.options(process.argv.slice(2)), W = L.load(o), opt = k => { const i = a.indexOf(k); return i < 0 ? undefined : a[i + 1]; }, m = a[0] && !a[0].startsWith('--') ? +a[0] : W.end - .02, fs = require('fs');
  if (opt('--against')) for (const r of against(W, m, JSON.parse(fs.readFileSync(opt('--against'), 'utf8')))) console.log(`${r.name}: ${r.in} из ${r.n} машин в одном блоке «${r.found}» (в нём ${r.of})`);
  else { const B = find(W, m); if (opt('--json')) { fs.writeFileSync(opt('--json'), JSON.stringify(B, null, 1)); console.log(`${opt('--json')}: ${B.length} blocks`); } else for (const b of B) console.log(`${b.name} | ${b.made} | [${b.box.map(Math.round)}] | внутри ${b.inside}, наружу ${b.cut}`); }
}
