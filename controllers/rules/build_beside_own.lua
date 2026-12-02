require 'controllers/rules/rule'

-- looks for a spot next to our nearest blueprint on the same ore, else around the bot
BuildBesideOwn = Rule:new{name="build_beside_own", where="BuildBlueprintTask:searchOrigin",
  does="looks for a spot next to our nearest blueprint on the same ore, else around the bot"};
