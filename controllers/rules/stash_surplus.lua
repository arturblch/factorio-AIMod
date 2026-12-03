require 'util'
require 'controllers/rules/rule'
-- (MakeRoomTask is loaded by the tasks that need it: requiring it here would be circular)

--[[
  StashSurplus: with the main inventory nearly full, what is more than the bot
  carries goes into a chest before it is stuck: a stash chest nearby, else one
  crafted and placed next to the player (MakeRoomTask with `slots`). Done while
  there are still free slots, so that the chest's own craft has somewhere to
  come out: with none the bot hung until JamTimeout. Carried and kept: what the
  tasks on the stack want, a round of fuel for the blueprints, and `stacks` of
  an item (`fuel_stacks` of coal; EmptyCoal takes no more than that).
]]
StashSurplus = Rule:new{name="stash_surplus", kind="upkeep",
  does="puts what is more than it carries into a chest before the inventory fills",
  levels={free=12, urgent=3, stacks=4, fuel_stacks=10, retry=3600}};

-- How many of `item` the bot carries before the rest is surplus.
function StashSurplus.carried(item)
  local stacks = item == "coal" and StashSurplus.levels.fuel_stacks or StashSurplus.levels.stacks;
  return stacks * prototypes.item[item].stack_size;
end

local function short_of_slots(player, free)
  local failed_at = storage.stash_failed_at and storage.stash_failed_at[player.index];
  if(failed_at and game.tick - failed_at < StashSurplus.levels.retry) then
    return false;
  end
  local inventory = player.get_main_inventory();
  if(not inventory or inventory.count_empty_stacks() > free) then
    return false;
  end
  for i, item in ipairs(inventory.get_contents()) do
    if(item.count > StashSurplus.carried(item.name)) then
      return true;
    end
  end
  return false;
end

function StashSurplus.when(player) return short_of_slots(player, StashSurplus.levels.free); end

-- A long step can fill the last slots before it is through (Preempt).
function StashSurplus:urgent(player) return short_of_slots(player, StashSurplus.levels.urgent); end

function StashSurplus:run(context)
  return {MakeRoomTask:new{slots=StashSurplus.levels.free + 1}};
end
