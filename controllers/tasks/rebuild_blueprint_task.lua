require 'task'
require 'util/logger'
require 'util/unreachable'
require 'controllers/tasks/moveToPointTask'
require 'controllers/tasks/build_blueprint_task'
require 'controllers/blueprints/library'

local log = Logger.makeLogger("RebuildBlueprintTask");

--[[
  RebuildBlueprintTask: a blueprint of ours whose drill ran out of ore is
  taken down (its buildings back into the inventory, with what they held) and
  built anew where the ore is (BuildBlueprintTask finds the spot), so that what
  the stages built keeps producing.

  Responsible for: taking the old one down and handing the new one to
  BuildBlueprintTask. One it can't walk to is left alone for a while
  (left_alone), not asked for again at once. Made by: the rebuild_depleted rule, and StageTask for
  the blueprints its stage takes down.
   - blueprint: Blueprint; the placed blueprint to move
   - for_good: boolean; (Optional) take it down only: nothing is built anew
]]
RebuildBlueprintTask = Task:new()

function RebuildBlueprintTask:achieved(args)
  return self.done == true;
end

function RebuildBlueprintTask:toString()
  return "RebuildBlueprintTask - " .. self.blueprint.name;
end

-- walks tried before a blueprint is given up on
local MAX_WALKS = 5;

-- Whether it was given up on as out of the way a moment ago: StageTask and the
-- rebuild_depleted rule pass it by.
function RebuildBlueprintTask.left_alone(blueprint)
  return blueprint.unreached ~= nil and game.tick - blueprint.unreached < Unreachable.BUILDING_TICKS;
end

-- Whether it can be taken down from where the character stands (the reach of
-- any of its buildings): else walks to one not given up on (MoveToPointTask
-- marks it), or, with none left, leaves the blueprint alone. Taken down for
-- good, its ground is wanted now: only walks of this task count as given up.
-- (Seed 4, 2026-12-19: marked from 70 tiles off, where the bot was stuck, a
-- burner drill was not walked to 12 seconds later from beside it, and the
-- drill pair of R44 could not be built over it: oil not reached.)
function RebuildBlueprintTask:approach(args)
  self.since = self.since or game.tick;
  local age = self.for_good and math.min(game.tick - self.since, Unreachable.BUILDING_TICKS) or Unreachable.BUILDING_TICKS;
  local standing, target;
  for i, building in ipairs(self.blueprint.buildings) do
    local entity = self.blueprint:entity(i);
    if(entity) then
      if(args.player.can_reach_entity(entity)) then return true; end
      standing = true;
      if(not target and not Unreachable.is(entity, age)) then target = entity; end
    end
  end
  if(not standing) then return true; end
  self.walks = (self.walks or 0) + 1;
  if(target and self.walks <= MAX_WALKS) then
    args.machine:pushSingle(MoveToPointTask.next_to(target));
  else
    log("Can't get to " .. self.blueprint.name .. " to take it down, leaving it for now", "WARN");
    self.blueprint.unreached = game.tick;
    self.done = true;
  end
  return false;
end

function RebuildBlueprintTask:tick(args)
  local player = args.player;
  if(self.rebuilt) then
    self.done = true; -- back on top: the new one is through
    return;
  end
  if(not self:approach(args)) then return; end
  for i, building in ipairs(self.blueprint.buildings) do
    local entity = self.blueprint:entity(i);
    if(entity) then
      player.mine_entity(entity, true); -- back into the inventory, what it held too
    end
  end
  WirePoles.changed(); -- (its poles with it)
  local manager = storage.resource_managers[player.index];
  for i, source in ipairs(manager.sources) do
    if(source.blueprint == self.blueprint) then
      manager:unregister_source(source);
      break;
    end
  end
  if(self.for_good) then
    log("Took " .. self.blueprint.name .. " down", "INFO");
    self.done = true;
    return;
  end
  log("Out of ore: took " .. self.blueprint.name .. " down, building it anew", "INFO");
  self.rebuilt = true;
  args.machine:pushSingle(BuildBlueprintTask:new{blueprint=BlueprintLibrary.get(self.blueprint.name),
    -- no ore left to move to is no failure: what is left the plan of the base
    -- (Floorplan) may hold for the electric drills that come after
    optional=true});
end
