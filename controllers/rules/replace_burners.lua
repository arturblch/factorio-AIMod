require 'controllers/rules/rule'

-- the burner drills make room for the electric ones where the ore is tight (the replay takes them down too):
-- Floorplan.tight and .worth say when, BuildBlueprintTask:burners what goes
ReplaceBurners = Rule:new{name="replace_burners", where="Floorplan, BuildBlueprintTask:findPartialLocation",
  does="takes burner drills (and what stands against them) down for an electric drill column short of room on their ore"};
