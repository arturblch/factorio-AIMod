require 'controllers/rules/rule'

--[[
  QueueResearch: the labs and the science machines work without the bot, but
  only while something is queued, and the bot queues a research where it feeds
  one: in a research stage, or once the stages are through. A stage that
  builds left the queue empty, however long it took (on seed 4 from
  logistic-science-pack at 52 min to the end of the stages at 99,
  2026-12-11). So every `every` ticks all of the way to the milestone that
  the labs can take is queued, behind what is queued: the technologies whose
  every pack a blueprint of ours that stands makes, in the roadmap's order.
  It takes no walking and no crafting.
]]
QueueResearch = Rule:new{name="queue_research", where="AIMod.tick_bot",
  does="keeps queued what the labs can take, whatever the bot builds meanwhile",
  levels={every=600}};

-- Adds to the queue of `force` the technologies of the roadmap to `goals`
-- that take only packs of `making` ({name = true}), whose prerequisites are
-- researched or queued, and that `skip(name)` doesn't rule out.
function QueueResearch.fill(force, goals, making, skip)
  local queued = {};
  for i, tech in ipairs(force.research_queue or {}) do queued[tech.name] = true; end
  for i, name in ipairs(MilestoneGoalTask.roadmap(force, goals)) do
    local tech = force.technologies[name];
    local fits = not queued[name] and not skip(name);
    for j, ingredient in ipairs(tech.research_unit_ingredients) do
      fits = fits and making[ingredient.name] == true;
    end
    for prerequisite, known in pairs(tech.prerequisites) do
      fits = fits and (known.researched or queued[prerequisite] == true);
    end
    if(fits and force.add_research(name)) then queued[name] = true; end
  end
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
  QueueResearch.fill(player.force, MilestoneGoalTask.research_until(milestone), making, function(name)
    return MilestoneGoalTask.given_up(player, "research " .. name);
  end);
end
