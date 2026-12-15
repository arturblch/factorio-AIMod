require 'util'
require 'util/inventories'
require 'controllers/rules/rule'
-- (the tasks they hand out are loaded by MilestoneGoalTask: requiring them here would be circular)

--[[
  Refuel: once a burner is low, a round tops up every low one, the coal
  fetched first. A round is due below `low`; every burner below `below` gets up
  to `amount` (a burner drill burns 2.25 coal a minute). Unless the inventory
  holds that much already, the bot first takes all the coal waiting in our
  blueprints (nearest first), gathers what is still missing, then goes
  from burner to burner, always to the nearest one left. The rest of the coal
  stays in the inventory for the next round, which then needs no trip to the
  coal at all. A burner fed by a coal line (a boiler of a power row) is left
  out while the belt its inserter takes from has coal: a line not laid yet,
  broken or short of coal leaves the bot to it as before. Applies while a
  burner stands. A burner below `urgent` (about a
  minute of coal left) makes the round urgent: it interrupts whatever runs
  (Preempt) rather than wait for the step on top to end.
]]
Refuel = Rule:new{name="refuel", kind="upkeep",
  does="once a burner is low, a round tops up every low one, the coal fetched first",
  levels={low=5, below=10, amount=20, urgent=3}};
Refuel.FUEL = "coal";

function Refuel.when(player) return Rule.burners(player); end

-- Whether a line brings `input`'s fuel: the belt its inserter takes from (`via`) has some.
local function brought(blueprint, input, fuel)
  local belt = input.line and input.via and blueprint:entity(input.via);
  return belt ~= nil and belt.get_item_count(fuel) > 0;
end

-- The burners of our blueprints the bot keeps fuelled:
-- {building=, position=, count=} with the fuel each holds.
local function burners(player, fuel)
  local result = {};
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, input in ipairs(blueprint.inputs) do
      local entity = blueprint:entity(input.building);
      local inventory = entity and input.slot == "fuel" and input.type == fuel and input.ongoing ~= false and
        not brought(blueprint, input, fuel) and entity.get_fuel_inventory();
      if(inventory) then
        result[#result + 1] = {building=blueprint.buildings[input.building], position=entity.position,
          count=inventory.get_item_count(fuel)};
      end
    end
  end
  return result;
end

-- Whether a burner is about to go out (below `urgent`): the round can't wait
-- for the step on top to end (Preempt).
function Refuel:urgent(player)
  for i, burner in ipairs(burners(player, Refuel.FUEL)) do
    if(burner.count < self.levels.urgent) then
      return true;
    end
  end
  return false;
end

-- The refuel round as tasks, or nil while every burner the bot fuels has the
-- level's `low` or more (the levels of this rule, or of RefuelLittleByHand
-- when our own coal doesn't cover those). The fuel in `context.reserved` (what
-- the tasks below the round want kept, when it interrupts them) isn't the
-- round's: it gathers that much more.
function Refuel:run(context)
  local player = context.player;
  local fuel = Refuel.FUEL;
  local reserved = context.reserved and context.reserved[fuel] or 0;
  local have = math.max(0, Inventories.total_craftable_count(player, fuel) - reserved);
  local stands = burners(player, fuel);
  local supply = have;
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    supply = supply + blueprint:outputCount(fuel);
  end
  -- full amounts when our own coal covers them, else the small ones by hand
  local level = self.levels;
  local full = 0;
  for i, burner in ipairs(stands) do
    if(burner.count < level.below) then full = full + level.amount - burner.count; end
  end
  if(supply < full and Rules.on(player, "refuel_little_by_hand")) then
    level = Rules.get("refuel_little_by_hand").levels;
  end
  local stops, due, wanted = {}, false, 0;
  for i, burner in ipairs(stands) do
    -- `context.early`: the character would only stand and wait (CraftWait),
    -- so a round is due once any burner would get coal at all
    due = due or burner.count < (context.early and level.below or level.low);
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
  wanted = math.min(wanted, math.max(have + Inventories.spare_room(player, fuel, Pickup.FREE_SLOTS), level.amount));
  if(have < wanted) then
    local sources = {};
    for i, blueprint in ipairs(Rule.blueprints(player)) do
      local outputs = blueprint:outputsForProduct(fuel);
      if(blueprint:outputCount(fuel) > 0) then
        sources[#sources + 1] = {blueprint=blueprint, position=outputs[1].entity.position};
      end
    end
    table.sort(sources, function(a, b) return util.distance(at, a.position) < util.distance(at, b.position); end);
    -- totals: the reserved fuel stays in the inventory besides the round's
    for i, source in ipairs(sources) do
      tasks[#tasks + 1] = CollectBlueprintOutputTask:new{blueprint=source.blueprint, type=fuel, qty=reserved + wanted,
        all=true};
      at = source.position;
    end
    -- what the coal blueprints didn't have
    tasks[#tasks + 1] = GatherResourceTask:new{type=fuel, qty=reserved + wanted};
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
