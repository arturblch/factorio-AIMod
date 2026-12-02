--[[
  Rule: the base of the rules (controllers/rules/*.lua, listed by
  controllers/rules.lua). A rule is a named decision of the bot, one file each:

   - name: what `-Off` of tools/run-headless.ps1 calls it
   - kind: "upkeep" and "step" rules are asked by BuildOrderTask (`run(context)`
     gives tasks or nil); a "switch" rule is asked for where its behaviour
     lives (`where`)
   - does: what it does
   - when: (optional) `when(player)` says whether it applies now; without, always
   - levels: (optional) numbers the rule works by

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

-- The production blocks of ours that stand.
function Rule.production_blocks(player)
  local manager = storage.resource_managers and storage.resource_managers[player.index];
  local result = {};
  for i, source in ipairs(manager and manager.sources or {}) do
    if(source.production_block and source:is_valid()) then
      result[#result + 1] = source.production_block;
    end
  end
  return result;
end

-- Whether a production block of ours that stands makes `item`.
function Rule.stands(player, item)
  for i, production_block in ipairs(Rule.production_blocks(player)) do
    for j, output in ipairs(production_block.outputs) do
      if(output.type == item) then return true; end
    end
  end
  return false;
end

-- Whether a production block of ours that stands has a burner to fuel.
function Rule.burners(player)
  for i, production_block in ipairs(Rule.production_blocks(player)) do
    for j, input in ipairs(production_block.inputs) do
      if(input.slot == "fuel") then return true; end
    end
  end
  return false;
end
