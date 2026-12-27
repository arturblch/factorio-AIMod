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
-- an output whose building stands further off is out of reach (10 tiles; a building is 9 across at most)
local NEAR = 20;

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

-- Whether an output of `blueprint` may be in reach from `at`. Kept for each blueprint, as buildings don't move: where
-- its first output stands and how far from that one another may be in reach. What piles up in a line's furnaces
-- (`stock`) counts too: `outputsForProduct` gives it with the rest.
local around = setmetatable({}, {__mode="k"});
local function near(at, blueprint)
  local place = around[blueprint];
  if(not place) then
    local first = blueprint.outputs[1];
    local entity = first and blueprint:entity(first.building);
    if(not entity) then
      return first ~= nil;
    end
    local from, far = blueprint.buildings[first.building].position, 0;
    for i, list in ipairs({blueprint.outputs, blueprint.stock or {}}) do
      for j, output in ipairs(list) do
        far = math.max(far, util.distance(from, blueprint.buildings[output.building].position));
      end
    end
    place = {x=entity.position.x, y=entity.position.y, distance=NEAR + far};
    around[blueprint] = place;
  end
  local dx, dy = place.x - at.x, place.y - at.y;
  return dx * dx + dy * dy <= place.distance ^ 2;
end

-- Takes into the inventory what the outputs of the player's blueprints within
-- reach hold, up to Pickup.room of each item. Returns {item = count} taken.
function Pickup.sweep(player)
  local taken = {};
  local manager = storage.resource_managers and storage.resource_managers[player.index];
  if(not manager or not player.character or not Rules.on(player, "pickup")) then
    return taken;
  end
  local at = player.position;
  for i, source in ipairs(manager.sources or {}) do
    local blueprint = source.blueprint;
    if(blueprint and near(at, blueprint)) then
      local seen, stands = {}, nil;
      for j, output in ipairs(blueprint.outputs) do
        if(not seen[output.type]) then
          seen[output.type] = true;
          for k, found in ipairs(blueprint:outputsForProduct(output.type)) do
            if(found.available > 0 and player.can_reach_entity(found.entity)) then
              -- (asked only once there is something to take: it looks at every building)
              if(stands == nil) then stands = source:is_valid(); end
              local count = stands and math.min(found.available, Pickup.room(player, output.type)) or 0;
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
