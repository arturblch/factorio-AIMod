--[[
  Rule: the base of the rules (controllers/rules/*.lua, listed by
  controllers/rules.lua). A rule is a named decision of the bot, one file each:

   - name: what `-Off` of tools/run-headless.ps1 calls it
   - kind: "upkeep" and "step" rules are asked by MilestoneGoalTask (`run(context)`
     gives tasks or nil); a "switch" rule is asked for where its behaviour
     lives (`where`)
   - does: what it does
   - when: (optional) `when(player)` says whether it applies now; without, always
   - levels: (optional) numbers the rule works by
   - field: (optional, upkeep rules) the rule goes on while the character is away from the base on an expedition
     (controllers/expedition.lua); the other upkeep rules wait until it is back
   - urgent: (optional, upkeep rules) `urgent(player)` says whether what it
     serves can't wait for the step on top to end: then Preempt puts the
     rule's tasks on top of whatever runs (controllers/rules/preempt.lua)

  Rules are code, not state: nothing of them is kept in `storage` (only the
  names switched off, storage.rules_off).
]]
Rule = {};
Rule.__index = Rule;

function Rule:new(o)
  o = o or {};
  o.kind = o.kind or "switch";
  setmetatable(o, self);
  return o;
end

-- Whether the rule applies now, what it serves standing: a switched off rule
-- is Rules.on's to say.
function Rule:applies(player)
  return self.when == nil or self.when(player);
end

local kept; -- while the rules are asked (Rule.round): {[resource manager] = its Rule.blueprints}, else nil

-- The blueprints of ours that stand, in the order they were built; the list is not the caller's to change. Every
-- building is looked at, 0.4-1.4 ms a call.
function Rule.blueprints(player)
  local manager = storage.resource_managers and storage.resource_managers[player.index];
  if(not manager) then return {}; end
  if(kept and kept[manager]) then return kept[manager]; end
  local result = {};
  for i, source in ipairs(manager.sources or {}) do
    if(source.blueprint and source:is_valid()) then
      result[#result + 1] = source.blueprint;
    end
  end
  if(kept) then kept[manager] = result; end
  return result;
end

-- Returns `ask(...)`, which asks rule after rule: Rule.blueprints, wanted a dozen times, is worked out once
-- meanwhile. A rule only hands out tasks: it builds nothing and takes nothing down itself.
function Rule.round(ask, ...)
  if(kept) then return ask(...); end
  kept = {};
  local result = ask(...);
  kept = nil;
  return result;
end

-- Whether a blueprint of ours that stands makes `item`.
function Rule.stands(player, item)
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, output in ipairs(blueprint.outputs) do
      if(output.type == item) then return true; end
    end
  end
  return false;
end

-- Whether a blueprint of ours that stands has a burner to fuel.
function Rule.burners(player)
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, input in ipairs(blueprint.inputs) do
      if(input.slot == "fuel") then return true; end
    end
  end
  return false;
end
