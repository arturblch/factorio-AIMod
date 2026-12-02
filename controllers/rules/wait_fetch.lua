require 'controllers/rules/rule'

-- while waiting for a production block, fetches what later tasks need from the map
WaitFetch = Rule:new{name="wait_fetch", where="WaitForOutputTask:sideWork",
  does="while waiting for a production block, fetches what later tasks need from the map"};
