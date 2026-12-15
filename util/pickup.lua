--[[
  Pickup: what the bot's blueprints have made and the character can reach goes
  into its inventory on the way, so that the next craft or building finds it
  on hand instead of sending the bot back to the furnaces for a few plates (a
  gather takes only what it lacks).

  It costs no walking: AIMod.tick_bot looks every EVERY ticks, and
  CollectBlueprintOutputTask looks once it has what it came for. Of each item the
  inventory keeps no more than STACKS stacks, and FREE_SLOTS slots stay empty,
  so the bot doesn't end up making room (MakeRoomTask) for plates it took on
  the way.
]]
require 'controllers/rules'

Pickup = {};

Pickup.EVERY = 10;      -- ticks between looks around
Pickup.STACKS = 2;      -- of each item, at most, in the inventory
Pickup.FREE_SLOTS = 10; -- empty slots left alone
-- blueprints whose first building is further away are skipped without a look
-- at their outputs (a blueprint is a few tiles across, the reach 10 tiles)
local NEAR = 40;

-- How many more of `item` the inventory takes on the way.
function Pickup.room(player, item)
  local inventory = player.get_main_inventory();
  if(not inventory) then
    return 0;
  end
  local stack = prototypes.item[item].stack_size;
  local have = inventory.get_item_count(item);
  local partial = (stack - have % stack) % stack; -- what fits on the last stack
  local free = math.max(inventory.count_empty_stacks() - Pickup.FREE_SLOTS, 0);
  return math.max(0, math.min(Pickup.STACKS * stack - have, partial + free * stack));
end

local function near(player, blueprint)
  local entity = blueprint:entity(1);
  if(not entity) then
    return true;
  end
  local dx, dy = entity.position.x - player.position.x, entity.position.y - player.position.y;
  return dx * dx + dy * dy <= NEAR * NEAR;
end

-- Takes into the inventory what the outputs of the player's blueprints within
-- reach hold, up to Pickup.room of each item. Returns {item = count} taken.
function Pickup.sweep(player)
  local taken = {};
  local manager = storage.resource_managers and storage.resource_managers[player.index];
  if(not manager or not player.character or not Rules.on(player, "pickup")) then
    return taken;
  end
  for i, source in ipairs(manager.sources or {}) do
    local blueprint = source.blueprint;
    -- (near first: whether it stands asks every building of it, and this is asked
    -- every few ticks of every blueprint)
    if(blueprint and near(player, blueprint) and source:is_valid()) then
      local seen = {};
      for j, output in ipairs(blueprint.outputs) do
        if(not seen[output.type]) then
          seen[output.type] = true;
          for k, found in ipairs(blueprint:outputsForProduct(output.type)) do
            if(found.available > 0 and player.can_reach_entity(found.entity)) then
              local count = math.min(found.available, Pickup.room(player, output.type));
              local inserted = count > 0 and player.insert{name=output.type, count=count} or 0;
              if(inserted > 0) then
                found.inventory.remove{name=output.type, count=inserted};
                taken[output.type] = (taken[output.type] or 0) + inserted;
              end
            end
          end
        end
      end
    end
  end
  return taken;
end

function Pickup.tick(player)
  if(game.tick % Pickup.EVERY == 0) then
    Pickup.sweep(player);
  end
end

return Pickup;
