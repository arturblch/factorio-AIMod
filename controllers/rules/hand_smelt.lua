require 'controllers/rules/rule'

-- smelts by hand: while waiting, and when nothing else gives the item
HandSmelt = Rule:new{name="hand_smelt", where="WaitForOutputTask:sideWork, ResourceManager",
  does="smelts by hand: while waiting, and when nothing else gives the item"};
