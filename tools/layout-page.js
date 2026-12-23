/*
  A page that shows a built layout by blocks and minutes and says for a clicked object why it stands there.
  The reasons are worked out in the page by the same code as tools/explain-layout.js and tools/why-here.js. Node, no dependencies.

    node tools/layout-page.js <out.html> [--blocks <blocks.json>] [--title <text>] [--base <name or dump.json>] [--log <log.jsonl>]

  Without --blocks the base is split into blocks by find-blocks.js.
  blocks.json: [{id, group, name, box: [x0,y0,x1,y1], made, why: [[part, reason, evidence]], out: [text], ports: [text],
                 place: text, stages: [{m, note}]}]
*/
const fs = require('fs'), path = require('path');
const L = require('./explain-layout.js'), { born } = require('./why-here.js');
const [o, a] = L.options(process.argv.slice(2)), opt = k => { const i = a.indexOf(k); return i < 0 ? undefined : a[i + 1]; }, outPath = a[0];
if (!outPath || outPath.startsWith('--')) { console.log('node tools/layout-page.js <out.html> [--blocks <blocks.json>] [--title <text>] [--base <name or dump.json>] [--log <log.jsonl>]'); process.exit(1); }
const W = L.load(o), blocks = opt('--blocks') ? JSON.parse(fs.readFileSync(opt('--blocks'), 'utf8')) : require('./find-blocks.js').find(W, W.end - .02).map(({ members, ...b }) => b);
const names = [], idx = n => { if (n === undefined) return -1; let i = names.indexOf(n); if (i < 0) i = names.push(n) - 1; return i; };
// [name, x, y, from, to, direction, underground end, recipe or ore, is ore, robot, what it replaced, recipes before, minute its blueprint was laid (robots) or -1, pipe connections]
const data = W.spans.map(s => [idx(s.n), s.x, s.y, s.from, s.to === Infinity ? -1 : s.to, s.d === undefined ? -1 : s.d, s.u === 'input' ? 1 : s.u === 'output' ? 2 : 0, idx(s.r || s.ore), s.ore ? 1 : 0, s.by === 'robot' ? 1 : 0, idx(s.was), s.recipes.length > 1 ? s.recipes.map(q => [q[0], idx(q[1])]) : 0, s.by === 'robot' && W.logged ? +born(W, s).toFixed(2) : -1, ...(s.c ? [s.c.flat()] : [])]);
// what tools/why-belts.js says of the belts, at the last minute only
const B = require('./why-belts.js'), belts = B.forPage(B.analyse(W));
const src = fs.readFileSync(path.join(__dirname, 'explain-layout.js'), 'utf8');
// the code from its mark to the exports, without the loading
const code = src.slice(src.indexOf('/* CODE:'), src.indexOf('/* o.base:')) + src.slice(src.indexOf('const inBox ='), src.indexOf('/* the options of a command line'));
const kinds = {}; for (const n of names) if (n && W.kinds[n]) kinds[n] = W.kinds[n];
const ore = {}; if (W.ore) for (const [k, n] of W.ore) (ore[n] = ore[n] || []).push(...k.split(',').map(Number));
const own = fs.readFileSync(path.join(__dirname, 'why-here.js'), 'utf8');
// in a scope of its own: the page has names like these
const why = 'const WHY = (() => {' + own.slice(own.indexOf('/* CODE:'), own.indexOf('/* END OF CODE */')) + 'return { ground, why, axisText, CLASS }; })();\n';
const safe = s => s.replace(/<\/script/gi, '<\\/script');
const html = fs.readFileSync(path.join(__dirname, 'layout-page.html'), 'utf8')
  .replace('/*CODE*/', () => safe(code + why)).replace('/*NAMES*/', () => safe(JSON.stringify(names))).replace('/*DATA*/', () => JSON.stringify(data)).replace('/*BASE*/', () => safe(JSON.stringify({ title: opt('--title') || W.base, end: W.end, logged: W.logged, kinds, ore: W.ore ? ore : null }))).replace('/*BELTS*/', () => safe(JSON.stringify(belts))).replace('/*BLOCKS*/', () => safe(JSON.stringify(blocks)));
fs.writeFileSync(outPath, html);
console.log(`${outPath}: ${data.length} objects, ${blocks.length} blocks, ${(html.length / 1e6).toFixed(1)} MB`);
