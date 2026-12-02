require 'controllers/rules/rule'

-- fuels a production block as soon as it stands
StartFuel = Rule:new{name="start_fuel", where="BuildProductionBlockTask:tick",
  does="fuels a production block as soon as it stands"};
