require 'util'
require 'util/inventories'
require 'controllers/rules/rule'
require 'controllers/rules/refuel'

-- Takes the coal of the nearest coal production block whose output is half
-- full. Applies while a production block of ours makes coal.
EmptyCoal = Rule:new{name="empty_coal", kind="upkeep",
  does="takes the coal of a coal production block whose output is half full"};

function EmptyCoal.when(player) return Rule.stands(player, Refuel.FUEL); end

-- Tasks that empty `production_block`'s output of the fuel once it is half full, or nil.
local function empty_fuel(player, production_block)
  for i, output in ipairs(production_block.outputs) do
    local half = prototypes.item[output.type].stack_size / 2;
    for j, found in ipairs(output.type == Refuel.FUEL and production_block:outputsForProduct(output.type) or {}) do
      -- no further coal once the inventory is nearly full: it stays in the
      -- production block, and the bot goes on with the order
      local room = Inventories.spare_room(player, output.type, Pickup.FREE_SLOTS);
      if(found.available >= half and room > 0) then
        local qty = Inventories.total_craftable_count(player, output.type) + math.min(found.available, room);
        return {CollectProductionBlockOutputTask:new{production_block=production_block, type=output.type, qty=qty}};
      end
    end
  end
  return nil;
end

function EmptyCoal:run(context)
  local player = context.player;
  local best, best_distance;
  for i, production_block in ipairs(Rule.production_blocks(player)) do
    local tasks = empty_fuel(player, production_block);
    local entity = production_block:entity(1);
    if(tasks and entity) then
      local distance = util.distance(player.position, entity.position);
      if(not best_distance or distance < best_distance) then
        best, best_distance = tasks, distance;
      end
    end
  end
  return best;
end
