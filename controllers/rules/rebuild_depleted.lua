require 'controllers/rules/rule'
-- (RebuildBlueprintTask is loaded by control.lua: requiring it here would be circular)

--[[
  RebuildDepleted: a blueprint one of whose drills has no ore left in its
  mining area stops counting as ours (Blueprint:isOperational: no refuelling,
  no taking its output), and the stage that built it is short of its result.
  It is taken down and built anew where the ore is (RebuildBlueprintTask).

  Applies once ore ran out somewhere (the game's on_resource_depleted, which
  only notes the tick in storage.ore_depleted) and `settle` ticks have passed,
  so the drills see the tile gone; the note is cleared once no blueprint of
  ours is out of ore.
]]
RebuildDepleted = Rule:new{name="rebuild_depleted", kind="upkeep",
  does="moves a blueprint whose drill ran out of ore to where the ore is",
  levels={settle=60}};

function RebuildDepleted.when(player)
  local at = storage.ore_depleted;
  return at ~= nil and game.tick >= at + RebuildDepleted.levels.settle;
end

-- Whether a drill of the placed `blueprint` has no ore left to mine; of a
-- partial one, whether none of its drills has (the rest work on).
function RebuildDepleted.depleted(surface, blueprint)
  local drills, spent = 0, 0;
  for i, building in ipairs(blueprint.buildings) do
    local entity = blueprint:entity(i);
    if(entity and entity.type == "mining-drill") then
      drills = drills + 1;
      if(surface.count_entities_filtered{area=entity.mining_area, type="resource", limit=1} == 0) then
        spent = spent + 1;
      end
    end
  end
  if(blueprint.partial) then
    return drills > 0 and spent == drills;
  end
  return spent > 0;
end

function RebuildDepleted:run(context)
  local player = context.player;
  local manager = storage.resource_managers[player.index];
  local passed;
  for i, source in ipairs(manager and manager.sources or {}) do
    local blueprint = source.blueprint;
    if(blueprint and blueprint:allPlaced() and RebuildDepleted.depleted(player.surface, blueprint)) then
      if(not RebuildBlueprintTask.left_alone(blueprint)) then
        return {RebuildBlueprintTask:new{blueprint=blueprint}};
      end
      passed = true; -- (can't be walked to: asked again later)
    end
  end
  if(passed) then return nil; end
  storage.ore_depleted = nil;
  return nil;
end
