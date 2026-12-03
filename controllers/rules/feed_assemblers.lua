require 'util'
require 'controllers/rules/rule'
-- (FeedMachineTask is loaded by MilestoneGoalTask: requiring it here would be circular)

--[[
  FeedAssemblers: with nothing to build, puts plates into the assembling
  machines of ours that make what the bot uses, once one runs low: a gear
  assembler (the science machines are fed gears from it, not hand-crafted).
  The cable and pipe machines wait: nothing of ours uses their products yet.
  A machine below `low` of an ingredient gets up to `amount`.
]]
FeedAssemblers = Rule:new{name="feed_assemblers", kind="step",
  does="with nothing to build, puts plates into the assembling machines whose products the bot uses",
  levels={low=5, amount=20}};

-- the products worth feeding a machine for
FeedAssemblers.WORTH = {["iron-gear-wheel"]=true, ["transport-belt"]=true, ["inserter"]=true,
  ["electronic-circuit"]=true};

function FeedAssemblers.when(player)
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, output in ipairs(blueprint.outputs or {}) do
      if(FeedAssemblers.WORTH[output.type]) then return true; end
    end
  end
  return false;
end

function FeedAssemblers:run(context)
  local player = context.player;
  local tasks = {};
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    local worth = false;
    for j, output in ipairs(blueprint.outputs or {}) do
      worth = worth or FeedAssemblers.WORTH[output.type];
    end
    for j, input in ipairs(worth and blueprint.inputs or {}) do
      local entity = input.slot == "input" and blueprint:entity(input.building);
      if(entity and entity.get_item_count(input.type) < self.levels.low) then
        tasks[#tasks + 1] = FeedMachineTask:new{building=blueprint.buildings[input.building], item=input.type,
          amount=self.levels.amount};
      end
    end
  end
  return #tasks > 0 and tasks or nil;
end
