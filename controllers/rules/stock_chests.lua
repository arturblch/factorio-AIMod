require 'util'
require 'util/inventories'
require 'controllers/rules/rule'
-- (FeedMachineTask is loaded by MilestoneGoalTask: requiring it here would be circular)

--[[
  StockChests: the bot carries what a blueprint of ours takes from a chest (`inputs` of slot "chest": the steel of an
  engine line, the plastic of a circuit line, the sulfur of the blue science) out of the blueprints that make it. Without
  it all three lines stood for good, their machines short of what lay in their makers' chests (seed 4, 2026-12-22: no blue
  pack in 235 minutes). Every `every` ticks: a chest below `low` of a stack is filled up to a stack, with what there is
  (the bot never waits for more of it), an even share each when there is not enough for all. A coal chest (SteelFurnaceLine:
  up to 32 a minute, a stack would last under two minutes) is filled to `coal` once below `coal_low`, with no more in one
  trip than the inventory takes. Fuel slots are Refuel's.
  A round takes every item that is short, and with a chest that is due it fills the others of the item below `along` of
  what they are filled up to, when there is enough for all: one trip for eight chests instead of one after another.
  After a round the rule waits until the upkeep once had nothing to do (Preempt.done), so that the rules after it and the
  step of the order get their turn: with eight plastic chests a round takes a minute, longer than `every`, so one round
  followed another, no blue pack went into a lab from minute 146 on and the run stalled (seed 4, 2026-12-24). With
  UpkeepQueue on, some rounds of the others are enough: an upkeep that never comes to an end would keep the chests waiting.
  A blueprint that makes a fluid into a tank of its own (AcidPlant) gets nothing while the tank holds `fluid` or more: its
  sulfur went on until the tank was full, 11 870 acid with 170 used, and the gas for it was the plastic's (seed 4, 2026-12-26).
]]
StockChests = Rule:new{name="stock_chests", kind="upkeep",
  does="fills the chests our blueprints work from with what other blueprints of ours make",
  levels={every=600, low=0.25, along=0.75, least=5, coal=400, coal_low=100, fluid=2500}};

-- Whether the rule fills `input` (an entry of a blueprint's `inputs`).
function StockChests.serves(input)
  return input.slot == "chest";
end

-- Below how many of `item` a chest is due, and how many it is filled up to.
function StockChests.bounds(item)
  local levels = StockChests.levels;
  if(item == Refuel.FUEL) then return levels.coal_low, levels.coal; end
  local stack = prototypes.item[item].stack_size;
  return stack * levels.low, stack;
end

-- Whether `blueprint` has enough of the fluid it makes (`fluid_out`) in its own tank: its chests can wait.
function StockChests.holds_fluid(blueprint)
  if(not blueprint.fluid_out) then return false; end
  for i, building in ipairs(blueprint.buildings) do
    local tank = building.entity;
    if(tank and tank.valid and tank.type == "storage-tank") then
      return tank.get_fluid_count(blueprint.fluid_out) >= StockChests.levels.fluid;
    end
  end
  return false;
end

function StockChests.when(player)
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, input in ipairs(blueprint.inputs or {}) do
      if(StockChests.serves(input)) then return true; end
    end
  end
  return false;
end

-- How many of `item` the bot has to hand: in the inventory beyond `kept`, and ready in blueprints of ours.
function StockChests.at_hand(player, item, kept)
  local total = math.max(0, Inventories.total_craftable_count(player, item) - (kept or 0));
  for i, blueprint in ipairs(Rule.blueprints(player)) do total = total + blueprint:outputCount(item); end
  return total;
end

function StockChests:run(context)
  local player = context.player;
  storage.chests_look = storage.chests_look or {};
  storage.chests_round = storage.chests_round or {}; -- the tick of the last round given
  local look, round = storage.chests_look[player.index], storage.chests_round[player.index];
  if(look and game.tick < look) then return nil; end
  if(look and round and (storage.upkeep_done and storage.upkeep_done[player.index] or 0) <= round and
      not UpkeepQueue.waited(player, self.name)) then return nil; end
  storage.chests_look[player.index] = game.tick + self.levels.every;
  -- {item = {due={{building=, has=, lacks=}, ...}, along={the same}}}, the items with a chest due in the order met
  local wanting, items = {}, {};
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, input in ipairs(not StockChests.holds_fluid(blueprint) and blueprint.inputs or {}) do
      local chest = StockChests.serves(input) and blueprint:entity(input.building);
      if(chest) then
        local low, full = StockChests.bounds(input.type);
        local has = chest.get_item_count(input.type);
        local entry = wanting[input.type] or {due={}, along={}};
        wanting[input.type] = entry;
        if(has < low and #entry.due == 0) then items[#items + 1] = input.type; end
        local list = has < low and entry.due or has < full * self.levels.along and entry.along;
        if(list) then
          list[#list + 1] = {building=blueprint.buildings[input.building], has=has, lacks=full - has};
        end
      end
    end
  end
  local tasks = {};
  for i, item in ipairs(items) do
    local chests, along = wanting[item].due, wanting[item].along;
    local kept = context.reserved and context.reserved[item] or 0;
    local at_hand = StockChests.at_hand(player, item, kept);
    if(item == Refuel.FUEL) then
      -- (eight stacks may not fit, and a gather of more than fits never ends; one stack is always tried, as for the others)
      local have = math.max(0, Inventories.total_craftable_count(player, item) - kept);
      at_hand = math.min(at_hand, math.max(have + Inventories.spare_room(player, item, Pickup.FREE_SLOTS),
        prototypes.item[item].stack_size));
    end
    local lacks = 0;
    for j, chest in ipairs(chests) do lacks = lacks + chest.lacks; end
    for j, chest in ipairs(along) do
      if(lacks + chest.lacks > at_hand) then break; end
      lacks = lacks + chest.lacks;
      chests[#chests + 1] = chest;
    end
    local share = math.floor(at_hand / #chests);
    if(share >= self.levels.least) then
      local total, first = 0, #tasks + 1;
      for j, chest in ipairs(chests) do
        local give = lacks <= at_hand and chest.lacks or math.min(share, chest.lacks);
        total = total + give;
        tasks[#tasks + 1] = FeedMachineTask:new{building=chest.building, item=item, amount=chest.has + give};
      end
      -- (all of it in one trip)
      table.insert(tasks, first, GatherResourceTask:new{type=item, qty=kept + total});
    end
  end
  if(#tasks == 0) then return nil; end
  storage.chests_round[player.index] = game.tick;
  return tasks;
end
