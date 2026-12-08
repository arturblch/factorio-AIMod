require 'controllers/rules/rule'

-- the whole build order laid out at once as a chip is (controllers/floorplan.lua):
-- every blueprint goes to its planned spot and every belt along its planned way
FloorplanRule = Rule:new{name="floorplan", where="MilestoneGoalTask:tick, BuildBlueprintTask:findLocation, ConnectBelts",
  does="lays the whole build order out at once, the blueprints where their belts are shortest, and builds to that plan"};

-- (the map the game starts on: not a test's lab surface)
function FloorplanRule.when(player)
  return player.surface.name == "nauvis";
end
