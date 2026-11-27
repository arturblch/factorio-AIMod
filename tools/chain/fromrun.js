'use strict';
/*
  A world started where a speedrun stood at a minute (chain-model --at, with
  --against for the run): to see whether the model falls behind from the
  same point, or only carries a lag from before it. Its save keeps the
  statistics every 2 minutes, not the game itself, so the state is rebuilt:

   - buildings: the phases of the run's build order (D.RECIPE_SETS) that
     stood by the minute (the minute in each phase's name, the later of
     two), put down at once by the model's own rules (placement, patches,
     hook-ups), the burners picked up by then picked up;
   - research: the packs the run's labs had used by then, spent along the
     roadmap (the speedrun's queue, prerequisites first) - each technology
     whose units they pay is researched, the next one under way with what is
     left -, trigger technologies whose item the run had made; and anything
     the buildings standing need, with its prerequisites;
   - the boilers and labs the strategy adds on its own (the first ones), as
     many as the run had by then;
   - stock: what the run had made less what it used, placed and picked up
     by then (inventory, chests, belts), for the items the model knows;
   - made: the run's own totals by then, so rates after it compare.
  The bot stands at the base, its queue empty; time is the minute.
*/
const D = require('./data');
const S = require('./sim');
const {loadRun} = require('./compare');

const PACKS = ['automation-science-pack', 'logistic-science-pack', 'military-science-pack', 'chemical-science-pack',
  'production-science-pack', 'utility-science-pack'];

// the minute a phase stood by in the run, from its name ("... (12–14)" -> 14)
function phaseMinute(phase) {
  const m = /\(([\d–-]+)\)/.exec(phase.name);
  return m ? Math.max(...m[1].split(/[–-]/).map(Number)) : Infinity;
}

function closure(tech, into) {
  if (!D.TECHS[tech] || into.has(tech)) return;
  into.add(tech);
  for (const p of D.TECHS[tech].prerequisites) closure(p, into);
}

function startFromRun(world, run, minute, setName) {
  const dump = loadRun(run);
  const set = D.RECIPE_SETS[setName];
  if (!set) throw new Error('--at needs --recipes');
  const k = minute / 2;
  const sum = (s) => (s || []).slice(0, k).reduce((a, b) => a + b, 0);
  const done = set.phases.filter(p => phaseMinute(p) <= minute);

  // research
  const techs = new Set();
  const need = (name) => { const t = S.techFor(name); if (t) closure(t, techs); };
  for (const p of done) {
    if (p.after) closure(p.after, techs);
    for (const u of p.units) {
      const m = D.METHODS[u.method];
      if (m.building) need(m.building);
      for (const n of m.needs || []) need(n);
      for (const item in m.cost) need(item);
      if (D.RECIPES[u.item]) need(u.item);
    }
  }
  for (const pack of PACKS) if (sum(dump.made[pack]) > 0) need(pack);
  // the packs the labs used, spent along the roadmap
  const budget = {};
  for (const pack of PACKS) budget[pack] = sum(dump.used[pack]);
  let underWay = null;
  for (const t of world.roadmap) {
    const tech = D.TECHS[t];
    if (tech.trigger) {
      if (tech.trigger.item && sum(dump.made[tech.trigger.item]) >= tech.trigger.count) closure(t, techs);
      continue;
    }
    if (techs.has(t)) { for (const pk in tech.packs) budget[pk] -= tech.packs[pk] * tech.count; continue; }
    const units = Math.min(...Object.keys(tech.packs).map(pk => Math.max(0, budget[pk] || 0) / tech.packs[pk]));
    if (units >= tech.count) {
      closure(t, techs);
      for (const pk in tech.packs) budget[pk] -= tech.packs[pk] * tech.count;
    } else {
      if (units >= 1) underWay = {tech: t, progress: Math.floor(units)};
      break;
    }
  }
  // in the order of the roadmap (prerequisites first), then the rest
  const order = [...world.roadmap.filter(t => techs.has(t)), ...[...techs].filter(t => !world.roadmap.includes(t))];
  for (const t of order) if (!world.researched.has(t)) S.complete(world, t);
  if (underWay && !world.researched.has(underWay.tech) &&
    D.TECHS[underWay.tech].prerequisites.every(q => world.researched.has(q))) world.research = underWay;

  // buildings
  world.phaseBuilt = world.phaseBuilt || {};
  world.phaseRemoved = world.phaseRemoved || {};
  for (const p of done) {
    for (const u of p.units) {
      for (let i = 0; i < u.count; i++) {
        const where = S.placement(world, u.method, u.item);
        if (!where) break;
        S.finish(world, {type: 'place', method: u.method, item: u.item, loc: where.loc, extra: where.extra,
          phaseKey: p.name + ':' + u.method + ':' + u.item});
      }
    }
    if (p.remove) {
      let left = p.remove === 'all' ? Infinity : p.remove;
      for (const unit of Object.values(world.units)) {
        if (unit.method !== 'burner-drill' || unit.count <= 0 || left <= 0) continue;
        const n = Math.min(left, unit.count);
        S.finish(world, {type: 'remove', key: S.unitKey(unit.method, unit.item, unit.loc), n, phaseRemove: p.name});
        left -= n;
      }
    }
  }

  // the first boilers and labs the strategy adds itself: as many as the run had
  const standing = (e) => sum(dump.built[e]) - sum(dump.mined[e]);
  const have = (m) => Object.values(world.units).filter(u => u.method === m).reduce((a, u) => a + u.count, 0);
  for (const [method, item, entity] of [['steam', 'power', 'boiler'], ['lab', 'research', 'lab']]) {
    for (let i = have(method); i < standing(entity); i++) {
      const where = S.placement(world, method, item);
      if (where) S.finish(world, {type: 'place', method, item, loc: where.loc, extra: where.extra});
    }
  }

  // stock: made - used - placed + picked up, for what the model knows
  world.stock = {};
  const names = new Set([...Object.keys(dump.made), ...Object.keys(dump.built)]);
  for (const n of names) {
    if (!D.RECIPES[n] && !D.HAND_MINE[n]) continue;
    const v = sum(dump.made[n]) - sum(dump.used[n]) - sum(dump.built[n]) + sum(dump.mined[n]);
    if (v >= 1) world.stock[n] = Math.round(v);
  }
  world.made = {};
  for (const n in dump.made) world.made[n] = sum(dump.made[n]);
  world.t = minute * 60;
  world.bot.at = 'base';
  world.startedAt = minute;
  S.event(world, 'старт с ' + minute + '-й мин забега: фазы ' + done.map(p => p.name).join(', '));
  return world;
}

module.exports = {startFromRun, phaseMinute};
