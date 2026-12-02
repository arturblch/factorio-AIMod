require 'task'
require 'util/logger'
require 'controllers/milestone'
require 'controllers/condition'
require 'util/estimate'

local log = Logger.makeLogger("StageTask");

--[[
  StageTask: one stage of the plan (a numbered stage of STAGES.md, or one of
  the mod's own), carried out by building its blueprints (a build stage) or by
  researching its technologies (a research stage, "R25") or queueing a
  hand-craft (a hand stage, "R17"). It starts once its `needs` hold, whatever
  its action is (Condition). Done once every
  blueprint of the stage is started, and the building tasks it pushed are
  through, or the blueprint was given up on, and its research is done: then
  what the stage makes stands, as far as the mod can make it (`result`, told in
  the log).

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
   - craft: {recipe=, qty=} for a hand stage: queued, not waited for (HandCraft)
   - needs: a Condition, what has to hold before the stage starts, or nil
   - crafted: the craft is queued
   - expected_end: the game tick the stage should be through by, worked out
     when it starts from what it crafts and researches (StageTask:estimate);
     nil for a stage with no work of a known length. Not used yet
   - ahead: the names of the blueprints of the stages after it: a research
     waits for a science blueprint among them (MilestoneGoalTask.step)
   - result: {key = count} the buildings that stand once it and the stages
     before it are done (Milestone.counts)
   - taken: {index = true} the blueprints started
]]
StageTask = Task:new();

function StageTask:toString()
  return "StageTask - " .. (self.id or "own");
end

function StageTask:achieved (args)
  if(self.finished) then
    return true;
  end
  local taken = self.taken or {};
  for i, name in ipairs(self.build) do
    if(not (taken[i] or MilestoneGoalTask.given_up(args.player, name))) then
      return false;
    end
  end
  if(self.craft and not self.crafted) then
    return false;
  end
  -- research left: those a trigger unlocks and those given up on don't count
  return MilestoneGoalTask.next_research(args.player, self.research or {}) == nil;
end

-- The result as "iron 3/3 coal 4/4": what stands against what the stage and
-- the ones before it make.
function StageTask:describe(player)
  local standing = Milestone.standing(player);
  local parts = {};
  for i, key in ipairs(Milestone.KEYS) do
    if(self.result and self.result[key]) then
      parts[#parts + 1] = key .. " " .. math.floor(standing[key]) .. "/" .. self.result[key];
    end
  end
  return table.concat(parts, " ");
end

-- Whether the stage can start: its needs hold. `through` is {stage id = true}.
function StageTask:ready(player, through)
  return Condition.holds(player, self.needs, through);
end

-- Seconds the stage's work of a known length takes: hand-crafting what it
-- builds and queues, the research with the labs that stand (Estimate). The
-- time spent getting ore, walking and smelting is not in it.
function StageTask:estimate(player)
  local force = player.force;
  local seconds = 0;
  for i, name in ipairs(self.build) do
    seconds = seconds + Estimate.build(force, BlueprintLibrary.get(name));
  end
  if(self.craft) then
    seconds = seconds + Estimate.craft(force, self.craft.recipe, self.craft.qty);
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
  local tasks = MilestoneGoalTask.work(player, self.build, self.taken, self.research or {}, self.ahead, self);
  if(not tasks) then
    -- nothing to do that the rules allow (research switched off, say)
    self.finished = true;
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
