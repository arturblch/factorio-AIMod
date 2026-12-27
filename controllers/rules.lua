--[[
  Rules: how the bot behaves while it plays the build order: carrying, fuelling,
  what to make by hand. Each is a named decision of its own, a Rule in
  controllers/rules/ (see rule.lua for what one says), that knows when it
  applies: what depends on what stands is asked of the game state (`when`), so
  a rule drops out when what it served is gone: the refuel rounds when no
  burner is left, to be followed by one that watches the power once electric
  drills stand (not in the mod yet). How a task gets its job done (walking,
  making room, retrying a building elsewhere) is not a rule.

  This file lists them: the "upkeep" and "step" rules are asked by
  MilestoneGoalTask in the order of the list, the first tasks win; the upkeep in
  the order of UpkeepQueue while that rule is on.
  A rule is on when it applies and is not in storage.rules_off[player.index].
]]
require 'controllers/expedition'
require 'controllers/rules/rule'
require 'controllers/rules/refuel'
require 'controllers/rules/refuel_little_by_hand'
require 'controllers/rules/stash_surplus'
require 'controllers/rules/empty_coal'
require 'controllers/rules/rebuild_depleted'
require 'controllers/rules/wire_poles'
require 'controllers/rules/connect_belts'
require 'controllers/rules/connect_pipes'
require 'controllers/rules/stock_chests'
require 'controllers/rules/carry_packs'
require 'controllers/rules/research'
require 'controllers/rules/research_after_blueprint'
require 'controllers/rules/build_next'
require 'controllers/rules/research_topup'
require 'controllers/rules/feed_assemblers'
require 'controllers/rules/start_fuel'
require 'controllers/rules/build_beside_own'
require 'controllers/rules/floorplan'
require 'controllers/rules/replace_burners'
require 'controllers/rules/pickup'
require 'controllers/rules/wait_fetch'
require 'controllers/rules/wait_mine'
require 'controllers/rules/hand_smelt'
require 'controllers/rules/take_automated'
require 'controllers/rules/precraft'
require 'controllers/rules/preempt'
require 'controllers/rules/queue_research'
require 'controllers/rules/craft_wait'
require 'controllers/rules/read_base'
require 'controllers/rules/upkeep_queue'
require 'controllers/rules/jam_timeout'

Rules = {};

Rules.LIST = {
  -- upkeep, first each time the order is on top
  Refuel, RefuelLittleByHand, StashSurplus, EmptyCoal, RebuildDepleted, WirePoles, ConnectBelts, ConnectPipes,
  StockChests, CarryPacks,
  -- the step of the order, once no upkeep is due
  Research, ResearchAfterBlueprint, BuildNext, ResearchTopup, FeedAssemblers,
  -- building a blueprint
  StartFuel, BuildBesideOwn, FloorplanRule, ReplaceBurners,
  -- getting items
  PickupRule, WaitFetch, WaitMine, HandSmelt, TakeAutomated, Precraft,
  -- the stack: upkeep that can't wait, upkeep while the crafting is waited
  -- for, a step that is stuck
  Preempt, CraftWait, JamTimeout,
  -- the labs, whatever the bot does
  QueueResearch,
  -- what holds the milestone; in what order the upkeep above is asked
  ReadBase, UpkeepQueue,
};

local by_name = {};
for i, rule in ipairs(Rules.LIST) do by_name[rule.name] = rule; end

-- The rule called `name`, or nil.
function Rules.get(name)
  return by_name[name];
end

-- Whether the rule `name` is on for `player`.
function Rules.on(player, name)
  local off = storage.rules_off and storage.rules_off[player.index];
  if(off and off[name]) then
    return false;
  end
  local rule = by_name[name];
  return rule ~= nil and rule:applies(player);
end

-- Turns the rules of `names` off for `player`.
function Rules.switch_off(player, names)
  storage.rules_off = storage.rules_off or {};
  local off = {};
  for i, name in ipairs(names) do
    assert(by_name[name], "no rule " .. name);
    off[name] = true;
  end
  storage.rules_off[player.index] = off;
end

-- Asks the upkeep rules that are on and urgent (`urgent(player)`), in order:
-- the first tasks, or nil. `context` as for run, with `reserved`: what the
-- tasks below want kept ({name = total}, GoalMachine:needs).
local function urgent(context)
  for i, rule in ipairs(Rules.LIST) do
    if(rule.kind == "upkeep" and rule.urgent and Rules.on(context.player, rule.name) and
        rule:urgent(context.player)) then
      local tasks = rule:run(context);
      if(tasks and #tasks > 0) then
        if(Rules.on(context.player, "upkeep_queue")) then UpkeepQueue.asked(context.player, rule, tasks); end
        return tasks;
      end
    end
  end
  return nil;
end
function Rules.urgent(context) return Rule.round(urgent, context); end

-- Asks the rules of `kind` that are on, in order: the first tasks, or nil.
local function run(kind, context)
  -- (on an expedition, away from the base: the upkeep of the base waits, Expedition)
  local away = kind == "upkeep" and Expedition.away(context.player);
  local queue, list, why = kind == "upkeep" and Rules.on(context.player, "upkeep_queue"), Rules.LIST, nil;
  if(queue) then list, why = UpkeepQueue.list(context.player, Rules.LIST); end
  for i, rule in ipairs(list) do
    local asks = rule.kind == kind and not (away and not rule.field);
    if(asks and not Rules.on(context.player, rule.name)) then
      asks = false;
      if(queue) then UpkeepQueue.asked(context.player, rule); end
    end
    if(asks) then
      local tasks = rule:run(context);
      if(queue) then UpkeepQueue.asked(context.player, rule, tasks, why); end
      if(tasks) then
        return tasks;
      end
    end
  end
  return nil;
end
function Rules.run(kind, context) return Rule.round(run, kind, context); end
