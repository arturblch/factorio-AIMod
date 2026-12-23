require 'resource_source';

require 'util/inventories'
require 'controllers/tasks/collect_blueprint_output_task'
--[[
  BlueprintResourceSource
  Provides the interface between a blueprint (piece of a factory) and the resource
  manager
   - blueprint: Blueprint; the blueprint that this resource source represents
]]
BlueprintResourceSource = ResourceSource:new();

function BlueprintResourceSource:compute_types()
  --for each output (and stock) of self.blueprint, add the type
  local products = {};
  for i, output in ipairs(self.blueprint.outputs) do
    products[#products + 1] = {type=output.type}
  end
  for i, output in ipairs(self.blueprint.stock or {}) do
    products[#products + 1] = {type=output.type}
  end
  self.types = products;
end

-- Whether all it has of `type` is what piles up in its furnaces (Blueprint.stock).
function BlueprintResourceSource:only_stock(type)
  return self.blueprint:onlyStock(type);
end

function BlueprintResourceSource:is_valid()
  return self.blueprint:isOperational();
end

function BlueprintResourceSource:has_output(type)
  return self.blueprint:hasOutputAvailable(type);
end

-- Whether another blueprint of the player's holds some `type` ready.
local function ready_elsewhere(self, player, type)
  local manager = storage.resource_managers and storage.resource_managers[player.index];
  for i, source in ipairs(manager and manager.sources or {}) do
    if(source ~= self and source.blueprint and source:is_valid() and source:provides_type(type) and source:has_output(type)) then
      return true;
    end
  end
  return false;
end

-- {type=type, qty=# wanted in inventory, player=player, machine=GoalMachine}
-- Tops up fuel, waits for the product if there isn't enough yet and picks it
-- up. GatherResourceTask repeats this until the inventory holds enough.
-- With some ready here and some in another blueprint, it only takes what is
-- here: the gather goes there for the rest rather than wait here (plan
-- 4.11: plates left in the furnaces). With none anywhere else it waits as
-- before, doing the work of the tasks below meanwhile (WaitForOutputTask).
-- `ready_only`: take what is here and never wait, the rest is hand-crafted
-- (the take_automated rule). A line's furnaces (only_stock) are never waited
-- on: their plates go on down the belt once it moves.
function BlueprintResourceSource:gather(opts)
  local wanted = opts.qty - Inventories.total_craftable_count(opts.player, opts.type);
  local tasks;
  if(opts.ready_only or self:only_stock(opts.type) or (self.blueprint:outputCount(opts.type) > 0 and ready_elsewhere(self, opts.player, opts.type))) then
    tasks = self.blueprint:fuelTasks();
  else
    tasks = self.blueprint:generateTasksForOutput(opts.type, wanted, opts.qty);
  end
  tasks[#tasks + 1] = CollectBlueprintOutputTask:new{blueprint=self.blueprint, type=opts.type, qty=opts.qty};
  opts.machine:pushStart(tasks);
end
