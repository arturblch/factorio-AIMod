require 'controllers/rules/rule'
require 'util/logger'

local log = Logger.makeLogger("BuildNext");

-- Builds the first production block of the order not started whose buildings
-- can be had.
BuildNext = Rule:new{name="build_next", kind="step",
  does="builds the first production block of the order not started whose buildings can be had"};

function BuildNext:run(context)
  local index = BuildOrderTask.next(context.order, context.taken, context.usable);
  if(not index) then
    return nil;
  end
  context.taken[index] = true;
  local production_block = ProductionBlockLibrary.get(context.order[index]);
  log("Building " .. production_block.name .. ", " .. index .. " of " .. #context.order .. " of the build order", "INFO");
  return {BuildProductionBlockTask:new{production_block=production_block}};
end
