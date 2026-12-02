--[[
  Rules: what the bot decides to do on its own while it plays an order, each a
  named entity that a stage of development turns on or off (blueprints/
  rule_sets.lua). How a task gets its job done (walking, making room, retrying
  a building elsewhere) is not a rule.

   - name: what sets and `-Off` of tools/run-headless.ps1 call it
   - kind: "upkeep" and "step" rules are asked by BuildOrderTask, in the order
     of this list: `run(context)` gives tasks or nil, and the first tasks win.
     A "switch" rule is asked for where its behaviour lives (`where`).
   - does: what it does
   - levels: (the fuel rules) see BuildOrderTask.fuel_round

  The set in use is storage.rule_sets[player.index] (BuildOrderTask puts its
  order's there; none means "all"), minus storage.rules_off[player.index].
]]
Rules = {};

Rules.SETS = require 'blueprints/rule_sets';

Rules.LIST = {
  -- upkeep, first each time the order is on top
  {name="refuel", kind="upkeep",
    does="once a burner is low, a round tops up every low one, the coal fetched first",
    -- a round is due below `low`; every burner below `below` gets up to `amount`
    levels={low=5, below=10, amount=20},
    run=function(context) return BuildOrderTask.fuel_round(context.player); end},
  {name="refuel_little_by_hand", kind="switch", where="BuildOrderTask.fuel_round",
    does="a round whose coal our modules and the inventory don't cover puts in a little, mined by hand",
    -- a speedrun fuels its whole burner opening with some 220 coal
    levels={low=2, below=3, amount=5}},
  {name="empty_coal", kind="upkeep",
    does="takes the coal of a coal module whose output is half full",
    run=function(context) return BuildOrderTask.empty_coal(context.player); end},

  -- the step of the order, once no upkeep is due
  {name="research", kind="step",
    does="feeds the next research while something is due; off: the bot researches nothing for packs",
    run=function(context) return context.supplying and context.supply(false) or nil; end},
  {name="research_after_module", kind="switch", where="BuildOrderTask.step",
    does="no research whose pack a module still ahead in the order will make"},
  {name="build_next", kind="step",
    does="builds the first module of the order not started whose buildings can be had",
    run=function(context) return BuildOrderTask.build_next(context); end},
  {name="research_topup", kind="step",
    does="with nothing to build, tops the science machines up before one runs low",
    run=function(context) return context.supplying and context.supply(true) or nil; end},

  -- building a module
  {name="start_fuel", kind="switch", where="BuildModuleTask:tick",
    does="fuels a module as soon as it stands"},
  {name="build_beside_own", kind="switch", where="BuildModuleTask:searchOrigin",
    does="looks for a spot next to our nearest module on the same ore, else around the bot"},

  -- getting items
  {name="pickup", kind="switch", where="Pickup.sweep",
    does="takes what module outputs within reach hold, on the way"},
  {name="wait_fetch", kind="switch", where="WaitForOutputTask:sideWork",
    does="while waiting for a module, fetches what later tasks need from the map"},
  {name="wait_mine", kind="switch", where="WaitForOutputTask:sideWork",
    does="while waiting for a module, mines the awaited item by hand"},
  {name="hand_smelt", kind="switch", where="WaitForOutputTask:sideWork, ResourceManager",
    does="smelts by hand: while waiting, and when nothing else gives the item"},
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
  local set = storage.rule_sets and storage.rule_sets[player.index] or "all";
  return Rules.SETS[set][name] == true;
end

-- Makes `set` (a name of Rules.SETS; nil: "all") the player's.
function Rules.use(player, set)
  storage.rule_sets = storage.rule_sets or {};
  storage.rule_sets[player.index] = set or "all";
end

-- Turns the rules of `names` off for `player`, whatever the set says.
function Rules.switch_off(player, names)
  storage.rules_off = storage.rules_off or {};
  local off = {};
  for i, name in ipairs(names) do
    assert(by_name[name], "no rule " .. name);
    off[name] = true;
  end
  storage.rules_off[player.index] = off;
end

-- Asks the rules of `kind` that are on, in order: the first tasks, or nil.
function Rules.run(kind, context)
  for i, rule in ipairs(Rules.LIST) do
    if(rule.kind == kind and Rules.on(context.player, rule.name)) then
      local tasks = rule.run(context);
      if(tasks) then
        return tasks;
      end
    end
  end
  return nil;
end
