require 'controllers/rules/rule'

-- looks for a spot next to our nearest production block on the same ore, else around the bot
BuildBesideOwn = Rule:new{name="build_beside_own", where="BuildProductionBlockTask:searchOrigin",
  does="looks for a spot next to our nearest production block on the same ore, else around the bot"};
