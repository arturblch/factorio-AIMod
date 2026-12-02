require 'controllers/rules/rule'

-- takes what production block outputs within reach hold, on the way
PickupRule = Rule:new{name="pickup", where="Pickup.sweep",
  does="takes what production block outputs within reach hold, on the way"};
