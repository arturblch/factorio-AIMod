require 'controllers/rules/rule'

-- No research whose pack a production block still ahead in the order will make.
ResearchAfterBlock = Rule:new{name="research_after_block", where="BuildOrderTask.step",
  does="no research whose pack a production block still ahead in the order will make"};
