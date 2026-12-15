require 'controllers/rules/rule'

--[[
  TakeAutomated: what a machine of ours makes is taken from it, as much as it
  holds, and only the rest is crafted by hand. Without it a blueprint is asked
  for a hand-craftable item only when it holds all that is lacking: the gear
  assemblers held ten each while the bot crafted gears 15 at a time for the red
  science machine. Fewer than `least` in the best machine is not worth the
  walk: they are crafted.
]]
TakeAutomated = Rule:new{name="take_automated", where="ResourceManager:best_resource_source",
  does="what a machine of ours makes is taken from it, as much as it holds, before the rest is hand-crafted",
  levels={least=5}};
