require 'task'
require 'util'
require 'util/logger'
require 'util/inventories'
require 'util/pickup'
require 'controllers/tasks/fuel_building_task'
require 'controllers/tasks/collect_production_block_output_task'
require 'controllers/tasks/gatherResourcesTask'
require 'controllers/tasks/build_production_block_task'
require 'controllers/tasks/research_task'
require 'controllers/production_blocks/library'
require 'controllers/rules'

--[[
  BuildOrderTask
  The bot's goal: follow a build order (blueprints/orders.lua) up to a
  milestone of the solver's and research what leads to it. Never done: the
  blueprints need upkeep for as long as the game goes on. The upkeep and the
  behaviour around it are the rules' (controllers/rules/); the order holds
  only the chain. Each time it is on top it pushes one step:
   - Upkeep first (the "upkeep" rules): burner production blocks stop within minutes
     otherwise. Plates and stone wait in their production blocks until something takes
     them.
   - Then the next step of the order (BuildOrderTask.step, the "step" rules).
     Once the order is through and the research done, only the upkeep is left.
   - order: string; a plan, a key of blueprints/orders.lua
   - milestone: string; the technology to reach (default AIMod.DEFAULT_MILESTONE)
]]
BuildOrderTask = Task:new()

BuildOrderTask.ORDERS = require 'blueprints/orders';
-- The technologies to research for an order that names none, prerequisites
-- first (BuildOrderTask.roadmap).
BuildOrderTask.RESEARCH = {"automation", "electric-mining-drill", "logistic-science-pack", "steel-processing"};

local MILESTONES = require 'blueprints/milestones';

-- The blueprints of plan `name` to build on the way to milestone `milestone`, in
-- order: the sections of its chain up to that one, or all of them for a
-- milestone past its end (the plan goes on, the mod's blueprints do not).
function BuildOrderTask.queue(name, milestone)
  local result = {};
  for i, section in ipairs(BuildOrderTask.ORDERS[name]) do
    for j, blueprint in ipairs(section.build) do result[#result + 1] = blueprint; end
    if(section.milestone == milestone) then
      return result;
    end
  end
  return result;
end

-- The technologies to research to reach the solver's milestone `name`: those
-- of every milestone up to it, in the plan's sequence (optional ones with
-- them); prerequisites come by themselves (BuildOrderTask.roadmap).
function BuildOrderTask.research_until(name)
  local result = {};
  for i, milestone in ipairs(MILESTONES) do
    for j, tech in ipairs(milestone.research) do result[#result + 1] = tech; end
    if(milestone.tech == name) then
      return result;
    end
  end
  error("no milestone " .. tostring(name));
end

function BuildOrderTask:achieved (args)
  return false;
end

function BuildOrderTask:toString()
  return "BuildOrderTask - " .. self.order;
end

local function production_blocks(player)
  local manager = storage.resource_managers[player.index];
  local result = {};
  for i, source in ipairs(manager and manager.sources or {}) do
    if(source.production_block and source:is_valid()) then
      result[#result + 1] = source.production_block;
    end
  end
  return result;
end

-- The upkeep due now by the rules that are on, or nil.
function BuildOrderTask.upkeep(player)
  return Rules.run("upkeep", {player=player});
end

-- Whether building a production block, or a research ("research <tech>"), was given up on.
local function given_up(player, name)
  for i, failed in ipairs(storage.failed_goals and storage.failed_goals[player.index] or {}) do
    if(failed == name) then return true; end
  end
  return false;
end

-- Whether every building of `production block` can be crafted now (an assembling
-- machine waits for automation) and its machines' recipes are unlocked (green
-- science waits for its research).
local function can_make(player, production_block)
  for i, building in ipairs(production_block.buildings) do
    local recipe = player.force.recipes[building.type];
    if(not (recipe and recipe.enabled)) then
      return false;
    end
    local made = building.recipe and player.force.recipes[building.recipe];
    if(made and not made.enabled) then
      return false;
    end
  end
  return true;
end

-- The technologies to research with science packs for `goals` (names), in
-- order, prerequisites first; researched ones and those that research
-- triggers unlock (ResearchTriggerTask's) are left out, but their
-- prerequisites come in.
function BuildOrderTask.roadmap(force, goals)
  local order, seen = {}, {};
  local function visit(name)
    if(seen[name]) then return; end
    seen[name] = true;
    local tech = force.technologies[name];
    if(not tech or tech.researched) then return; end
    local prerequisites = {};
    for prerequisite in pairs(tech.prerequisites) do prerequisites[#prerequisites + 1] = prerequisite; end
    table.sort(prerequisites);
    for i, prerequisite in ipairs(prerequisites) do
      visit(prerequisite);
    end
    if(#tech.research_unit_ingredients > 0) then
      order[#order + 1] = name;
    end
  end
  for i, goal in ipairs(goals or {}) do visit(goal); end
  return order;
end

-- The first technology of the roadmap to `goals` (default RESEARCH) not given
-- up on, and the one after it, or nil.
function BuildOrderTask.next_research(player, goals)
  local found = {};
  for i, name in ipairs(BuildOrderTask.roadmap(player.force, goals or BuildOrderTask.RESEARCH)) do
    if(not given_up(player, "research " .. name)) then
      found[#found + 1] = name;
      if(#found == 2) then break; end
    end
  end
  return found[1], found[2];
end

-- The index in `order` of the first entry to start now: not in `taken`
-- ({index = true}) and of a production block `usable(name)` allows. Nil when none is.
function BuildOrderTask.next(order, taken, usable)
  for i, name in ipairs(order) do
    if(not taken[i] and usable(name)) then
      return i;
    end
  end
  return nil;
end

--[[
  The step due now of `order` (a list of blueprint names) towards `research`
  (technologies; default RESEARCH), `taken` its entries
  already started ({index = true}, updated here): the tasks, {} to wait, or
  nil once the order is through and its research done. The "step" rules that
  are on are asked in turn:
   - The next research first (once power stands and while something is due:
     a lab lacking packs, a science machine running low, see ResearchTask),
     unless a production block of the order that can be built now makes a pack of it no
     production block of ours makes yet: then the order goes on up to it, so that the
     packs come from machines and not from the hand-craft queue.
   - Else the first entry not started whose buildings can be had: one that
     waits for a research (a science production block before automation) is passed
     over until it can be built. A production block given up on is passed over for good.
   - With nothing to build, the science machines are topped up before one of
     them runs low.
]]
function BuildOrderTask.step(player, order, taken, goals)
  local powered, making = false, {};
  for i, production_block in ipairs(production_blocks(player)) do
    powered = powered or production_block.power == true;
    for j, pack in ipairs(production_block.packs or {}) do
      making[pack] = true;
    end
  end
  local function usable(name)
    local production_block = ProductionBlockLibrary.get(name);
    -- a power production block's buildings wait for triggers only, which
    -- BuildProductionBlockTask researches itself
    return production_block ~= nil and not given_up(player, name) and (production_block.power == true or can_make(player, production_block));
  end
  local left = false;
  for i, name in ipairs(order) do
    left = left or (not taken[i] and not given_up(player, name));
  end
  local research, after = BuildOrderTask.next_research(player, goals);
  if(not Rules.on(player, "research")) then
    research, after = nil, nil;
  end
  local supplying = false; -- the research is to be supplied now
  if(research and powered) then
    local takes = {};
    for i, ingredient in ipairs(player.force.technologies[research].research_unit_ingredients) do
      takes[ingredient.name] = true;
    end
    local coming = Rules.on(player, "research_after_block") and BuildOrderTask.next(order, taken, function(name)
      for j, pack in ipairs(usable(name) and ProductionBlockLibrary.get(name).packs or {}) do
        if(takes[pack] and not making[pack]) then return true; end
      end
      return false;
    end);
    supplying = not coming;
  end
  -- a ResearchTask if something is due, with `feeding` one that doesn't wait
  -- for a machine to run low
  local function supply(feeding)
    local task = ResearchTask:new{tech=research, after=after, feeding=feeding};
    if(not task:achieved{player=player}) then
      return {task};
    end
    ResearchTask.queue_after(player.force, player.force.technologies[research], after);
    return nil;
  end
  local tasks = Rules.run("step", {player=player, order=order, taken=taken, usable=usable,
    supplying=supplying, supply=supply});
  if(tasks) then
    return tasks;
  end
  if(left or research) then
    return {};
  end
  return nil;
end

function BuildOrderTask:tick (args)
  local player = args.player;
  local tasks = BuildOrderTask.upkeep(player);
  if(not tasks) then
    self.taken = self.taken or {};
    local milestone = self.milestone or AIMod.DEFAULT_MILESTONE;
    tasks = BuildOrderTask.step(player, BuildOrderTask.queue(self.order, milestone), self.taken,
      BuildOrderTask.research_until(milestone));
    if(not tasks) then
      AIMod.goals_done(player);
      return;
    end
  end
  if(#tasks > 0) then
    args.machine:pushStart(tasks);
  end
end
