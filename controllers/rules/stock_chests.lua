require 'util'
require 'util/inventories'
require 'controllers/rules/rule'
-- (FeedMachineTask is loaded by MilestoneGoalTask: requiring it here would be circular)

--[[
  StockChests: the bot carries what a blueprint of ours takes from a chest (`inputs` of slot "chest": the steel of an
  engine line, the plastic of a circuit line, the sulfur of the blue science) out of the blueprints that make it. Without
  it all three lines stood for good, their machines short of what lay in their makers' chests (seed 4, 2026-12-22: no blue
  pack in 235 minutes). Every `every` ticks: a chest below `low` of a stack is filled up to a stack, with what there is
  (the bot never waits for more of it), an even share each when there is not enough for all. Fuel chests are Refuel's.
]]
StockChests = Rule:new{name="stock_chests", kind="upkeep",
  does="fills the chests our blueprints work from with what other blueprints of ours make",
  levels={every=600, low=0.25, least=5}};

-- Whether the rule fills `input` (an entry of a blueprint's `inputs`).
function StockChests.serves(input)
  return input.slot == "chest" and input.type ~= Refuel.FUEL;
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
  if(game.tick < (storage.chests_look[player.index] or 0)) then return nil; end
  storage.chests_look[player.index] = game.tick + self.levels.every;
  local wanting, items = {}, {}; -- {item = {{building=, has=, lacks=}, ...}}, the items in the order met
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, input in ipairs(blueprint.inputs or {}) do
      local chest = StockChests.serves(input) and blueprint:entity(input.building);
      local stack = chest and prototypes.item[input.type].stack_size;
      local has = chest and chest.get_item_count(input.type);
      if(chest and has < stack * self.levels.low) then
        if(not wanting[input.type]) then
          wanting[input.type] = {};
          items[#items + 1] = input.type;
        end
        table.insert(wanting[input.type], {building=blueprint.buildings[input.building], has=has, lacks=stack - has});
      end
    end
  end
  for i, item in ipairs(items) do
    local chests = wanting[item];
    local kept = context.reserved and context.reserved[item] or 0;
    local share = math.floor(StockChests.at_hand(player, item, kept) / #chests);
    if(share >= self.levels.least) then
      local feeds, total = {}, 0;
      for j, chest in ipairs(chests) do
        local give = math.min(share, chest.lacks);
        total = total + give;
        feeds[j] = FeedMachineTask:new{building=chest.building, item=item, amount=chest.has + give};
      end
      -- (all of it in one trip)
      table.insert(feeds, 1, GatherResourceTask:new{type=item, qty=kept + total});
      return feeds;
    end
  end
  return nil;
end
