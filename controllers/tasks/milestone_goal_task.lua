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
require 'controllers/floorplan'

local log = Logger.makeLogger("MilestoneGoalTask");

--[[
  MilestoneGoalTask: the bot's goal, to reach one milestone of the replay's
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
   - state: {stage key = "running" | "suspended" | "background" | "done"}; a
     stage with no entry has not started. A stage with a start time (`at`) goes
     ahead of the rest once that time has come and its needs hold: the stage
     running sets itself aside between two of its steps (suspended) and goes on
     from where it was when its turn comes again. Keyed by the stage (its id, or for one of the mod's
     own its milestone and place in the section), not by its place in the
     order, so a saved game still knows its stages once orders.lua changes. A research stage is in the background once the
     labs have all the packs and only the research is left: the next stage
     goes on meanwhile, and the stage is done when the research is. What is running is the StageTask on the stack; the rest of a
     stage's state (ready, waiting) is worked out from its needs, see board
   - tasks: {stage key = StageTask} of the stages running or suspended
]]
MilestoneGoalTask = Task:new()
-- asks the upkeep rules itself each time it is on top (Preempt, JamTimeout)
MilestoneGoalTask.decides_upkeep = true;

MilestoneGoalTask.ORDERS = require 'blueprints/orders';
-- The technologies to research for an order that names none, prerequisites
-- first (MilestoneGoalTask.roadmap).
MilestoneGoalTask.RESEARCH = {"automation", "electric-mining-drill", "logistic-science-pack", "steel-processing"};

-- The stages of plan `name` to carry out on the way to milestone `milestone`, in
-- order: those of the sections of its chain up to that one, or all of them for a
-- milestone past its end (the plan goes on, the mod's blueprints do not). Each
-- is {id=, key=, build={blueprint names}, research={technologies} or nil, needs=,
-- milestone=}; `key` names it in MilestoneGoalTask.state, in the plan of the base
-- and in the `needs` of other stages: its id, or for one of the mod's own the key
-- blueprints/base.lua gives it.
function MilestoneGoalTask.stages(name, milestone)
  local result = {};
  for i, section in ipairs(MilestoneGoalTask.ORDERS[name]) do
    for j, stage in ipairs(section.stages) do
      result[#result + 1] = {id=stage.id, key=stage.id or stage.key or (section.milestone .. "/" .. j),
        build=stage.build or {}, research=stage.research,
        needs=stage.needs, at=stage.at, fill=stage.fill, fill_max=stage.fill_max, reserve=stage.reserve, optional=stage.optional, on_top=stage.on_top, remove=stage.remove, expedition=stage.expedition, proof=stage.proof,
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

-- The technologies to research to reach the replay's milestone `name` by plan
-- `order` (default AIMod.DEFAULT_ORDER): first what the phases up to it need, in
-- the plan's sequence, then the replay's that nothing of ours needs (`spare`),
-- for labs with nothing else to do.
-- Prerequisites come by themselves (MilestoneGoalTask.roadmap).
function MilestoneGoalTask.research_until(name, order)
  local result, spare = {}, {};
  for i, section in ipairs(MilestoneGoalTask.ORDERS[order or AIMod.DEFAULT_ORDER]) do
    for j, tech in ipairs(section.research) do result[#result + 1] = tech; end
    for j, tech in ipairs(section.spare or {}) do spare[#spare + 1] = tech; end
    if(section.milestone == name) then
      for j, tech in ipairs(spare) do result[#result + 1] = tech; end
      return result;
    end
  end
  error("no milestone " .. tostring(name));
end

-- The technologies the phase of milestone `name` needs, by plan `order` (as research_until).
function MilestoneGoalTask.research_of(name, order)
  for i, section in ipairs(MilestoneGoalTask.ORDERS[order or AIMod.DEFAULT_ORDER]) do
    if(section.milestone == name) then return section.research; end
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

-- The upkeep due now by the rules that are on, or nil. The tasks are marked
-- `upkeep`: while one is on the stack, Preempt puts no other round above it.
-- With nothing due the tick is noted (Preempt.done): Preempt asks again when that is long ago.
function MilestoneGoalTask.upkeep(player)
  local tasks = Rules.run("upkeep", {player=player});
  if(not tasks or #tasks == 0) then Preempt.done(player); end
  for i, task in ipairs(tasks or {}) do task.upkeep = true; end
  return tasks;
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

-- What `blueprint` brings our labs: the packs its own labs get (`packs`) and what it leaves for the bot to carry
-- (`outputs`: the blue packs, in a chest, see CarryPacks). A list of names, some of them no packs.
local function packs_of(blueprint)
  local result = {};
  for i, pack in ipairs(blueprint.packs or {}) do result[#result + 1] = pack; end
  for i, output in ipairs(blueprint.outputs or {}) do result[#result + 1] = output.type; end
  return result;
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
function MilestoneGoalTask.step(player, order, taken, goals, ahead, optional_from, slots)
  local powered, making = false, {};
  for i, blueprint in ipairs(blueprints(player)) do
    powered = powered or (blueprint.power == true and blueprint.generates ~= false);
    for j, pack in ipairs(packs_of(blueprint)) do
      making[pack] = true;
    end
  end
  -- seq [recipe]: a blueprint not usable yet is passed over, and its stage waits for it
  local function usable(name)
    local blueprint = BlueprintLibrary.get(name);
    -- a power blueprint's buildings wait for triggers only, which
    -- BuildBlueprintTask researches itself
    return blueprint ~= nil and not MilestoneGoalTask.given_up(player, name) and ((blueprint.power == true and blueprint.generates ~= false) or can_make(player, blueprint));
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
    -- only a blueprint with a machine of its own making the pack: a lab column (2026-12-17) has labs that get the
    -- packs off a belt and makes none, and waiting for it held the first research (automation) for good
    local function makes(blueprint, pack)
      for j, building in ipairs(blueprint.buildings or {}) do
        if(building.recipe == pack) then return true; end
      end
      return false;
    end
    local coming = Rules.on(player, "research_after_blueprint") and MilestoneGoalTask.next(looking, none, function(name)
      local blueprint = usable(name) and BlueprintLibrary.get(name);
      for j, pack in ipairs(blueprint and packs_of(blueprint) or {}) do
        if(takes[pack] and not making[pack] and makes(blueprint, pack)) then return true; end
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
    supplying=supplying, supply=supply, optional_from=optional_from, slots=slots});
  if(tasks) then
    return tasks;
  end
  if(left or research) then
    return {};
  end
  return nil;
end

-- The upkeep due now, else the step of `order` (MilestoneGoalTask.step): the
-- tasks, {} to wait, or nil once there is nothing left. `slots`: the planned
-- cell of each entry of `order` (StageTask.slots, Floorplan), or nil.
function MilestoneGoalTask.work(player, order, taken, goals, ahead, optional_from, slots)
  return MilestoneGoalTask.upkeep(player) or MilestoneGoalTask.step(player, order, taken, goals, ahead, optional_from, slots);
end

-- The stage task for stage `index` of `stages`, with what it and the stages
-- before it that have run build (what should stand once it is through; those
-- it went ahead of and that haven't started are not in it) and what the stages
-- after it build.
local function stage_task(stages, index, state)
  local before, ahead, removed = {}, {}, {};
  for i = 1, index do
    for j, name in ipairs(stages[i].remove or {}) do removed[name] = true; end
  end
  for i, stage in ipairs(stages) do
    for j, name in ipairs(stage.build) do
      local ran = i == index or state[stage.key] == "done" or state[stage.key] == "background";
      if(i <= index and ran and not removed[name]) then before[#before + 1] = name; end
      if(i > index) then ahead[#ahead + 1] = name; end
    end
  end
  local stage = stages[index];
  local build = {};
  for i, name in ipairs(stage.build) do build[i] = name; end
  local slots = {};
  for i, name in ipairs(stage.build) do slots[i] = stage.key .. "#" .. i; end
  return StageTask:new{id=stage.id, key=stage.key, build=build, slots=slots, research=stage.research,
    fill=stage.fill, fill_max=stage.fill_max, expedition=stage.expedition, optional_from=stage.optional and 1 or (stage.fill and #build + 1) or nil,
    conditions=stage.needs, proof=stage.proof, ahead=ahead, remove=stage.remove,
    before=before};
end

-- The stages after `index` that the one there is to be set aside for: those
-- with a start time not started yet, as {{id=, at=, needs=}}.
local function timed_after(stages, index, state)
  local result = {};
  for i = index + 1, #stages do
    local stage = stages[i];
    if(stage.at and not state[stage.key]) then
      result[#result + 1] = {id=stage.id, at=stage.at, needs=stage.needs};
    end
  end
  return result;
end

-- The place in `stages` of the stage to run now, or nil: the first not started
-- whose start time has come, else the first set aside that has a start time
-- (it went ahead of the others and still does), else the first not started or
-- suspended; of any, only one whose needs hold.
-- seq [needs], [at]: what picks the next stage of the order (the constraints: docs/build-order.md). A stage
-- whose needs don't hold is passed, so the stages after it go ahead
function MilestoneGoalTask.pick(player, stages, state, through)
  for i, stage in ipairs(stages) do
    if(stage.at and not state[stage.key] and game.tick >= stage.at * 3600
        and Condition.holds(player, stage.needs, through)) then
      return i;
    end
  end
  for i, stage in ipairs(stages) do
    if(stage.at and state[stage.key] == "suspended" and Condition.holds(player, stage.needs, through)) then
      return i;
    end
  end
  for i, stage in ipairs(stages) do
    -- (one set aside for its first copy to give its product goes on once it has: StageTask.proof)
    local proven = state[stage.key] ~= "suspended" or not stage.proof or Condition.holds(player, {made=stage.proof});
    if((not state[stage.key] or state[stage.key] == "suspended") and proven and Condition.holds(player, stage.needs, through)) then
      return i;
    end
  end
  return nil;
end

-- Pushes the stage at `index`: its task, the one set aside if it was suspended.
function MilestoneGoalTask:start(args, stages, index, through)
  local stage = stages[index];
  local task = self.state[stage.key] == "suspended" and self.tasks[stage.key];
  if(task) then
    task.finished, task.yielded = nil, nil;
    log("Stage " .. (stage.id or stage.key or "own") .. " resumed at " .. string.format("%.1f", game.tick / 3600) .. " min", "INFO");
  else
    task = stage_task(stages, index, self.state);
  end
  self.state[stage.key] = "running";
  task.yields_to = timed_after(stages, index, self.state);
  task.through_stages = through;
  self.tasks[stage.key] = task;
  args.machine:pushSingle(task);
end

-- `state` keyed by the stages' keys. A game saved before the state was keyed
-- so holds it by the place of the stage in the order, taken as that of
-- `stages` (right as long as orders.lua is the same).
function MilestoneGoalTask.keyed(state, stages)
  local result = {};
  for key, value in pairs(state) do
    if(type(key) == "number") then
      if(stages[key]) then result[stages[key].key] = value; end
    else
      result[key] = value;
    end
  end
  return result;
end

-- Ticks the bot waits once nothing is to be done (a research in the labs):
-- what it asks then (the labs, the upkeep rules' searches over the surface)
-- is not for every tick.
MilestoneGoalTask.REST = 30;
-- (labs hold packs for far longer than this)
MilestoneGoalTask.SUPPLY_REST = 300;

function MilestoneGoalTask:tick (args)
  local player = args.player;
  if(self.rest_until and game.tick < self.rest_until) then return; end
  self.rest_until = nil;
  local milestone = self.milestone or AIMod.DEFAULT_MILESTONE;
  -- ticked again only once the stage task pushed last is through
  local stages = MilestoneGoalTask.stages(self.order, milestone);
  -- the whole order laid out once, before anything is built (Floorplan)
  if(not Floorplan.get(player) and Rules.on(player, "floorplan")) then
    Floorplan.compute(player, self.order or AIMod.DEFAULT_ORDER);
  end
  self.state = MilestoneGoalTask.keyed(self.state or {}, stages);
  self.tasks = self.tasks or {};
  local state = self.state;
  -- a stage of the order only: a key of a stage no longer in orders.lua is left be
  for i, stage in ipairs(stages) do
    local research = stage.research;
    if(state[stage.key] == "running") then -- its stage task is off the stack
      local task = self.tasks[stage.key];
      if(task and task.yielded) then
        state[stage.key] = "suspended";
      else
        self.tasks[stage.key] = nil;
        state[stage.key] = (research and MilestoneGoalTask.next_research(player, research)) and "background" or "done";
      end
    end
    if(state[stage.key] == "background") then
      if(not MilestoneGoalTask.next_research(player, research)) then
        state[stage.key] = "done";
      elseif(not MilestoneGoalTask.research_fed(player, research)) then
        state[stage.key] = nil; -- the labs want more packs: ready again
      end
    end
  end
  -- the first stage not through whose needs hold, in the plan's order
  local through, waiting = {}, nil;
  for i, stage in ipairs(stages) do
    if(state[stage.key] == "done") then through[stage.key] = true; end
  end
  local index = MilestoneGoalTask.pick(player, stages, state, through);
  if(index) then
    self:start(args, stages, index, through);
    return;
  end
  for i, stage in ipairs(stages) do
    waiting = waiting or state[stage.key] ~= "done";
  end
  if(waiting) then
    -- stages are left but none can start yet: the upkeep and the research meanwhile (a stage may wait for
    -- one of the milestone's: the pumpjack for oil gathering)
    local tasks = self:meanwhile(player, milestone);
    if(tasks and #tasks > 0) then
      args.machine:pushStart(tasks);
    else
      self.rest_until = game.tick + MilestoneGoalTask.REST;
    end
    return;
  end
  -- the stages are through: what is left is the upkeep and the research
  local tasks = self:meanwhile(player, milestone);
  if(tasks and #tasks > 0) then
    args.machine:pushStart(tasks);
    return;
  end
  if(not tasks and self.looked_at == game.tick) then
    AIMod.goals_done(player);
  end
  self.rest_until = game.tick + MilestoneGoalTask.REST;
end

-- What the stages not through build, while one of them is set aside for its first copy to give its product (proof);
-- nil otherwise. That wait is short, and a pack those blueprints make is then not to be made by hand: with the engine
-- lines waiting the bot went to craft blue packs and stood waiting for engines for good (seed 4, 2026-12-23).
function MilestoneGoalTask:unproven_ahead(milestone)
  local state, names, waits = self.state or {}, {}, false;
  for i, stage in ipairs(MilestoneGoalTask.stages(self.order, milestone)) do
    if(state[stage.key] ~= "done") then
      waits = waits or (stage.proof ~= nil and state[stage.key] == "suspended");
      for j, name in ipairs(stage.build) do names[#names + 1] = name; end
    end
  end
  return waits and names or nil;
end

-- With no stage to run: the upkeep, and the research with it, at most every SUPPLY_REST ticks once it had
-- nothing to give (a look at it cost 40 ms, twice a pass, and the pass ran every REST or every tick,
-- 2026-12-11). The tasks, {} or nil as MilestoneGoalTask.work; self.looked_at: when the whole was last asked.
function MilestoneGoalTask:meanwhile(player, milestone)
  if(game.tick < (self.supply_at or 0)) then
    return MilestoneGoalTask.upkeep(player);
  end
  local tasks = MilestoneGoalTask.work(player, {}, {}, MilestoneGoalTask.research_until(milestone, self.order),
    self:unproven_ahead(milestone));
  self.looked_at = game.tick;
  if(not (tasks and #tasks > 0)) then
    self.supply_at = game.tick + MilestoneGoalTask.SUPPLY_REST;
  end
  return tasks;
end
