require 'util'
require 'util/inventories'
require 'controllers/rules/rule'
require 'controllers/rules/refuel'
require 'controllers/rules/stash_surplus'

-- Takes the coal of the nearest coal blueprint whose output is half
-- full. Applies while a blueprint of ours makes coal.
EmptyCoal = Rule:new{name="empty_coal", kind="upkeep",
  does="takes the coal of a coal blueprint whose output is half full"};

function EmptyCoal.when(player) return Rule.stands(player, Refuel.FUEL); end

-- Tasks that empty `blueprint`'s output of the fuel once it is half full, or nil.
local function empty_fuel(player, blueprint)
  for i, output in ipairs(blueprint.outputs) do
    local half = prototypes.item[output.type].stack_size / 2;
    for j, found in ipairs(output.type == Refuel.FUEL and blueprint:outputsForProduct(output.type) or {}) do
      -- no further coal once the inventory is nearly full: it stays in the
      -- blueprint, and the bot goes on with the order
      local room = Inventories.spare_room(player, output.type, Pickup.FREE_SLOTS);
      -- nor beyond what it carries: StashSurplus would only put it away again
      if(not ((storage.rules_off or {})[player.index] or {}).stash_surplus) then
        room = math.min(room, StashSurplus.carried(output.type) - Inventories.total_craftable_count(player, output.type));
      end
      if(found.available >= half and room > 0) then
        local qty = Inventories.total_craftable_count(player, output.type) + math.min(found.available, room);
        return {CollectBlueprintOutputTask:new{blueprint=blueprint, type=output.type, qty=qty}};
      end
    end
  end
  return nil;
end

function EmptyCoal:run(context)
  local player = context.player;
  local best, best_distance;
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    local tasks = empty_fuel(player, blueprint);
    local entity = blueprint:entity(1);
    if(tasks and entity) then
      local distance = util.distance(player.position, entity.position);
      if(not best_distance or distance < best_distance) then
        best, best_distance = tasks, distance;
      end
    end
  end
  return best;
end
