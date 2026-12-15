require 'controllers/rules/rule'
require 'util/logger'

local log = Logger.makeLogger("BuildNext");

-- Builds the first blueprint of the order not started whose buildings
-- can be had.
BuildNext = Rule:new{name="build_next", kind="step",
  does="builds the first blueprint of the order not started whose buildings can be had"};

function BuildNext:run(context)
  local index = MilestoneGoalTask.next(context.order, context.taken, context.usable);
  if(not index) then
    return nil;
  end
  context.taken[index] = true;
  local blueprint = BlueprintLibrary.get(context.order[index]);
  log("Building " .. blueprint.name .. ", " .. index .. " of " .. #context.order .. " of the build order", "INFO");
  -- (one of a stage's `fill`: finding no place for it is no failure)
  -- (its cell in the plan of the base, if it has one: Floorplan)
  return {BuildBlueprintTask:new{blueprint=blueprint, slot=context.slots and context.slots[index] or nil,
    optional=context.optional_from and index >= context.optional_from or nil}};
end
