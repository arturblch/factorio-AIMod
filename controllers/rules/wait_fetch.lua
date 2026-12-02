require 'controllers/rules/rule'

-- while waiting for a blueprint, fetches what later tasks need from the map
WaitFetch = Rule:new{name="wait_fetch", where="WaitForOutputTask:sideWork",
  does="while waiting for a blueprint, fetches what later tasks need from the map"};
