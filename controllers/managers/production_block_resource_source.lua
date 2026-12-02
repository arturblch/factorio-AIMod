require 'resource_source';

require 'util/inventories'
require 'controllers/tasks/collect_production_block_output_task'
--[[
  ProductionBlockResourceSource
  Provides the interface between a production block (piece of a factory) and the resource
  manager
   - production block: Production block; the production block that this resource source represents
]]
ProductionBlockResourceSource = ResourceSource:new();

function ProductionBlockResourceSource:compute_types()
  --for each output of self.production block, add the type
  local products = {};
  for i, output in ipairs(self.production_block.outputs) do
    products[#products + 1] = {type=output.type}
  end
  self.types = products;
end

function ProductionBlockResourceSource:is_valid()
  return self.production_block:isOperational();
end

function ProductionBlockResourceSource:has_output(type)
  return self.production_block:hasOutputAvailable(type);
end

-- Whether another production block of the player's holds some `type` ready.
local function ready_elsewhere(self, player, type)
  local manager = storage.resource_managers and storage.resource_managers[player.index];
  for i, source in ipairs(manager and manager.sources or {}) do
    if(source ~= self and source.production_block and source:is_valid() and source:provides_type(type) and source:has_output(type)) then
      return true;
    end
  end
  return false;
end

-- {type=type, qty=# wanted in inventory, player=player, machine=GoalMachine}
-- Tops up fuel, waits for the product if there isn't enough yet and picks it
-- up. GatherResourceTask repeats this until the inventory holds enough.
-- With some ready here and some in another production block, it only takes what is
-- here: the gather goes there for the rest rather than wait here (plan
-- 4.11: plates left in the furnaces). With none anywhere else it waits as
-- before, doing the work of the tasks below meanwhile (WaitForOutputTask).
function ProductionBlockResourceSource:gather(opts)
  local wanted = opts.qty - Inventories.total_craftable_count(opts.player, opts.type);
  local tasks;
  if(self.production_block:outputCount(opts.type) > 0 and ready_elsewhere(self, opts.player, opts.type)) then
    tasks = self.production_block:fuelTasks();
  else
    tasks = self.production_block:generateTasksForOutput(opts.type, wanted, opts.qty);
  end
  tasks[#tasks + 1] = CollectProductionBlockOutputTask:new{production_block=self.production_block, type=opts.type, qty=opts.qty};
  opts.machine:pushStart(tasks);
end
