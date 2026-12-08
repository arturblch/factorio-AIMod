require 'task'
require 'util/logger'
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
  BuildBlueprintTask. Made by: the rebuild_depleted rule, and StageTask for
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

function RebuildBlueprintTask:tick(args)
  local player = args.player;
  if(self.rebuilt) then
    self.done = true; -- back on top: the new one is through
    return;
  end
  local first;
  for i, building in ipairs(self.blueprint.buildings) do
    first = first or self.blueprint:entity(i);
  end
  if(first and not player.can_reach_entity(first)) then
    args.machine:pushSingle(MoveToPointTask.next_to(first));
    return;
  end
  for i, building in ipairs(self.blueprint.buildings) do
    local entity = self.blueprint:entity(i);
    if(entity) then
      player.mine_entity(entity, true); -- back into the inventory, what it held too
    end
  end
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
