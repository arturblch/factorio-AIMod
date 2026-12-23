require 'util'
require 'controllers/rules/rule'
require 'controllers/rules/stock_chests'
-- (FeedMachineTask and ResearchTask are loaded by MilestoneGoalTask: requiring them here would be circular)

--[[
  CarryPacks: science packs a blueprint of ours leaves in a chest (the blue science: no belt takes them to the labs) are
  carried into the labs, once `least` of them are to hand: evenly into up to `labs` labs, those that hold the most kinds of
  the other packs first (a pack is of no use in a lab the red and green do not reach), then those with the fewest of it.
  ResearchTask does not do it: it takes a machine's packs to get into the labs by themselves.
  (`labs`: the sixteen on the belt of red and green. Eight use 10.7 packs a minute of rocket-fuel, 45 seconds each: less than
  the 13.5 the goals of blueprints/base.lua have made)
]]
CarryPacks = Rule:new{name="carry_packs", kind="upkeep",
  does="carries the science packs a blueprint leaves in a chest into the labs",
  levels={every=600, least=20, labs=16}};

-- The packs blueprints of ours leave in chests, by name: {pack, ...}.
function CarryPacks.packs(player)
  local packs, list = {}, {};
  for i, pack in ipairs(prototypes.entity["lab"].lab_inputs) do packs[pack] = true; end
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, output in ipairs(blueprint.outputs or {}) do
      if(packs[output.type] and prototypes.entity[blueprint.buildings[output.building].type].type == "container") then
        packs[output.type] = nil;
        list[#list + 1] = output.type;
      end
    end
  end
  table.sort(list);
  return list;
end

function CarryPacks.when(player) return #CarryPacks.packs(player) > 0; end

-- Of `labs`, the ones `pack` goes into, the best first, at most `most`.
function CarryPacks.choose(labs, pack, most)
  local ranked = {};
  for i, lab in ipairs(labs) do
    local kinds, held = 0, lab.get_item_count(pack);
    for j, other in ipairs(prototypes.entity["lab"].lab_inputs) do
      if(other ~= pack and lab.get_item_count(other) > 0) then kinds = kinds + 1; end
    end
    ranked[i] = {lab=lab, kinds=kinds, held=held, order=i};
  end
  table.sort(ranked, function(a, b)
    if(a.kinds ~= b.kinds) then return a.kinds > b.kinds; end
    if(a.held ~= b.held) then return a.held < b.held; end
    return a.order < b.order;
  end);
  local result = {};
  for i = 1, math.min(most, #ranked) do result[i] = ranked[i].lab; end
  return result;
end

function CarryPacks:run(context)
  local player = context.player;
  storage.packs_look = storage.packs_look or {};
  if(game.tick < (storage.packs_look[player.index] or 0)) then return nil; end
  storage.packs_look[player.index] = game.tick + self.levels.every;
  for i, pack in ipairs(CarryPacks.packs(player)) do
    local count = StockChests.at_hand(player, pack);
    local labs = count >= self.levels.least and CarryPacks.choose(ResearchTask.labs(player), pack, self.levels.labs) or {};
    if(#labs > 0) then
      local share = math.floor(count / #labs);
      -- (at_hand_only: a last pack or two that no one chest gave were crafted by hand, and the bot waited for engines,
      -- 2026-12-23)
      local tasks = {GatherResourceTask:new{type=pack, qty=share * #labs, at_hand_only=true}};
      -- (the labs use packs meanwhile, so the first take more than their share and the last may find none left: the bot
      -- went to craft those by hand and waited for engines for good, 2026-12-23)
      for j, lab in ipairs(labs) do
        tasks[#tasks + 1] = FeedMachineTask:new{building={entity=lab}, item=pack, amount=lab.get_item_count(pack) + share,
          at_hand_only=true};
      end
      return tasks;
    end
  end
  return nil;
end
