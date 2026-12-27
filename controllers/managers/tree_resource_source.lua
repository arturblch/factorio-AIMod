require 'resource_source';

require 'controllers/tasks/mine_entity_task'

-- Anything that is mined by hand as a whole entity: trees, but also rocks.
TreeResourceSource = ResourceSource:new();

-- {type=type, qty=#, player=player, machine=GoalMachine}
function TreeResourceSource:gather(opts)
  opts.machine:pushSingle(MineEntityTask:new{entity=self.entity});
end
