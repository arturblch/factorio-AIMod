require 'controllers/rules/rule'

-- A refuel round (Refuel) whose coal our production blocks and the inventory
-- don't cover puts in a little, mined by hand. A speedrun fuels its whole
-- burner opening with some 220 coal.
RefuelLittleByHand = Rule:new{name="refuel_little_by_hand", where="Refuel:run",
  does="a round whose coal our production blocks and the inventory don't cover puts in a little, mined by hand",
  levels={low=2, below=3, amount=5}};
