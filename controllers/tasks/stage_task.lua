require 'task'
require 'util/logger'
require 'controllers/milestone'
require 'controllers/condition'
require 'util/estimate'

local log = Logger.makeLogger("StageTask");

--[[
  StageTask: one stage of the plan (a numbered stage of STAGES.md, or one of
  the mod's own), carried out by building its blueprints (a build stage) or by
  researching its technologies (a research stage, "R25"). It starts once its `needs` hold, whatever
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
   - build: the names of the stage's blueprints (blueprints/orders.lua), maybe none
   - research: the technologies a research stage researches (prerequisites
     come by themselves), or nil
   - needs: a Condition, what has to hold before the stage starts, or nil
   - expected_end: the game tick the stage should be through by, worked out
     when it starts from what it builds and researches (StageTask:estimate);
     nil for a stage with no work of a known length. Not used yet
   - ahead: the names of the blueprints of the stages after it: a research
     waits for a science blueprint among them (MilestoneGoalTask.step)
   - before: the names of the blueprints of it and the stages before it: what
     should stand once it is through (StageTask:expected)
   - taken: {index = true} the blueprints started
]]
StageTask = Task:new();
-- asks the upkeep rules itself each time it is on top (Preempt, JamTimeout)
StageTask.decides_upkeep = true;

function StageTask:toString()
  return "StageTask - " .. (self.id or "own");
end

-- Whether every blueprint is started (or given up on) and the research done.
function StageTask:through (args)
  if(self.finished) then
    return true;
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
  if(not (self.checked or self.background)) then
    self.checked = true;
    self:check(args.player);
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
  for i, name in ipairs(self.before or {}) do
    if(not MilestoneGoalTask.given_up(player, name)) then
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
  log("Stage " .. (self.id or "own") .. " through at " .. minutes(game.tick) .. " min" ..
    (self.expected_end and (", expected " .. minutes(self.expected_end)) or "") .. ": " .. self:describe(player) ..
    (#lacking > 0 and (" - short: " .. table.concat(lacking, ", ")) or ""), #lacking > 0 and "WARN" or "INFO");
  if(#lacking > 0 and not storage.ore_depleted) then
    storage.ore_depleted = game.tick - RebuildDepleted.levels.settle;
  end
  return lacking;
end

-- Whether the stage can start: its needs hold. `through` is {stage id = true}.
function StageTask:ready(player, through)
  return Condition.holds(player, self.needs, through);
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

function StageTask:tick (args)
  local player = args.player;
  self.taken = self.taken or {};
  if(not self.started) then
    self.started = game.tick;
    local seconds = self:estimate(player);
    if(seconds > 0) then
      self.expected_end = self.started + math.floor(seconds * 60);
    end
  end
  local tasks = MilestoneGoalTask.work(player, self.build, self.taken, self.research or {}, self.ahead);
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
      log("Stage " .. (self.id or "own") .. " from " .. string.format("%.1f", self.started / 3600) .. " min" .. (self.expected_end and (", expected " .. string.format("%.1f", self.expected_end / 3600) .. " min") or "") .. ": " ..
        table.concat(self.build, ", ") ..
        (self.research and ("research " .. table.concat(self.research, ", ")) or ""), "INFO");
    end
    args.machine:pushStart(tasks);
  end
end
