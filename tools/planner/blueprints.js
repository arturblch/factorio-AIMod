/*
  The blueprints as the mod has them: util/blueprint_string.lua (where each building stands, what its drills
  mine, the belt heads and ends it takes and sends items by), util/orientation.lua, the library of
  controllers/blueprints/library.lua (one layout an orientation, `shared` and `anchor` buildings set apart) and
  Floorplan.shape of util/floorplan.lua. Keep in step with them; check-maps.js holds the planner against the
  game's own plan. No page here: used by chip.js and planner.js, and by check-maps.js in Node.
*/
'use strict';
const Blueprints = (() => {
  // what the game's prototypes say of the entities and recipes the blueprints use (2.1)
  const ENTITY = {
    'burner-mining-drill': { type: 'mining-drill', w: 2, h: 2, radius: 0.99, drop: [-0.5, -1.3], burner: true },
    'electric-mining-drill': { type: 'mining-drill', w: 3, h: 3, radius: 2.49, drop: [0, -2] },
    'pumpjack': { type: 'mining-drill', w: 3, h: 3, radius: 0.49 },
    'stone-furnace': { type: 'furnace', w: 2, h: 2, burner: true, burns: 90000 },
    'steel-furnace': { type: 'furnace', w: 2, h: 2, burner: true, burns: 90000 },
    'boiler': { type: 'boiler', w: 3, h: 2, burner: true, burns: 1800000 },
    'steam-engine': { type: 'generator', w: 3, h: 5 },
    'offshore-pump': { type: 'offshore-pump', w: 1, h: 1, water: [[-1, -2], [1, -1]] },
    'lab': { type: 'lab', w: 3, h: 3 },
    'assembling-machine-1': { type: 'assembling-machine', w: 3, h: 3, speed: 0.5 },
    'assembling-machine-2': { type: 'assembling-machine', w: 3, h: 3, speed: 0.75 },
    'inserter': { type: 'inserter', w: 1, h: 1, pickup: [0, -1], insert: [0, 1.2] },
    'burner-inserter': { type: 'inserter', w: 1, h: 1, pickup: [0, -1], insert: [0, 1.2], burner: true },
    'long-handed-inserter': { type: 'inserter', w: 1, h: 1, pickup: [0, -2], insert: [0, 2.2] },
    'fast-inserter': { type: 'inserter', w: 1, h: 1, pickup: [0, -1], insert: [0, 1.2] },
    'transport-belt': { type: 'transport-belt', w: 1, h: 1 },
    'underground-belt': { type: 'underground-belt', w: 1, h: 1, reach: 5 },
    'splitter': { type: 'splitter', w: 2, h: 1 },
    'small-electric-pole': { type: 'electric-pole', w: 1, h: 1 },
    'wooden-chest': { type: 'container', w: 1, h: 1 },
    'storage-tank': { type: 'storage-tank', w: 3, h: 3 },
    // (oil: the game's chemical plant and refinery are assembling machines, with a recipe, that take their fluids by pipe)
    'oil-refinery': { type: 'assembling-machine', w: 5, h: 5, speed: 1 },
    'chemical-plant': { type: 'assembling-machine', w: 3, h: 3, speed: 1 },
    'rocket-silo': { type: 'assembling-machine', w: 9, h: 9, speed: 1, recipe: 'rocket-part' }, // (its recipe is fixed)
    'pipe': { type: 'pipe', w: 1, h: 1 },
    'pipe-to-ground': { type: 'pipe-to-ground', w: 1, h: 1 },
    'iron-chest': { type: 'container', w: 1, h: 1 },
  };
  const BELTS = new Set(['transport-belt', 'underground-belt', 'splitter']);
  const FUEL = 'coal';
  const FUELS = new Set(['coal', 'wood', 'solid-fuel']);
  const COAL_J = 4e6;
  const MINED = { 'iron-ore': 'iron-ore', 'copper-ore': 'copper-ore', 'coal': 'coal', 'stone': 'stone', 'uranium-ore': 'uranium-ore' };
  const FLUID = { 'crude-oil': 'crude-oil' };
  // (the furnaces' recipes, one ingredient each)
  const SMELTED = { 'iron-ore': 'iron-plate', 'copper-ore': 'copper-plate', 'stone': 'stone-brick', 'iron-plate': 'steel-plate' };
  const LAB_TAKES = new Set(['automation-science-pack', 'logistic-science-pack', 'military-science-pack',
    'chemical-science-pack', 'production-science-pack', 'utility-science-pack']);

  // ------------------------------------------------------------ orientation (util/orientation.lua)
  const normal = o => ({ turns: (((o && o.turns) || 0) % 4 + 4) % 4, mirror: !!(o && o.mirror) });
  const orientationKey = o => { const n = normal(o); return n.turns + (n.mirror ? 'm' : ''); };
  const identity = o => { const n = normal(o); return n.turns === 0 && !n.mirror; };
  function point(x, y, o) {
    if (o.mirror) x = -x;
    for (let i = 0; i < o.turns; i++) [x, y] = [-y, x];
    return [x + 0, y + 0];
  }
  function direction(d, o) {
    d = d || 0;
    if (o.mirror) d = (16 - d) % 16;
    return (d + 4 * o.turns) % 16;
  }
  // a vector turned by a direction (16 to a turn)
  function rotate([x, y], d) {
    for (let i = 0; i < Math.floor((d || 0) / 4) % 4; i++) [x, y] = [-y, x];
    return [x, y];
  }

  // ------------------------------------------------------------ parse (BlueprintString.parse)
  function footprint(proto, pos, d) {
    let { w, h } = proto;
    if (d === 4 || d === 12) [w, h] = [h, w];
    const x0 = Math.floor(pos[0] - w / 2 + 0.5), y0 = Math.floor(pos[1] - h / 2 + 0.5);
    return { x0, y0, x1: x0 + w - 1, y1: y0 + h - 1 };
  }
  const miningArea = (proto, pos) => ({
    x0: Math.floor(pos[0] - proto.radius), y0: Math.floor(pos[1] - proto.radius),
    x1: Math.ceil(pos[0] + proto.radius) - 1, y1: Math.ceil(pos[1] + proto.radius) - 1,
  });
  function waterTiles(proto, pos, d) {
    const a = rotate(proto.water[0], d), b = rotate(proto.water[1], d);
    const x0 = Math.min(a[0], b[0]), x1 = Math.max(a[0], b[0]), y0 = Math.min(a[1], b[1]), y1 = Math.max(a[1], b[1]);
    const out = [];
    for (let x = Math.floor(pos[0] + x0 + 0.01); x <= Math.ceil(pos[0] + x1 - 0.01) - 1; x++)
      for (let y = Math.floor(pos[1] + y0 + 0.01); y <= Math.ceil(pos[1] + y1 - 0.01) - 1; y++) out.push([x, y]);
    return out;
  }

  // The blueprint of library entry `spec` laid out as `layout` ({label, entities}) in orientation `o`, or null
  // and why not (an inserter or a drill that puts its items nowhere, no belt end to take or send an item by).
  function parse(spec, layout, o, recipes) {
    const turn = !identity(o);
    const ents = layout.entities.map(e => ({
      name: e.name, pos: turn ? point(e.x, e.y, o) : [e.x, e.y], d: turn ? direction(e.d, o) : e.d || 0,
      belt_end: e.type, recipe: e.recipe, bar: e.bar,
    }));
    const power = spec.resource === 'water';
    const ore = spec.resource && !power ? MINED[spec.resource] : null;
    const fluid = spec.resource && !power && !ore ? FLUID[spec.resource] : null;
    if (spec.resource && !power && !ore && !fluid) return { problem: 'nothing to mine in ' + spec.resource };
    const parts = [];
    let x0 = Infinity, y0 = Infinity;
    for (const e of ents) {
      const proto = ENTITY[e.name];
      if (!proto) return { problem: 'unknown entity ' + e.name + ' (tools/planner/blueprints.js: ENTITY)' };
      const p = {
        name: e.name, proto, type: proto.type, pos: e.pos, d: e.d, belt_end: e.belt_end,
        recipe: proto.type === 'assembling-machine' ? e.recipe || proto.recipe || null : null, bar: proto.type === 'container' ? e.bar : null,
      };
      p.tiles = footprint(proto, p.pos, p.d);
      if (p.type === 'mining-drill') p.mines = miningArea(proto, p.pos);
      else if (p.type === 'offshore-pump') p.water = waterTiles(proto, p.pos, p.d);
      for (const a of [p.tiles, p.mines]) if (a) { x0 = Math.min(x0, a.x0); y0 = Math.min(y0, a.y0); }
      for (const [x, y] of p.water || []) { x0 = Math.min(x0, x); y0 = Math.min(y0, y); }
      parts.push(p);
    }
    const owner = new Map();
    let w = 0, h = 0;
    const reach = (x, y) => { w = Math.max(w, x - x0 + 1); h = Math.max(h, y - y0 + 1); };
    const key = (x, y) => x + ',' + y;
    parts.forEach((p, i) => {
      const t = p.tiles;
      for (let x = t.x0; x <= t.x1; x++) for (let y = t.y0; y <= t.y1; y++) { reach(x, y); owner.set(key(x, y), i); }
      if (p.mines) { reach(p.mines.x1, p.mines.y1); }
      for (const [x, y] of p.water || []) reach(x, y);
    });
    const buildings = parts.map(p => ({
      type: p.name, x: p.pos[0] - x0, y: p.pos[1] - y0, direction: p.d,
      belt_end: p.belt_end || null, recipe: p.proto.recipe ? null : p.recipe, bar: p.bar,
    }));
    const at = (x, y) => { const i = owner.get(key(Math.floor(x), Math.floor(y))); return i === undefined ? null : i; };
    const offset = (p, v) => { const r = rotate(v, p.d); return [p.pos[0] + r[0], p.pos[1] + r[1]]; };
    const recipeOf = name => name ? recipes[name] : null;

    // belts: where each one hands its items on
    parts.forEach((p, i) => {
      if (!BELTS.has(p.type)) return;
      const ahead = rotate([0, -1], p.d);
      p.next = [];
      const onto = (x, y) => { const j = at(x, y); if (j !== null && j !== i && BELTS.has(parts[j].type)) p.next.push(j); };
      if (p.type === 'underground-belt' && p.belt_end === 'input') {
        for (let d = 1; d <= (p.proto.reach || 5) + 1; d++) {
          const j = at(p.pos[0] + ahead[0] * d, p.pos[1] + ahead[1] * d);
          if (j !== null && parts[j].type === 'underground-belt' && parts[j].belt_end === 'output' && parts[j].d === p.d) { p.next.push(j); break; }
        }
      } else if (p.type === 'splitter') {
        const side = rotate([1, 0], p.d);
        for (const s of [-0.5, 0.5]) onto(p.pos[0] + side[0] * s + ahead[0], p.pos[1] + side[1] * s + ahead[1]);
      } else onto(p.pos[0] + ahead[0], p.pos[1] + ahead[1]);
    });
    const heads = [], ends = [], handed = new Set();
    for (const p of parts) for (const j of p.next || []) handed.add(j);
    parts.forEach((p, i) => {
      if (!p.next) return;
      if (!p.next.length) ends.push(i);
      if (!handed.has(i)) heads.push(i);
    });

    // follow the items until nothing changes
    const carries = new Map(), receives = new Map(), takenFrom = new Set();
    const add = (map, i, item) => {
      let set = map.get(i);
      if (!set) { set = new Set(); map.set(i, set); }
      if (set.has(item)) return false;
      set.add(item);
      return true;
    };
    const recipeItems = name => { const r = recipeOf(name); return r ? { products: Object.keys(r.results), ingredients: Object.keys(r.ingredients) } : null; };
    function available(i) {
      const p = parts[i];
      if (BELTS.has(p.type)) return [...(carries.get(i) || [])];
      if (p.type === 'furnace') return [...(receives.get(i) || [])].map(item => SMELTED[item]).filter(Boolean);
      if (p.type === 'container' || p.type === 'lab') return [...(receives.get(i) || [])];
      if (p.type === 'assembling-machine') return (recipeItems(p.recipe) || { products: [] }).products;
      return [];
    }
    const deliver = (i, item) => add(BELTS.has(parts[i].type) ? carries : receives, i, item);
    for (let i = 0; i < parts.length; i++) {
      const p = parts[i], label = p.name + ' ' + (i + 1);
      if (p.type === 'mining-drill' && power) return { problem: label + ': a power blueprint mines nothing' };
      if (p.type === 'mining-drill' && !ore && !fluid) return { problem: label + ': a drill, but no resource to mine' };
      if (p.type === 'assembling-machine' && !recipeItems(p.recipe)) return { problem: label + ' has no recipe to make' + (p.recipe ? ' (' + p.recipe + ' is not in data.recipes)' : '') };
      if (p.type === 'mining-drill' && !fluid) {
        const [x, y] = offset(p, p.proto.drop), j = at(x, y);
        p.dropsInto = j;
        if (j === null || j === i) return { problem: label + ' drops its ' + ore + ' on the ground' };
      } else if (p.type === 'inserter') {
        const f = offset(p, p.proto.pickup), t = offset(p, p.proto.insert);
        p.from = at(f[0], f[1]);
        p.to = at(t[0], t[1]);
        if (p.from === null || p.from === i) return { problem: label + ' has nothing to take from' };
        if (p.to === null || p.to === i) return { problem: label + ' has nowhere to put things' };
        takenFrom.add(p.from);
      }
    }
    // a chest nothing fills that an inserter takes from: the bot keeps it filled
    const filled = new Set(), madeHere = new Set();
    for (const p of parts) {
      if (p.type === 'mining-drill' && p.dropsInto != null) filled.add(p.dropsInto);
      if (p.type === 'inserter' && p.to != null) filled.add(p.to);
      if (p.type === 'assembling-machine') for (const item of (recipeItems(p.recipe) || { products: [] }).products) madeHere.add(item);
    }
    for (let i = 0; i < parts.length; i++) {
      const p = parts[i];
      if (p.type !== 'container' || !takenFrom.has(i) || filled.has(i)) continue;
      const wanted = new Set();
      for (const other of parts) {
        const target = other.type === 'inserter' && other.from === i && other.to != null && parts[other.to];
        if (target && target.type === 'assembling-machine')
          for (const item of (recipeItems(target.recipe) || { ingredients: [] }).ingredients) if (!madeHere.has(item)) wanted.add(item);
      }
      // (what a belt brings the machine, `takes`, is not the chest's)
      if (wanted.size > 1) {
        const byBelt = new Set([].concat(spec.takes || []));
        const rest = new Set([...wanted].filter(item => !byBelt.has(item)));
        if (rest.size) { wanted.clear(); rest.forEach(item => wanted.add(item)); }
      }
      const said = (spec.stocks || {})[i + 1]; // (which chest of two holds what, or what goes from it onto a belt)
      if (said && (wanted.has(said) || !wanted.size)) { wanted.clear(); wanted.add(said); }
      const items = [...wanted].sort();
      if (items.length > 1) return { problem: p.name + ' ' + (i + 1) + ' would have to hold ' + items.join(', ') + ': one item a chest' };
      add(receives, i, items[0] || FUEL);
    }
    const shared = spec.shared ? MINED[spec.shared] : null;
    parts.forEach((p, i) => { if (shared && p.type === 'furnace') { add(receives, i, shared); add(receives, i, FUEL); } });
    function follow() {
      let changed = true, rounds = 0;
      while (changed && rounds < 100) {
        changed = false;
        rounds++;
        parts.forEach((p, i) => {
          if (p.type === 'mining-drill' && p.dropsInto != null && p.dropsInto !== i) {
            changed = deliver(p.dropsInto, ore) || changed;
          } else if (p.type === 'inserter' && p.from != null && p.to != null && p.from !== p.to) {
            for (const item of available(p.from)) {
              changed = deliver(p.to, item) || changed;
              if (FUELS.has(item)) changed = add(receives, i, item) || changed;
            }
          } else if (p.next) {
            for (const item of carries.get(i) || []) for (const j of p.next) changed = add(carries, j, item) || changed;
          }
        });
      }
    }
    follow();
    const itemsOf = v => Array.isArray(v) ? v : v ? [v] : [];
    function consumes(j, item) {
      const p = parts[j];
      if (item === FUEL && p.proto.burner) return true;
      if (p.type === 'assembling-machine') return (recipeItems(p.recipe) || { ingredients: [] }).ingredients.includes(item);
      if (p.type === 'furnace') return !!SMELTED[item];
      if (p.type === 'lab') return LAB_TAKES.has(item);
      return p.type === 'container';
    }
    function lineWants(head, item) {
      const seen = new Set([head]), todo = [head];
      const go = j => { if (!seen.has(j)) { seen.add(j); todo.push(j); } };
      while (todo.length) {
        const i = todo.pop();
        for (const j of parts[i].next || []) go(j);
        for (const other of parts) if (other.type === 'inserter' && other.from === i && other.to != null && parts[other.to].next) go(other.to);
      }
      // (a line the blueprint's own furnaces drop their plates on is theirs, not a head: see util/blueprint_string.lua;
      // only the belts the head's own belt runs on to, not those an inserter moves things onto)
      const own = new Set([head]), queue = [head];
      while (queue.length) { const i = queue.pop(); for (const j of parts[i].next || []) if (!own.has(j)) { own.add(j); queue.push(j); } }
      if (parts.some(other => other.type === 'inserter' && other.to != null && own.has(other.to) && other.from != null && parts[other.from].type === 'furnace')) return false;
      return parts.some(other => other.type === 'inserter' && other.from != null && seen.has(other.from) && other.to != null && consumes(other.to, item));
    }
    const ports = [], takenAt = new Map(), tapped = new Set();
    for (const other of parts) if (other.type === 'inserter' && other.from != null && parts[other.from].next && other.to != null && parts[other.to].next) tapped.add(other.to);
    const lanes = spec.lanes || {};
    const freeAt = (used, lane) => !used || (lane && !used.laneless && !used[lane]);
    const useAt = (map, i, lane) => { const u = map.get(i) || {}; map.set(i, u); if (lane) u[lane] = true; else u.laneless = true; };
    // whether nothing here takes anything off the belts on from a head (a line passing through: `passes`)
    function lineUntouched(head) {
      const seen = new Set([head]), todo = [head];
      while (todo.length) { const i = todo.pop(); for (const j of parts[i].next || []) if (!seen.has(j)) { seen.add(j); todo.push(j); } }
      return !parts.some(other => other.type === 'inserter' && other.from != null && seen.has(other.from));
    }
    const passing = new Set(itemsOf(spec.passes));
    function headFor(item) {
      const lane = lanes[item] || null;
      const head = heads.find(i => !carries.has(i) && !tapped.has(i) && freeAt(takenAt.get(i), lane) &&
        (passing.has(item) ? lineUntouched(i) : lineWants(i, item)));
      if (head !== undefined) useAt(takenAt, head, lane);
      return [head, lane];
    }
    // (what passes through last: the heads of what is taken off a belt here go first)
    for (const pass of [false, true]) for (const item of itemsOf(spec.takes)) {
      if (passing.has(item) !== pass) continue;
      const [head, lane] = headFor(item);
      if (head === undefined) return { problem: 'no head of a belt to take ' + item + ' at' };
      ports.push({ index: head, item, kind: 'in', lane });
    }
    const carried = [];
    for (const item of itemsOf(spec.carries)) {
      const [head] = headFor(item);
      if (head === undefined) return { problem: 'no head of a belt to take ' + item + ' at' };
      carried.push({ index: head, item });
    }
    if (ports.length || carried.length) {
      for (const list of [ports, carried]) for (const port of list) add(carries, port.index, port.item);
      follow();
    }
    const sentFrom = new Map();
    for (const item of itemsOf(spec.sends)) {
      const lane = lanes[item] || null;
      const tail = ends.find(i => (carries.get(i) || new Set()).has(item) && freeAt(sentFrom.get(i), lane));
      if (tail === undefined) return { problem: 'no open end of a belt to send ' + item + ' from' };
      useAt(sentFrom, tail, lane);
      ports.push({ index: tail, item, kind: 'out', lane });
    }
    for (const [i, name] of Object.entries(spec.joins || {})) {
      const p = parts[i - 1];
      if (!p || !['pipe', 'pipe-to-ground', 'storage-tank'].includes(p.type)) return { problem: `no pipe or tank to join to ${name} (${p ? p.name + ' ' + i : 'building ' + i})` };
    }
    // what the belts on from belt i carry in the end: what its own line adds further on belongs on it too
    const leads = i => {
      const seen = new Set([i]), todo = [i], items = new Set();
      while (todo.length) { const j = todo.pop(); for (const item of carries.get(j) || []) items.add(item); for (const k of parts[j].next) if (!seen.has(k)) { seen.add(k); todo.push(k); } }
      return [...items];
    };
    return {
      blueprint: {
        name: spec.name, label: layout.label || '', resource: spec.resource || null, power, generates: power && buildings.some(b => ENTITY[b.type].type === 'generator'), partial: spec.partial ? { min_drills: spec.partial } : null,
        takes: itemsOf(spec.takes), sends: itemsOf(spec.sends), lanes: spec.lanes || null, fed_by: spec.fed_by || null, takes_from: spec.takes_from || null, keeps: itemsOf(spec.keeps), shared: null,
        tail: spec.tail || null, carried: !!spec.carried, lab: !!spec.lab, buildings, ports, w, h,
        carries: parts.map((p, i) => p.next ? [...carries.get(i) || []] : null),   // (what each belt is meant to carry, and what its line has at its end: `joins` of planner.js)
        leads: parts.map((p, i) => p.next ? leads(i) : null),
        orientation: normal(o),
      },
    };
  }

  // (controllers/blueprints/library.lua) the last buildings of a string set apart: the burner ones are another
  // blueprint's (share), the last n of a tail are the end of the row it carries on (anchor), the last n of a line are
  // ground kept for a bay (reserve), and the bay is only those n (keep: the host's `reserve`, written once)
  function cutTail(bp, first) {
    const cut = bp.buildings.slice(first);
    bp.buildings = bp.buildings.slice(0, first);
    return cut;
  }
  // where the last n buildings start, or the reason there are not n of them with something left before them
  function tailFrom(bp, n, why) {
    const first = bp.buildings.length - n;
    return first < 1 ? { why } : { first };
  }
  function share(bp, ore) {
    const first = bp.buildings.findIndex(b => ENTITY[b.type].burner);
    if (first < 0) return 'nothing to share';
    if (bp.buildings.slice(first).some(b => !ENTITY[b.type].burner)) return 'the shared buildings must come last';
    bp.shared = ore;
    bp.shared_buildings = cutTail(bp, first);
    return null;
  }
  function reserve(bp, n) {
    const t = tailFrom(bp, n, 'nothing but the reserve');
    if (t.why) return t.why;
    bp.reserved = cutTail(bp, t.first);
    return null;
  }
  function keep(bp, n, host) {
    const t = tailFrom(bp, n, 'nothing but the bay');
    if (t.why) return t.why;
    bp.buildings = bp.buildings.slice(t.first);
    bp.carries = bp.carries.slice(t.first);
    bp.leads = bp.leads.slice(t.first);
    bp.ports = []; bp.takes = []; bp.sends = []; bp.fed_by = null; bp.keeps = [];
    bp.bay_of = host;
    return null;
  }
  function anchor(bp, n) {
    const t = tailFrom(bp, n, 'nothing but anchors');
    if (t.why) return t.why;
    bp.anchors = cutTail(bp, t.first);
    return null;
  }

  // The library of data.js (`entries`: {name: {…, layouts: [{label, entities}]}}) in any orientation.
  function library(entries, recipes) {
    const oriented = new Map();
    const problems = [];
    function make(entry, layout, o) {
      const r = parse(entry, layout, o, recipes);
      let wrong = r.problem || null;
      if (!wrong && entry.shared) wrong = share(r.blueprint, entry.shared);
      if (!wrong && entry.anchor) wrong = anchor(r.blueprint, entry.anchor);
      if (!wrong && entry.reserve) wrong = reserve(r.blueprint, entry.reserve);
      if (!wrong && entry.bay_of) {
        const host = entries[entry.bay_of];
        wrong = host && host.reserve ? keep(r.blueprint, host.reserve, entry.bay_of) : `its host ${entry.bay_of} keeps no ground (reserve)`;
      }
      if (wrong) { problems.push(`${entry.name} ${orientationKey(o)}: ${wrong}`); return null; }
      return r.blueprint;
    }
    function of(o) {
      const k = orientationKey(o);
      let lib = oriented.get(k);
      if (lib) return lib;
      lib = { by_name: new Map(), variants: new Map() };
      const listed = identity(o) ? Object.values(entries) : [...of(null).by_name.keys()].map(n => entries[n]);
      for (const entry of listed) {
        entry.layouts.forEach((layout, i) => {
          const bp = make(entry, layout, normal(o));
          if (!bp) return;
          if (i === 0) lib.by_name.set(entry.name, bp);
          if (!lib.variants.has(entry.name)) lib.variants.set(entry.name, []);
          lib.variants.get(entry.name).push(bp);
        });
      }
      // (a layout with a burner drill has no mirrored form: made turned only)
      if (normal(o).mirror) {
        const straight = of({ turns: normal(o).turns, mirror: false });
        for (const name of of(null).by_name.keys()) if (!lib.by_name.has(name)) {
          lib.by_name.set(name, straight.by_name.get(name));
          lib.variants.set(name, straight.variants.get(name));
        }
      }
      oriented.set(k, lib);
      return lib;
    }
    return {
      get: (name, o) => of(o).by_name.get(name) || null,
      variants: (name, o) => of(o).variants.get(name) || [],
      problems,
    };
  }

  // ------------------------------------------------------------ shapes (Floorplan.shape)
  const DIR4 = { 0: 0, 4: 1, 8: 2, 12: 3 };
  const shapes = new WeakMap();
  function shape(bp, recipes) {
    let sh = shapes.get(bp);
    if (sh) return sh;
    sh = { parts: [], ports: { in: {}, out: {} }, w: bp.w, h: bp.h, furnaces: 0, on_belt: 0, electric: 0, burners: 0, wants: {}, takes: bp.takes, sends: bp.sends };
    const owner = new Map(), key = (x, y) => x + ',' + y;
    bp.buildings.forEach((b, i) => {
      const proto = ENTITY[b.type];
      const t = footprint(proto, [b.x, b.y], b.direction);
      const p = { index: i, name: b.type, kind: proto.type, x0: t.x0, y0: t.y0, x1: t.x1, y1: t.y1 };
      if (proto.type === 'mining-drill') {
        p.drill = true;
        p.mines = miningArea(proto, [b.x, b.y]);
        if (b.type === 'electric-mining-drill') sh.electric++; else sh.burners++;
      } else if (proto.type === 'offshore-pump') p.water = waterTiles(proto, [b.x, b.y], b.direction);
      else if (proto.type === 'furnace') { sh.furnaces++; sh.wants.coal = (sh.wants.coal || 0) + proto.burns / COAL_J; }
      else if (proto.type === 'boiler') sh.wants.coal = (sh.wants.coal || 0) + proto.burns / COAL_J;
      else if (proto.type === 'assembling-machine' && b.recipe) {
        const r = recipes[b.recipe];
        for (const [item, n] of Object.entries(r.ingredients)) sh.wants[item] = (sh.wants[item] || 0) + proto.speed / r.energy * n;
      }
      for (let x = t.x0; x <= t.x1; x++) for (let y = t.y0; y <= t.y1; y++) owner.set(key(x, y), p);
      sh.parts[i] = p;
    });
    // (ground kept for a bay: not ours to build, but nothing else is put there)
    (bp.reserved || []).forEach((b, k) => {
      const proto = ENTITY[b.type];
      const t = footprint(proto, [b.x, b.y], b.direction);
      sh.parts[bp.buildings.length + k] = { index: bp.buildings.length + k, name: b.type, kind: proto.type, x0: t.x0, y0: t.y0, x1: t.x1, y1: t.y1, kept: true };
    });
    // (a power tail's first belt closes the gap to the row's, on the tile the row keeps: carriesOn of chip.js)
    if (bp.anchors) sh.parts.find(p => p.kind === 'transport-belt').joint = true;
    const onBelt = new Set();
    for (const b of bp.buildings) {
      const proto = ENTITY[b.type];
      if (proto.type !== 'inserter') continue;
      const at = v => { const r = rotate(v, b.direction); return owner.get(key(Math.floor(b.x + r[0]), Math.floor(b.y + r[1]))); };
      const from = at(proto.pickup), to = at(proto.insert);
      if (from && from.kind === 'furnace' && to && (to.kind === 'transport-belt' || to.kind === 'underground-belt')) onBelt.add(from);
    }
    sh.on_belt = onBelt.size;
    for (const port of bp.ports) {
      const b = bp.buildings[port.index];
      if (b && !sh.ports[port.kind][port.item]) sh.ports[port.kind][port.item] = { x: Math.floor(b.x), y: Math.floor(b.y), d: DIR4[b.direction] || 0 };
    }
    shapes.set(bp, sh);
    return sh;
  }

  return { ENTITY, library, parse, shape, footprint, miningArea, waterTiles, rotate, normal, identity, orientationKey };
})();
if (typeof module !== 'undefined') module.exports = Blueprints;
