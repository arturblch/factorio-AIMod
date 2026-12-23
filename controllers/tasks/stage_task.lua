require 'task'
require 'util/logger'
require 'controllers/milestone'
require 'controllers/condition'
require 'util/estimate'
require 'controllers/tasks/rebuild_blueprint_task'

local log = Logger.makeLogger("StageTask");

--[[
  StageTask: one stage of the plan (a numbered stage of STAGES.md, or one of
  the mod's own), carried out by building its blueprints (a build stage) or by
  researching its technologies (a research stage, "R22"). It starts once its `conditions` hold, whatever
  its action is (Condition). Done once every
  blueprint of the stage is started, and the building tasks it pushed are
  through, or the blueprint was given up on, and its research is done: then
  what the stage makes should stand, as far as the mod can make it. That is
  checked then (StageTask:check): what stands against what should, and the
  time against `expected_end`, told in the log. What is short because ore ran
  out is repaired (the rebuild_depleted rule is asked to look now); what is
  short for another reason is only told.

  Responsible for: the blueprints and research of its stage, nothing before or
  after it. As long as it is on top it asks what MilestoneGoalTask asks each
  time (upkeep, then the research and building steps,
  MilestoneGoalTask.work), but builds only its own blueprints and researches
  only its own technologies.
  Made by: MilestoneGoalTask, one at a time, in the order of the plan's chain.
  Makes, through the rules: BuildBlueprintTask, ResearchTask, and the upkeep
  rules' tasks.

   - id: string; the stage ("R03"), or nil for one of the mod's own
   - key: the stage's key (MilestoneGoalTask.stages): its id, or "<milestone>/<place>"
   - build: the names of the stage's blueprints (blueprints/orders.lua), maybe none
   - slots: the planned cell of each entry of `build` (Floorplan: "<key>#<n>", a fill
            pair's "<key>#f<pair>.<n>"; nil for a power row `fill` adds)
   - remove: names of blueprints whose placed ones are all taken down first
             (the burner drills before the electric ones take their ground), or nil
   - fill: names of blueprints built over and over, in turn, after `build`: as
           many as there is room for (a drill column, then the furnaces it
           feeds), a power row first when they would draw more than the engines
           make. The stage is through once one of them finds no place. They are
           added to `build` one at a time (`build` is the task's own copy), at most
           `fill_max` rounds when the order says so
   - expedition: {items = {name = count}, needed = fluid or nil} or nil: the stage is carried out in one trip
     (controllers/expedition.lua): it first gathers the stock of its entries not started and `items`, and while the
     character is far from the base the upkeep of the base waits. With `needed` only as many of its wells are built
     as what stands takes of that fluid
   - research: the technologies a research stage researches (prerequisites
     come by themselves), or nil
   - conditions: a Condition, what has to hold before the stage starts, or nil
                 (not `needs`: that is the Task method)
   - proof: {item = count} or nil: with its first blueprint built the stage sets itself aside (`yielded`) until so much
     is made (Condition's `made`): the next copy waits for the first to work, other stages go meanwhile
   - optional_from: the index of `build` from which on finding no place is no
     failure: those `fill` adds, or all of an `optional` stage; or nil
   - expected_end: the game tick the stage should be through by, worked out
     when it starts from what it builds and researches (StageTask:estimate);
     nil for a stage with no work of a known length. Not used yet
   - ahead: the names of the blueprints of the stages after it: a research
     waits for a science blueprint among them (MilestoneGoalTask.step)
   - before: the names of the blueprints of it and the stages before it: what
     should stand once it is through (StageTask:expected)
   - taken: {index = true} the blueprints started
   - yields_to: stages after it with a start time, {{id=, at= (game minute),
     needs=}}: once one is due it sets itself aside (`yielded`) between two of
     its steps, and MilestoneGoalTask pushes it again later
   - through_stages: {stage key = true} the stages done, for those `needs`
]]
StageTask = Task:new();
-- asks the upkeep rules itself each time it is on top (Preempt, JamTimeout)
StageTask.decides_upkeep = true;

function StageTask:toString()
  return "StageTask - " .. (self.id or self.key or "own");
end

-- The power row built before a round of `fill` the engines can't carry.
StageTask.POWER_ROW = "SteamPowerRow8";

-- Whether the entry `name` of a `fill` found no place (BuildBlueprintTask,
-- an optional one).
local function full(player, name)
  return ((storage.fill_full or {})[player.index] or {})[name] == true;
end

-- Whether what stands and one more of each blueprint of `names` would draw
-- more than the engines standing make.
function StageTask.short_of_power(player, names)
  local supply, usage = 0, 0;
  for i, entity in pairs(player.surface.find_entities_filtered{force=player.force}) do
    local prototype = entity.prototype;
    if(entity.type == "generator") then
      supply = supply + prototype.get_max_power_output();
    elseif(prototype.electric_energy_source_prototype) then
      usage = usage + (prototype.get_max_energy_usage() or 0);
    end
  end
  for i, name in ipairs(names) do
    for j, building in ipairs(BlueprintLibrary.get(name).buildings) do
      local prototype = prototypes.entity[building.type];
      if(prototype.electric_energy_source_prototype and prototype.type ~= "generator") then
        usage = usage + (prototype.get_max_energy_usage() or 0);
      end
    end
  end
  return usage > supply;
end

-- With the blueprints of `build` started, adds the next one of `fill`; with no
-- room left, marks the stage filled.
function StageTask:extend(player)
  if(not self.fill or self.filled) then
    return;
  end
  for i, name in ipairs(self.build) do
    if(not (self.taken[i] or MilestoneGoalTask.given_up(player, name))) then
      return;
    end
  end
  -- (a power row that found no place once is looked for again by the next stage: water was searched from
  -- where the character stood then, and without the row the stage builds nothing, 2026-12-11)
  if(not self.round and storage.fill_full and storage.fill_full[player.index]) then
    storage.fill_full[player.index][StageTask.POWER_ROW] = nil;
  end
  self.round = self.round or 0;
  for i, name in ipairs(self.fill) do
    if(full(player, name)) then
      self.filled = true;
      return;
    end
  end
  if(self.round % #self.fill == 0 and StageTask.short_of_power(player, self.fill)) then
    if(full(player, StageTask.POWER_ROW)) then
      self.filled = true;
    else
      self.build[#self.build + 1] = StageTask.POWER_ROW;
    end
    return;
  end
  if(self.fill_max and self.round >= self.fill_max * #self.fill) then
    self.filled = true;
    return;
  end
  local n = self.round % #self.fill + 1;
  self.build[#self.build + 1] = self.fill[n];
  self.slots = self.slots or {};
  self.slots[#self.build] = (self.key or '') .. '#f' .. (math.floor(self.round / #self.fill) + 1) .. '.' .. n;
  self.round = self.round + 1;
end

-- The first placed blueprint of ours the stage takes down, or nil; one that
-- can't be walked to is passed by (RebuildBlueprintTask.left_alone).
function StageTask:to_remove(player)
  for i, name in ipairs(self.remove or {}) do
    for j, blueprint in ipairs(Rule.blueprints(player)) do
      if(blueprint.name == name and not RebuildBlueprintTask.left_alone(blueprint)) then
        return blueprint;
      end
    end
  end
  return nil;
end

-- Whether every blueprint is started (or given up on) and the research done.
function StageTask:through (args)
  if(self.finished) then
    return true;
  end
  if((self.fill and not self.filled) or self:to_remove(args.player)) then
    return false;
  end
  local taken = self.taken or {};
  for i, name in ipairs(self.build) do
    if(not (taken[i] or MilestoneGoalTask.given_up(args.player, name))) then
      return false;
    end
  end
  -- research left: those a trigger unlocks and those given up on don't count
  return MilestoneGoalTask.next_research(args.player, self.research or {}) == nil;
end

function StageTask:achieved (args)
  if(not self:through(args)) then
    return false;
  end
  if(self.expedition) then Expedition.set(args.player, nil); end
  if(not (self.checked or self.background or self.yielded)) then
    self.checked = true;
    self:check(args.player);
    Floorplan.release_unbuilt(args.player, self.key);
  end
  return true;
end

-- What should stand once the stage is through: the buildings of the blueprints
-- of it and the stages before it, those given up on left out
-- ({key = count}, Milestone.counts). A science blueprint with one lab may have
-- been built on a lab of ours (BuildBlueprintTask:findAtOurLab): its lab is
-- not counted, so that at least that many stand.
function StageTask:expected(player)
  local names, shared = {}, 0;
  local gone = {}; -- (taken down to make room: replace_burners)
  for i, name in ipairs(storage.replaced and storage.replaced[player.index] or {}) do gone[name] = (gone[name] or 0) + 1; end
  for i, name in ipairs(self.before or {}) do
    if((gone[name] or 0) > 0) then
      gone[name] = gone[name] - 1;
    elseif(not MilestoneGoalTask.given_up(player, name)) then
      names[#names + 1] = name;
      local blueprint = BlueprintLibrary.get(name);
      local labs = 0;
      for j, building in ipairs(blueprint.packs and blueprint.buildings or {}) do
        if(prototypes.entity[building.type].type == "lab") then labs = labs + 1; end
      end
      if(labs == 1) then shared = shared + 1; end
    end
  end
  local counts = Milestone.counts(names);
  counts.labs = counts.labs - shared;
  return counts;
end

-- The result as "iron 3/3 coal 4/4": what stands against what should.
function StageTask:describe(player)
  local standing, expected = Milestone.standing(player), self:expected(player);
  local parts = {};
  for i, key in ipairs(Milestone.KEYS) do
    if(expected[key] > 0) then
      parts[#parts + 1] = key .. " " .. math.floor(standing[key]) .. "/" .. math.floor(expected[key]);
    end
  end
  return table.concat(parts, " ");
end

-- Checks the result of the stage, through now: logs what stands against what
-- should and when it ended against `expected_end`, and has what ran out of
-- ore looked for at once (rebuild_depleted). The parts that are short, as
-- Condition.missing tells them ({} when none).
function StageTask:check(player)
  local lacking = Condition.missing(player, self:expected(player));
  local minutes = function(tick) return string.format("%.1f", tick / 3600); end
  log("Stage " .. (self.id or self.key or "own") .. " through at " .. minutes(game.tick) .. " min" ..
    (self.expected_end and (", expected " .. minutes(self.expected_end)) or "") .. ": " .. self:describe(player) ..
    (#lacking > 0 and (" - short: " .. table.concat(lacking, ", ")) or ""), #lacking > 0 and "WARN" or "INFO");
  for _, row in ipairs(ConnectBelts.budget(player)) do
    if(row.want > math.min(row.make, row.carry) + 1e-9) then log("Belt supply short: " .. ConnectBelts.budget_line(row), "WARN"); end
  end
  if(#lacking > 0 and not storage.ore_depleted) then
    storage.ore_depleted = game.tick - RebuildDepleted.levels.settle;
  end
  return lacking;
end

-- Whether the stage can start: its needs hold. `through` is {stage key = true}.
function StageTask:ready(player, through)
  return Condition.holds(player, self.conditions, through);
end

-- Seconds the stage's work of a known length takes: hand-crafting what it
-- builds, the research with the labs that stand (Estimate). The
-- time spent getting ore, walking and smelting is not in it.
function StageTask:estimate(player)
  local force = player.force;
  local seconds = 0;
  for i, name in ipairs(self.build) do
    seconds = seconds + Estimate.build(force, BlueprintLibrary.get(name));
  end
  if(self.research) then
    seconds = seconds + Estimate.research(force, MilestoneGoalTask.roadmap(force, self.research),
      Milestone.standing(player).labs);
  end
  return seconds;
end

-- Whether the stage has copies left to build and the first has not given its product yet (`proof`).
function StageTask:unproven(player)
  if(not self.proof) then return false; end
  local started, left = false, false;
  for i, name in ipairs(self.build) do
    if((self.taken or {})[i]) then started = true;
    elseif(not MilestoneGoalTask.given_up(player, name)) then left = true; end
  end
  return started and left and not Condition.holds(player, {made=self.proof});
end

-- The first stage of `yields_to` due now, or nil.
function StageTask:due(player)
  for i, stage in ipairs(self.yields_to or {}) do
    if(game.tick >= stage.at * 3600 and Condition.holds(player, stage.needs, self.through_stages)) then
      return stage;
    end
  end
  return nil;
end

function StageTask:tick (args)
  local player = args.player;
  local due = self:due(player);
  if(due) then
    log("Stage " .. (self.id or self.key or "own") .. " set aside at " .. string.format("%.1f", game.tick / 3600) .. " min for " .. (due.id or due.key or "own"), "INFO");
    self.finished, self.yielded = true, true; -- achieved() takes it off the stack
    return;
  end
  self.taken = self.taken or {};
  if(self:unproven(player)) then
    log("Stage " .. (self.id or self.key or "own") .. " set aside at " .. string.format("%.1f", game.tick / 3600) .. " min until its first copy has given its product", "INFO");
    self.finished, self.yielded = true, true;
    return;
  end
  if(self.key) then Floorplan.set_stage(player, self.key); end
  Expedition.set(player, self.expedition and self.key or nil);
  if(not self.started) then
    self.started = game.tick;
    local seconds = self:estimate(player);
    if(seconds > 0) then
      self.expected_end = self.started + math.floor(seconds * 60);
    end
  end
  local old = self:to_remove(player);
  if(old) then
    args.machine:pushSingle(RebuildBlueprintTask:new{blueprint=old, for_good=true});
    return;
  end
  self:extend(player);
  if(self.filled and self:through(args)) then
    return; -- achieved() takes it from here
  end
  if(self.expedition and self.expedition.needed and not self:through(args)) then
    local supply = Expedition.supply(player, self);
    if(supply == "enough") then return; end -- achieved() takes it from here
    if(supply == "wait") then
      -- (no further well while the lines of those standing are laid: connect_pipes, an upkeep rule)
      local tasks = MilestoneGoalTask.upkeep(player);
      if(tasks) then args.machine:pushStart(tasks); end
      return;
    end
  end
  -- (an expedition leaves with its stock: pumpjacks, poles, pipes and plates, gathered at the base)
  local stock = self.expedition and not self:through(args) and Expedition.stock(player, self);
  if(stock) then
    args.machine:pushStart({stock});
    return;
  end
  -- seq [feed]: a build stage passes no research, so nothing is carried to the science machines while it runs
  local tasks = MilestoneGoalTask.work(player, self.build, self.taken, self.research or {}, self.ahead,
    self.optional_from, self.slots);
  if(not tasks) then
    -- nothing to do that the rules allow (research switched off, say)
    self.finished = true;
    return;
  end
  if(#tasks == 0 and self.research and MilestoneGoalTask.research_fed(player, self.research)) then
    self.finished = true; -- the labs have their packs: MilestoneGoalTask keeps the research in the background
    self.background = true; -- not through yet: nothing to check (it may run again if the labs want more)
    return;
  end
  if(#tasks > 0) then
    if(not self.announced) then
      self.announced = true;
      log("Stage " .. (self.id or self.key or "own") .. " from " .. string.format("%.1f", self.started / 3600) .. " min" .. (self.expected_end and (", expected " .. string.format("%.1f", self.expected_end / 3600) .. " min") or "") .. ": " ..
        table.concat(self.build, ", ") ..
        (self.research and ("research " .. table.concat(self.research, ", ")) or ""), "INFO");
    end
    args.machine:pushStart(tasks);
  end
end
