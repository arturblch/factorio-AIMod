require 'util'
require 'util/logger'
require 'util/inventories'

local log = Logger.makeLogger("Expedition");

--[[
  Expedition: a stage with `expedition` in blueprints/orders.lua (the rest of the pumpjacks, R85-more) is carried out
  in one trip. A far blueprint on its own cost a trip each: the bot made the next pumpjack from copper it fetched on
  the base, went round the base fuelling and taking coal, walked 300-400 tiles, laid pipes and poles from what it
  crafted there and came back for the copper (seed 4, 2026-12-17: two pumpjacks in 41 minutes, 25 of them on the base).
  So:
   - Before it leaves, the stage gathers the stock (StageTask:stock): every building of the entries not started
     (a pumpjack and its pole) and the extra items the stage names (`expedition.items`: pipes, underground pipes,
     poles, plates for what is crafted on the way), each asked for once, with a time limit (PATIENCE).
   - While the character is away from the base (further than FAR from the origin), the upkeep rules that are not
     `field` rules wait (Rules.run): no refuel rounds, stash, coal collecting. The wire_poles, connect_belts and
     connect_pipes rules lay what the pumpjacks need. An urgent upkeep (a burner about to go out, Preempt) still
     interrupts: that is the way back when the base needs it.
  The stage tells which stage is running (`Expedition.set`), so the flag is the running stage's and nothing stays
  set when another stage follows.
]]
Expedition = {};

Expedition.FAR = 150;            -- tiles from the origin: further is away from the base
Expedition.PATIENCE = 15 * 3600; -- ticks the stock may take

-- Marks `key` (the running expedition stage) for `player`, or nothing with nil.
function Expedition.set(player, key)
  storage.expedition = storage.expedition or {};
  storage.expedition[player.index] = key;
end

-- Whether an expedition stage is the one running.
function Expedition.active(player)
  return storage.expedition ~= nil and storage.expedition[player.index] ~= nil;
end

-- Whether it is running and the character is away from the base: the non-field upkeep waits.
function Expedition.away(player)
  if(not Expedition.active(player)) then return false; end
  local position = player.position;
  return position.x * position.x + position.y * position.y > Expedition.FAR * Expedition.FAR;
end

-- What the stage is to carry: [{name=, count=}] in name order. The buildings of the entries of `build` not in `taken`
-- ({index = true}) and not given up on (`given_up(name)`), plus `items` ({name = count}, what is wanted besides).
function Expedition.wanted(build, taken, given_up, items)
  local counts = {};
  for i, name in ipairs(build) do
    if(not (taken and taken[i]) and not given_up(name)) then
      local blueprint = BlueprintLibrary.get(name);
      for j, building in ipairs(blueprint and blueprint.buildings or {}) do
        counts[building.type] = (counts[building.type] or 0) + 1;
      end
    end
  end
  for name, count in pairs(items or {}) do
    counts[name] = (counts[name] or 0) + count;
  end
  local names = {};
  for name in pairs(counts) do names[#names + 1] = name; end
  -- (the plates last: what is crafted before takes some, and the stock of plates is what is left to craft with)
  table.sort(names, function(a, b)
    local pa, pb = a:match("%-plate$") ~= nil, b:match("%-plate$") ~= nil;
    if(pa ~= pb) then return pb; end
    return a < b; -- the same order on every run
  end);
  local result = {};
  for i, name in ipairs(names) do result[i] = {name=name, count=counts[name]}; end
  return result;
end

-- The first of `wanted` the inventory holds too little of, has room for, and `asked` ({name = true}) does not have yet:
-- {name=, count=}, or nil.
function Expedition.lacking(player, wanted, asked)
  for i, want in ipairs(wanted) do
    local have = Inventories.total_craftable_count(player, want.name);
    if(not (asked and asked[want.name]) and have < want.count and
        Inventories.spare_room(player, want.name, 4) >= want.count - have) then
      return want;
    end
  end
  return nil;
end

-- The stock of `stage` (a StageTask with `expedition`): the task that gets the next thing, or nil once it all is
-- carried or the time is up (`stage.stocked`). Each item is asked for once: an item nothing gives is not waited for.
function Expedition.stock(player, stage)
  if(stage.stocked) then return nil; end
  stage.stock_until = stage.stock_until or (game.tick + Expedition.PATIENCE);
  stage.stock_asked = stage.stock_asked or {};
  local want;
  if(game.tick < stage.stock_until) then
    want = Expedition.lacking(player, Expedition.wanted(stage.build, stage.taken, function(name)
      return MilestoneGoalTask.given_up(player, name);
    end, stage.expedition.items), stage.stock_asked);
  end
  if(want) then
    stage.stock_asked[want.name] = true;
    -- (optional: nothing known to give the item is no reason to wait for it)
    return GatherResourceTask:new{type=want.name, qty=want.count, optional=true};
  end
  stage.stocked = true;
  log("Stage " .. (stage.id or "own") .. " leaves with its stock at " .. string.format("%.1f", game.tick / 3600) ..
    " min" .. (game.tick >= stage.stock_until and " (time is up)" or ""), "INFO");
  return nil;
end
