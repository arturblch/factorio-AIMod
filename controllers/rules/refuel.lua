require 'util'
require 'util/inventories'
require 'controllers/rules/rule'
-- (the tasks they hand out are loaded by BuildOrderTask: requiring them here would be circular)

--[[
  Refuel: once a burner is low, a round tops up every low one, the coal
  fetched first. A round is due below `low`; every burner below `below` gets up
  to `amount` (a burner drill burns 2.25 coal a minute). Unless the inventory
  holds that much already, the bot first takes all the coal waiting in our
  production blocks (nearest first), gathers what is still missing, then goes
  from burner to burner, always to the nearest one left. The rest of the coal
  stays in the inventory for the next round, which then needs no trip to the
  coal at all. Applies while a burner stands.
]]
Refuel = Rule:new{name="refuel", kind="upkeep",
  does="once a burner is low, a round tops up every low one, the coal fetched first",
  levels={low=5, below=10, amount=20}};
Refuel.FUEL = "coal";

function Refuel.when(player) return Rule.burners(player); end

-- The refuel round as tasks, or nil while every burner the bot fuels has the
-- level's `low` or more (the levels of this rule, or of RefuelLittleByHand
-- when our own coal doesn't cover those).
function Refuel:run(context)
  local player = context.player;
  local fuel = Refuel.FUEL;
  local burners, supply = {}, Inventories.total_craftable_count(player, fuel);
  for i, production_block in ipairs(Rule.production_blocks(player)) do
    supply = supply + production_block:outputCount(fuel);
    for j, input in ipairs(production_block.inputs) do
      local entity = production_block:entity(input.building);
      local inventory = entity and input.slot == "fuel" and input.type == fuel and input.ongoing ~= false and
        entity.get_fuel_inventory();
      if(inventory) then
        burners[#burners + 1] = {building=production_block.buildings[input.building], position=entity.position,
          count=inventory.get_item_count(fuel)};
      end
    end
  end
  -- full amounts when our own coal covers them, else the small ones by hand
  local level = self.levels;
  local full = 0;
  for i, burner in ipairs(burners) do
    if(burner.count < level.below) then full = full + level.amount - burner.count; end
  end
  if(supply < full and Rules.on(player, "refuel_little_by_hand")) then
    level = Rules.get("refuel_little_by_hand").levels;
  end
  local stops, due, wanted = {}, false, 0;
  for i, burner in ipairs(burners) do
    due = due or burner.count < level.low;
    if(burner.count < level.below) then
      stops[#stops + 1] = burner;
      wanted = wanted + level.amount - burner.count;
    end
  end
  if(not due) then
    return nil;
  end
  local tasks = {};
  local at = player.position;
  -- no more at once than the inventory takes (with many burners a round asks
  -- for more coal than it holds); a burner left over gathers its own
  local have = Inventories.total_craftable_count(player, fuel);
  wanted = math.min(wanted, math.max(have + Inventories.spare_room(player, fuel, Pickup.FREE_SLOTS), level.amount));
  if(have < wanted) then
    local sources = {};
    for i, production_block in ipairs(Rule.production_blocks(player)) do
      local outputs = production_block:outputsForProduct(fuel);
      if(production_block:outputCount(fuel) > 0) then
        sources[#sources + 1] = {production_block=production_block, position=outputs[1].entity.position};
      end
    end
    table.sort(sources, function(a, b) return util.distance(at, a.position) < util.distance(at, b.position); end);
    for i, source in ipairs(sources) do
      tasks[#tasks + 1] = CollectProductionBlockOutputTask:new{production_block=source.production_block, type=fuel, qty=wanted, all=true};
      at = source.position;
    end
    -- what the coal production blocks didn't have
    tasks[#tasks + 1] = GatherResourceTask:new{type=fuel, qty=wanted};
  end
  while(#stops > 0) do
    local best, best_distance;
    for i, stop in ipairs(stops) do
      local distance = util.distance(at, stop.position);
      if(not best_distance or distance < best_distance) then
        best, best_distance = i, distance;
      end
    end
    local stop = table.remove(stops, best);
    tasks[#tasks + 1] = FuelBuildingTask:new{building=stop.building, fuel=fuel, amount=level.amount};
    at = stop.position;
  end
  return tasks;
end
