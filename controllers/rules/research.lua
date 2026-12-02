require 'controllers/rules/rule'

-- Feeds the next research while something is due. Off: the bot researches
-- nothing for packs.
Research = Rule:new{name="research", kind="step",
  does="feeds the next research while something is due; off: the bot researches nothing for packs"};

function Research:run(context)
  return context.supplying and context.supply(false) or nil;
end
