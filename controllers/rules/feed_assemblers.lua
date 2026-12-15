require 'util'
require 'controllers/rules/rule'
-- (FeedMachineTask is loaded by MilestoneGoalTask: requiring it here would be circular)

--[[
  FeedAssemblers: with nothing to build, puts plates into the assembling
  machines of ours that make what the bot uses, once one runs low: a gear
  assembler (the science machines are fed gears from it, not hand-crafted).
  The cable and pipe machines wait: nothing of ours uses their products yet.
  What a machine takes from a belt (`line` inputs) it gets by hand only while
  no line really brings it (ConnectBelts.supplied: joined, and the machine holds some).
  A machine below `low` of an ingredient gets up to `amount`.
]]
FeedAssemblers = Rule:new{name="feed_assemblers", kind="step",
  does="with nothing to build, puts plates into the assembling machines whose products the bot uses",
  levels={low=5, amount=20}};

-- the products worth feeding a machine for
FeedAssemblers.WORTH = {["iron-gear-wheel"]=true, ["transport-belt"]=true, ["inserter"]=true,
  ["electronic-circuit"]=true, ["plastic-bar"]=true};

-- Whether the bot uses what `blueprint` makes: a product worth it, or packs
-- for our labs (a red science unit: its gear machine is fed here, its science
-- machine by ResearchTask, which knows how many packs are due).
function FeedAssemblers.worth(blueprint)
  for j, output in ipairs(blueprint.outputs or {}) do
    if(FeedAssemblers.WORTH[output.type]) then return true; end
  end
  return blueprint.packs ~= nil and blueprint.ports ~= nil;
end

-- Whether building `index` of `blueprint` makes a pack its labs take.
local function makes_packs(blueprint, index)
  local recipe = blueprint.buildings[index].recipe;
  for i, pack in ipairs(blueprint.packs or {}) do
    if(pack == recipe) then return true; end
  end
  return false;
end

function FeedAssemblers.when(player)
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    if(FeedAssemblers.worth(blueprint)) then return true; end
  end
  return false;
end

function FeedAssemblers:run(context)
  local player = context.player;
  local tasks = {};
  local seen = {}; -- (the lines looked up once a round, ConnectBelts.fed)
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    local worth = FeedAssemblers.worth(blueprint);
    for j, input in ipairs(worth and blueprint.inputs or {}) do
      -- what a line brings once it is laid, the bot no longer carries (asked last: it walks the belts)
      local entity = input.slot == "input" and not makes_packs(blueprint, input.building) and
        blueprint:entity(input.building);
      if(entity and entity.get_item_count(input.type) < self.levels.low and
          not ConnectBelts.supplied(player, blueprint, input, seen)) then
        tasks[#tasks + 1] = FeedMachineTask:new{building=blueprint.buildings[input.building], item=input.type,
          amount=self.levels.amount};
      end
    end
  end
  return #tasks > 0 and tasks or nil;
end
