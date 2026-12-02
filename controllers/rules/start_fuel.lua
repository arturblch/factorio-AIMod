require 'controllers/rules/rule'

-- fuels a blueprint as soon as it stands
StartFuel = Rule:new{name="start_fuel", where="BuildBlueprintTask:tick",
  does="fuels a blueprint as soon as it stands"};
