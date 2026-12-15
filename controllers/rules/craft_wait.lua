require 'controllers/rules/rule'
require 'util/logger'

local log = Logger.makeLogger("CraftWait");

--[[
  CraftWait: while the character only stands and waits for the hand-craft
  queue (a CraftRecipeTask that is not in the background, a PlaceBuildingTask
  by its spot whose building is still being crafted), the queue goes on by
  itself. The speedrunner crafts while walking; the bot stood 60 % of minutes
  15-20 and 40 % of 50-55 waiting for red packs and circuits (2026-12-05, seed
  950356627, .claude/runs/compare-zaspar-map-962e62f.txt). Every `every`
  ticks, when the queue still holds `seconds` of crafting or more, this puts
  the upkeep rules' tasks (as MilestoneGoalTask asks them, with
  `context.early`: Refuel tops up any burner below its `below`) over the
  waiting task, as Preempt does: it is interrupted, ticked again once they
  are done, and then finds its items crafted. What the stack wants is
  reserved (GoalMachine:needs). Not above another upkeep or interrupted task
  (Preempt.blocked).
]]
CraftWait = Rule:new{name="craft_wait", where="AIMod.tick_bot",
  does="while the character waits for the hand-craft queue, the upkeep is done meanwhile",
  levels={every=60, seconds=5}};

-- Seconds of crafting left in `player`'s hand-craft queue (the item being
-- crafted counted whole).
function CraftWait.queue_seconds(player)
  if(player.crafting_queue_size == 0) then
    return 0;
  end
  local seconds = 0;
  for i, item in ipairs(player.crafting_queue or {}) do
    local recipe = prototypes.recipe[item.recipe];
    -- `count` is items, not crafts: a belt craft makes two
    local product = recipe and recipe.products and recipe.products[1];
    local per_craft = product and product.amount or 1;
    seconds = seconds + (recipe and recipe.energy or 0.5) * item.count / math.max(per_craft, 1);
  end
  local speed = 1 + (player.character_crafting_speed_modifier or 0);
  return seconds / math.max(speed, 0.1);
end

-- Every `every` ticks: CraftWait.now.
function CraftWait.tick(player, machine)
  return game.tick % CraftWait.levels.every == 0 and CraftWait.now(player, machine);
end

-- Puts the upkeep due now over the task on top of `machine`'s stack while it
-- waits for the hand-craft queue. True when it did.
function CraftWait.now(player, machine)
  if(not Rules.on(player, "craft_wait") or Preempt.blocked(machine)) then
    return false;
  end
  local top = machine.goals.current;
  local args = {player=player, machine=machine};
  if(not (top.waitsForCraft and top:waitsForCraft(args))) then
    return false;
  end
  if(CraftWait.queue_seconds(player) < CraftWait.levels.seconds) then
    return false;
  end
  local tasks = Rules.run("upkeep", {player=player, reserved=machine:needs(args), early=true});
  if(not tasks or #tasks == 0) then
    return false;
  end
  top:interrupt(args);
  top.interrupted = true;
  for i, task in ipairs(tasks) do task.upkeep = true; end
  log("Waiting for the craft queue in " .. top:toString() .. ": " .. #tasks .. " upkeep tasks meanwhile", "INFO");
  machine:pushStart(tasks);
  return true;
end
