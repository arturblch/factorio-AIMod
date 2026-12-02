require 'controllers/rules/rule'

-- No research whose pack a blueprint still ahead in the order will make.
ResearchAfterBlueprint = Rule:new{name="research_after_blueprint", where="MilestoneGoalTask.step",
  does="no research whose pack a blueprint still ahead in the order will make"};
