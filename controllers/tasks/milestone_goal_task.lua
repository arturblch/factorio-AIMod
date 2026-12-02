require 'task'
require 'util'
require 'util/logger'
require 'util/inventories'
require 'util/pickup'
require 'controllers/tasks/fuel_building_task'
require 'controllers/tasks/feed_machine_task'
require 'controllers/tasks/collect_blueprint_output_task'
require 'controllers/tasks/gatherResourcesTask'
require 'controllers/tasks/build_blueprint_task'
require 'controllers/tasks/lay_belt_task'
require 'controllers/tasks/research_task'
require 'controllers/blueprints/library'
require 'controllers/rules'
require 'controllers/milestone'
require 'controllers/tasks/stage_task'
require 'controllers/condition'

--[[
  MilestoneGoalTask: the bot's goal, to reach one milestone of the solver's
  (controllers/milestone.lua). Never done while the game goes on: what it has
  built needs upkeep.

  Responsible for: the order of the work towards the milestone. It follows the
  plan's chain of blueprints (blueprints/orders.lua) and researches what leads
  to the milestone. Each time it is on top it pushes one step and nothing else:
   - upkeep first (the "upkeep" rules: refuelling, emptying coal),
   - else the next step (MilestoneGoalTask.step, the "step" rules: the next
     research, the next blueprint to build, topping the science up),
   - with the order through and the research done, only the upkeep is left.
  Not its business: how a blueprint is placed (BuildBlueprintTask), how an item
  is got (GatherResourceTask), how the bot behaves meanwhile (the rules).

  Made by: AIMod.setup_bot (control.lua), for the game's default plan and
  milestone; the scenario test (tests/scenario_test.lua) for the scenario's.
  Makes, through the rules: BuildBlueprintTask, ResearchTask,
  CollectBlueprintOutputTask, FuelBuildingTask, GatherResourceTask.

   - order: string; a plan, a key of blueprints/orders.lua
   - milestone: string; the technology to reach (default AIMod.DEFAULT_MILESTONE)
   - state: {stage index = "running" | "background" | "done"}; a stage with no
     entry has not started. A research stage is in the background once the
     labs have all the packs and only the research is left: the next stage
     goes on meanwhile, and the stage is done when the research is. What is running is the StageTask on the stack; the rest of a
     stage's state (ready, waiting) is worked out from its needs, see board
]]
MilestoneGoalTask = Task:new()

MilestoneGoalTask.ORDERS = require 'blueprints/orders';
-- The technologies to research for an order that names none, prerequisites
-- first (MilestoneGoalTask.roadmap).
MilestoneGoalTask.RESEARCH = {"automation", "electric-mining-drill", "logistic-science-pack", "steel-processing"};

-- The stages of plan `name` to carry out on the way to milestone `milestone`, in
-- order: those of the sections of its chain up to that one, or all of them for a
-- milestone past its end (the plan goes on, the mod's blueprints do not). Each
-- is {id=, build={blueprint names}, research={technologies} or nil, needs=, milestone=}.
function MilestoneGoalTask.stages(name, milestone)
  local result = {};
  for i, section in ipairs(MilestoneGoalTask.ORDERS[name]) do
    for j, stage in ipairs(section.stages) do
      result[#result + 1] = {id=stage.id, build=stage.build or {}, research=stage.research,
        needs=stage.needs,
        milestone=section.milestone};
    end
    if(section.milestone == milestone) then
      return result;
    end
  end
  return result;
end

-- The blueprints of plan `name` to build on the way to milestone `milestone`, in
-- order (the `build` of its stages).
function MilestoneGoalTask.queue(name, milestone)
  local result = {};
  for i, stage in ipairs(MilestoneGoalTask.stages(name, milestone)) do
    for j, blueprint in ipairs(stage.build) do result[#result + 1] = blueprint; end
  end
  return result;
end

-- The technologies to research to reach the solver's milestone `name`: those
-- of every milestone up to it, in the plan's sequence (optional ones with
-- them); prerequisites come by themselves (MilestoneGoalTask.roadmap).
function MilestoneGoalTask.research_until(name)
  local result = {};
  for i, milestone in ipairs(Milestone.list()) do
    for j, tech in ipairs(milestone.research) do result[#result + 1] = tech; end
    if(milestone.tech == name) then
      return result;
    end
  end
  error("no milestone " .. tostring(name));
end

function MilestoneGoalTask:achieved (args)
  return false;
end

function MilestoneGoalTask:toString()
  return "MilestoneGoalTask - " .. self.order;
end

local function blueprints(player)
  local manager = storage.resource_managers[player.index];
  local result = {};
  for i, source in ipairs(manager and manager.sources or {}) do
    if(source.blueprint and source:is_valid()) then
      result[#result + 1] = source.blueprint;
    end
  end
  return result;
end

-- The upkeep due now by the rules that are on, or nil.
function MilestoneGoalTask.upkeep(player)
  return Rules.run("upkeep", {player=player});
end

-- Whether building a blueprint, or a research ("research <tech>"), was given up on.
function MilestoneGoalTask.given_up(player, name)
  for i, failed in ipairs(storage.failed_goals and storage.failed_goals[player.index] or {}) do
    if(failed == name) then return true; end
  end
  return false;
end

-- Whether every building of `blueprint` can be crafted now (an assembling
-- machine waits for automation) and its machines' recipes are unlocked (green
-- science waits for its research).
local function can_make(player, blueprint)
  for i, building in ipairs(blueprint.buildings) do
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
function MilestoneGoalTask.roadmap(force, goals)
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
function MilestoneGoalTask.next_research(player, goals)
  local found = {};
  for i, name in ipairs(MilestoneGoalTask.roadmap(player.force, goals or MilestoneGoalTask.RESEARCH)) do
    if(not MilestoneGoalTask.given_up(player, "research " .. name)) then
      found[#found + 1] = name;
      if(#found == 2) then break; end
    end
  end
  return found[1], found[2];
end

-- Whether the next technology of `techs` (names) is in the labs' hands: queued,
-- and every pack it takes carried in, so that only waiting is left (the
-- research of ResearchTask, which is done by then). False when there is none.
function MilestoneGoalTask.research_fed(player, techs)
  local tech = MilestoneGoalTask.next_research(player, techs);
  return tech ~= nil and ResearchTask:new{tech=tech}:achieved{player=player};
end

-- The index in `order` of the first entry to start now: not in `taken`
-- ({index = true}) and of a blueprint `usable(name)` allows. Nil when none is.
function MilestoneGoalTask.next(order, taken, usable)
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
     unless a blueprint of the order that can be built now makes a pack of it no
     blueprint of ours makes yet: then the order goes on up to it, so that the
     packs come from machines and not from the hand-craft queue.
   - Else the first entry not started whose buildings can be had: one that
     waits for a research (a science blueprint before automation) is passed
     over until it can be built. A blueprint given up on is passed over for good.
   - With nothing to build, the science machines are topped up before one of
     them runs low.
]]
-- (`ahead`: the names of the blueprints of later stages, which only the
-- look-ahead for the packs sees.)
function MilestoneGoalTask.step(player, order, taken, goals, ahead)
  local powered, making = false, {};
  for i, blueprint in ipairs(blueprints(player)) do
    powered = powered or blueprint.power == true;
    for j, pack in ipairs(blueprint.packs or {}) do
      making[pack] = true;
    end
  end
  local function usable(name)
    local blueprint = BlueprintLibrary.get(name);
    -- a power blueprint's buildings wait for triggers only, which
    -- BuildBlueprintTask researches itself
    return blueprint ~= nil and not MilestoneGoalTask.given_up(player, name) and (blueprint.power == true or can_make(player, blueprint));
  end
  local left = false;
  for i, name in ipairs(order) do
    left = left or (not taken[i] and not MilestoneGoalTask.given_up(player, name));
  end
  local research, after = MilestoneGoalTask.next_research(player, goals);
  if(not Rules.on(player, "research")) then
    research, after = nil, nil;
  end
  local supplying = false; -- the research is to be supplied now
  if(research and powered) then
    local takes = {};
    for i, ingredient in ipairs(player.force.technologies[research].research_unit_ingredients) do
      takes[ingredient.name] = true;
    end
    -- the entries not started, and the blueprints of the stages after
    local looking, none = {}, {};
    for i, name in ipairs(order) do
      if(not taken[i]) then looking[#looking + 1] = name; end
    end
    for i, name in ipairs(ahead or {}) do looking[#looking + 1] = name; end
    local coming = Rules.on(player, "research_after_blueprint") and MilestoneGoalTask.next(looking, none, function(name)
      for j, pack in ipairs(usable(name) and BlueprintLibrary.get(name).packs or {}) do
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

-- The upkeep due now, else the step of `order` (MilestoneGoalTask.step): the
-- tasks, {} to wait, or nil once there is nothing left.
function MilestoneGoalTask.work(player, order, taken, goals, ahead)
  return MilestoneGoalTask.upkeep(player) or MilestoneGoalTask.step(player, order, taken, goals, ahead);
end

-- The stage task for stage `index` of `stages`, with the result that stands once
-- it is done and what the stages after it build.
local function stage_task(stages, index)
  local before, ahead = {}, {};
  for i, stage in ipairs(stages) do
    for j, name in ipairs(stage.build) do
      if(i <= index) then before[#before + 1] = name; end
      if(i > index) then ahead[#ahead + 1] = name; end
    end
  end
  local stage = stages[index];
  return StageTask:new{id=stage.id, build=stage.build, research=stage.research,
    needs=stage.needs, ahead=ahead,
    result=Milestone.counts(before)};
end

--[[
  The stages as one line, to see what is going on and in which order: how many
  are done, which one runs (it is the StageTask on the stack), which could
  start now (their needs hold), and which wait, with what they lack.
  "done 17/19 | running R25 | ready R27 | waiting R31 (labs 0/1)"
]]
function MilestoneGoalTask:board(player, stages, through)
  local done, running, background, ready, waiting = 0, {}, {}, {}, {};
  for i, stage in ipairs(stages) do
    local name = stage.id or "own";
    if(self.state[i] == "done") then
      done = done + 1;
    elseif(self.state[i] == "running") then
      running[#running + 1] = name;
    elseif(self.state[i] == "background") then
      background[#background + 1] = name;
    else
      local lacking = Condition.missing(player, stage.needs or {}, through);
      if(#lacking == 0) then
        ready[#ready + 1] = name;
      else
        waiting[#waiting + 1] = name .. " (" .. table.concat(lacking, ", ") .. ")";
      end
    end
  end
  -- the first few, then how many more
  local function list(names)
    if(#names == 0) then return "-"; end
    local shown = {};
    for i = 1, math.min(#names, 3) do shown[i] = names[i]; end
    return table.concat(shown, ", ") .. (#names > 3 and (" +" .. (#names - 3)) or "");
  end
  return "done " .. done .. "/" .. #stages .. " | running " .. list(running) .. " | background " .. list(background) .. " | ready " ..
    list(ready) .. " | waiting " .. list(waiting);
end

function MilestoneGoalTask:tick (args)
  local player = args.player;
  local milestone = self.milestone or AIMod.DEFAULT_MILESTONE;
  -- ticked again only once the stage task pushed last is through
  local stages = MilestoneGoalTask.stages(self.order, milestone);
  self.state = self.state or {};
  for i, state in pairs(self.state) do
    local research = stages[i].research;
    if(state == "running") then -- its stage task is through
      self.state[i] = (research and MilestoneGoalTask.next_research(player, research)) and "background" or "done";
    end
  end
  for i, state in pairs(self.state) do
    local research = stages[i].research;
    if(state == "background") then
      if(not MilestoneGoalTask.next_research(player, research)) then
        self.state[i] = "done";
      elseif(not MilestoneGoalTask.research_fed(player, research)) then
        self.state[i] = nil; -- the labs want more packs: ready again
      end
    end
  end
  -- the first stage not through whose needs hold, in the plan's order
  local through, waiting = {}, nil;
  for i, stage in ipairs(stages) do
    if(self.state[i] == "done" and stage.id) then through[stage.id] = true; end
  end
  for i, stage in ipairs(stages) do
    if(not self.state[i]) then
      waiting = true;
      if(Condition.holds(player, stage.needs, through)) then
        self.state[i] = "running";
        args.machine:pushSingle(stage_task(stages, i));
        return;
      end
    end
  end
  for i, state in pairs(self.state) do
    waiting = waiting or state == "background";
  end
  if(waiting) then
    -- stages are left but none can start yet: the upkeep meanwhile
    local tasks = MilestoneGoalTask.upkeep(player);
    if(tasks and #tasks > 0) then
      args.machine:pushStart(tasks);
    end
    return;
  end
  -- the stages are through: what is left is the upkeep and the research
  local tasks = MilestoneGoalTask.work(player, {}, {}, MilestoneGoalTask.research_until(milestone));
  if(not tasks) then
    AIMod.goals_done(player);
    return;
  end
  if(#tasks > 0) then
    args.machine:pushStart(tasks);
  end
end
