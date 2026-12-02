require 'controllers/rules/rule'

-- while waiting for a production block, mines the awaited item by hand
WaitMine = Rule:new{name="wait_mine", where="WaitForOutputTask:sideWork",
  does="while waiting for a production block, mines the awaited item by hand"};
