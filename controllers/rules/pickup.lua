require 'controllers/rules/rule'

-- takes what blueprint outputs within reach hold, on the way
PickupRule = Rule:new{name="pickup", where="Pickup.sweep",
  does="takes what blueprint outputs within reach hold, on the way"};
