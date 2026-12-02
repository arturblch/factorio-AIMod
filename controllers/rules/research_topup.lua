require 'controllers/rules/rule'

-- With nothing to build, tops the science machines up before one runs low.
ResearchTopup = Rule:new{name="research_topup", kind="step",
  does="with nothing to build, tops the science machines up before one runs low"};

function ResearchTopup:run(context)
  return context.supplying and context.supply(true) or nil;
end
