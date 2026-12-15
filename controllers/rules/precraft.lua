require 'controllers/rules/rule'
require 'util/logger'
require 'util/inventories'
require 'util/recipes'

local log = Logger.makeLogger("Precraft");

--[[
  Precraft: the hand-craft queue works while the character walks, and the
  speedrunner keeps it busy all the time (66-100 % of the time in the replay
  against 11-50 % of the bot, .claude/runs/compare-zaspar-map.txt). The bot
  queues a blueprint's buildings only once it starts that blueprint, and then
  often has to gather the plates first. Every `every` ticks, with the queue
  empty, this queues buildings that the blueprint being built and the next
  `blueprints` of the order (the stage's entries not started, then the later
  stages') will want and that the inventory and the queue don't hold yet:
  one kind at a time, at most `seconds` of crafting, out of what the
  inventory has beyond what the tasks on the stack want (GoalMachine:needs),
  and only with `free` slots left (StashSurplus starts at 12).

  The game's queue is first in, first out: a craft a task pushes waits behind
  this one, so a batch is kept short. BuildBlueprintTask counts what is
  queued and in the inventory, so what is crafted here is not crafted twice.
]]
Precraft = Rule:new{name="precraft", where="AIMod.tick_bot",
  does="queues the buildings of the next blueprints while the hand-craft queue is idle",
  levels={every=60, blueprints=2, seconds=10, free=14}};

-- The stage task (StageTask) and the blueprint task not yet built
-- (BuildBlueprintTask) on `machine`'s stack, either nil.
local function on_stack(machine)
  local stage, building;
  local entry = machine.goals;
  while(entry ~= nil) do
    local task = entry.current;
    local class = getmetatable(task);
    if(class == BuildBlueprintTask and not building and not task.built and not task.failed) then
      building = task;
    elseif(class == StageTask and not stage) then
      stage = task;
    end
    entry = entry.next;
  end
  return stage, building;
end

-- Whether every building of `blueprint` can be hand-crafted now.
local function craftable(player, blueprint)
  for i, building in ipairs(blueprint.buildings) do
    local recipe = player.force.recipes[building.type];
    if(not (recipe and Recipes.is_handcraftable(recipe))) then
      return false;
    end
  end
  return true;
end

-- The blueprints to craft ahead for: the one being built, then the next
-- `blueprints` of the order (those given up on passed over), up to the first
-- one that can't be crafted yet.
function Precraft.upcoming(player, stage, building)
  local result = {};
  if(building) then result[1] = building.blueprint; end
  local names = {};
  if(stage) then
    for i, name in ipairs(stage.build or {}) do
      if(not (stage.taken and stage.taken[i])) then names[#names + 1] = name; end
    end
    for i, name in ipairs(stage.ahead or {}) do names[#names + 1] = name; end
  end
  local added = 0;
  for i, name in ipairs(names) do
    if(added >= Precraft.levels.blueprints) then break; end
    local blueprint = BlueprintLibrary.get(name);
    if(blueprint and not MilestoneGoalTask.given_up(player, name)) then
      -- not past one that can't be crafted yet (assemblers before automation):
      -- that would make the labs of a stage far ahead out of the next one's plates
      if(not craftable(player, blueprint)) then break; end
      result[#result + 1] = blueprint;
      added = added + 1;
    end
  end
  return result;
end

-- What `blueprints` want and the inventory and queue don't hold: {type = count},
-- in BuildBlueprintTask's craft order.
function Precraft.missing(player, blueprints)
  local wanted = {};
  for i, blueprint in ipairs(blueprints) do
    for j, building in ipairs(blueprint.buildings) do
      wanted[building.type] = (wanted[building.type] or 0) + 1;
    end
  end
  local result = {};
  for i, type in ipairs(BuildBlueprintTask.craft_order(wanted)) do
    local lacking = wanted[type] - Inventories.count_with_queue(player, type);
    if(lacking > 0) then result[#result + 1] = {type=type, count=lacking}; end
  end
  return result;
end

-- How many crafts of `recipe` (up to `crafts`) can be queued out of the
-- inventory without touching `reserved` ({name = total} to keep): 0 if none.
function Precraft.affordable(player, recipe, crafts, reserved)
  local inventory = player.get_main_inventory();
  for n = crafts, 1, -1 do
    local missing, used = Recipes.requirements(player, recipe, n);
    local ok = next(missing) == nil;
    for name, amount in pairs(used) do
      if(ok and inventory.get_item_count(name) - amount < (reserved[name] or 0)) then ok = false; end
    end
    if(ok) then return n; end
  end
  return 0;
end

-- What the stack wants kept ({name = total}, GoalMachine:needs), with every
-- building still to be placed counted: each BuildBuildingTask wants one, and
-- needs() takes the largest total, not the sum. A drill crafted now would
-- take a furnace of the blueprint being placed out of the inventory.
function Precraft.reserved(player, machine)
  local reserved = machine:needs{player=player, machine=machine};
  local placing = {};
  local entry = machine.goals;
  while(entry ~= nil) do
    if(getmetatable(entry.current) == BuildBuildingTask) then
      placing[entry.current.type] = (placing[entry.current.type] or 0) + 1;
    end
    entry = entry.next;
  end
  for name, count in pairs(placing) do reserved[name] = math.max(reserved[name] or 0, count); end
  return reserved;
end

-- Queues one batch for `player` if the queue is idle: the recipe queued, or nil.
function Precraft.now(player, machine)
  if(not Rules.on(player, "precraft") or player.crafting_queue_size > 0) then
    return nil;
  end
  local inventory = player.get_main_inventory();
  if(not inventory or inventory.count_empty_stacks() < Precraft.levels.free) then
    return nil;
  end
  local stage, building = on_stack(machine);
  if(not (stage or building)) then
    return nil;
  end
  local reserved = Precraft.reserved(player, machine);
  for i, lack in ipairs(Precraft.missing(player, Precraft.upcoming(player, stage, building))) do
    local recipe = player.force.recipes[lack.type];
    if(recipe and Recipes.is_handcraftable(recipe)) then
      local per_craft = math.max(Recipes.product_amount(recipe, lack.type), 1);
      local crafts = math.ceil(lack.count / per_craft);
      crafts = math.min(crafts, math.max(1, math.floor(Precraft.levels.seconds / math.max(recipe.energy, 0.1))));
      crafts = Precraft.affordable(player, recipe, crafts, reserved);
      if(crafts > 0 and Inventories.has_room_for(player, lack.type)) then
        local queued = player.begin_crafting{count=crafts, recipe=recipe, silent=true};
        if(queued > 0) then
          log("Crafting " .. queued .. " " .. lack.type .. " ahead", "INFO");
          return lack.type;
        end
      end
    end
  end
  return nil;
end

-- Every `every` ticks: Precraft.now.
function Precraft.tick(player, machine)
  if(game.tick % Precraft.levels.every ~= 0) then return nil; end
  return Precraft.now(player, machine);
end
