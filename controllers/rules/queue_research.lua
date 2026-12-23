require 'controllers/rules/rule'

--[[
  QueueResearch: the labs and the science machines work without the bot, but
  only while something is queued, and the bot queues a research where it feeds
  one: in a research stage, or once the stages are through. A stage that
  builds left the queue empty, however long it took (on seed 4 from
  logistic-science-pack at 52 min to the end of the stages at 99,
  2026-12-11). So every `every` ticks all of the way to the milestone that
  the labs can take is queued, behind what is queued: the technologies whose
  every pack a blueprint of ours that stands makes, in the roadmap's order,
  what the plan needs before what nothing of ours needs (`spare`, blueprints/orders.lua).
  It takes no walking and no crafting.
]]
QueueResearch = Rule:new{name="queue_research", where="AIMod.tick_bot",
  does="keeps queued what the labs can take, whatever the bot builds meanwhile",
  levels={every=600}};

-- Adds to the queue of `force` the technologies of the roadmap to `goals`
-- that take only packs of `making` ({name = true}), whose prerequisites are
-- researched or queued, and that `skip(name)` doesn't rule out, and keeps the
-- queue in the roadmap's order: what could not be queued before (a pack or a
-- prerequisite missing) goes ahead of what is wanted later. Without this the
-- plastics of the next milestone waited 15 minutes behind the rocket's
-- technologies, queued while no crude oil was found (seed 4, 2026-12-22).
-- (What the labs have put into one set back stays with it.)
function QueueResearch.fill(force, goals, making, skip)
  local queue, queued = {}, {};
  for i, tech in ipairs(force.research_queue or {}) do
    queue[i], queued[tech.name] = tech.name, true;
  end
  local roadmap, known = MilestoneGoalTask.roadmap(force, goals), {};
  for i, name in ipairs(roadmap) do known[name] = true; end
  -- one queued by somebody else stays in front
  local wanted = {};
  for i, name in ipairs(queue) do
    if(not known[name]) then wanted[#wanted + 1] = name; end
  end
  for i, name in ipairs(roadmap) do
    local tech = force.technologies[name];
    local fits = not queued[name] and not skip(name);
    for j, ingredient in ipairs(tech.research_unit_ingredients) do
      fits = fits and making[ingredient.name] == true;
    end
    for prerequisite, before in pairs(tech.prerequisites) do
      fits = fits and (before.researched or queued[prerequisite] == true);
    end
    if(fits) then queued[name] = true; end
    if(queued[name]) then wanted[#wanted + 1] = name; end
  end
  -- the queue is good up to its first name out of order; the rest is queued again
  local good = 0;
  while(queue[good + 1] and queue[good + 1] == wanted[good + 1]) do good = good + 1; end
  if(good < #queue) then
    local kept = {};
    for i = 1, good do kept[i] = queue[i]; end
    force.research_queue = kept;
  end
  for i = good + 1, #wanted do force.add_research(wanted[i]); end
end

function QueueResearch.tick(player, machine)
  if(game.tick % QueueResearch.levels.every ~= 0 or not Rules.on(player, "queue_research")
      or not Rules.on(player, "research")) then
    return;
  end
  -- the order's own task, at the bottom of the stack, says how far to research
  local entry = machine.goals;
  while(entry and entry.next) do entry = entry.next; end
  local milestone = entry and entry.current.milestone;
  if(not milestone) then return; end
  local making = {};
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, pack in ipairs(blueprint.packs or {}) do making[pack] = true; end
  end
  -- (those the bot carries out of a chest: the blue ones were never queued, 2026-12-22)
  for i, pack in ipairs(CarryPacks.packs(player)) do making[pack] = true; end
  QueueResearch.fill(player.force, MilestoneGoalTask.research_until(milestone, entry.current.order), making, function(name)
    return MilestoneGoalTask.given_up(player, "research " .. name);
  end);
end
