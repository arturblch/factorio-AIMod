require 'controllers/rules/rule'
require 'util/logger'

local log = Logger.makeLogger("Preempt");

--[[
  Preempt: the upkeep rules are asked whenever the order's task (a StageTask or
  MilestoneGoalTask) is on top, which is between two steps. A step can take
  minutes (gathering ore for a blueprint: walk, mine, walk), and meanwhile a
  burner can go out. Every `every` ticks this asks the upkeep rules that say
  they are urgent (a rule's `urgent(player)`, Refuel: a burner about to go
  out) and puts the first one's tasks on top of whatever runs. The task they
  interrupt is told so (Task:interrupt: the character stops walking and mining)
  and carries on from the world as it finds it once they are done, as every
  task does after its sub-tasks.

  What the tasks below still want (GoalMachine:needs) is reserved: the rule
  gets it as `context.reserved` and leaves it be (Refuel gathers that much more
  coal rather than burn a blueprint's first fuel).

  The rest of the upkeep waits for the step to end. A task that need not end
  (`open_ended`, ResearchTask) would keep it waiting for good, so with one on
  the stack all the upkeep rules are asked once they last had nothing to do
  `starved` ticks ago or more (storage.upkeep_done, noted here and by
  MilestoneGoalTask.upkeep), round after round until they have nothing again:
  the first rule with tasks wins, and those behind it get their turn too.

  No interruption above another: none while an upkeep task (MilestoneGoalTask.upkeep
  marks them) or an interrupted task is on the stack; none while the order's
  task is on top, which asks the rules itself.
]]
Preempt = Rule:new{name="preempt", where="AIMod.tick_bot",
  does="an urgent upkeep rule interrupts the step that runs, every `every` ticks, and any of them a research step after `starved`",
  levels={every=60, starved=7200}};

-- Whether something of the stack keeps out another interruption.
local function blocked(machine)
  local entry = machine.goals;
  if(not entry or entry.current.decides_upkeep) then
    return true;
  end
  while(entry ~= nil) do
    -- `== true`: MilestoneGoalTask, at the bottom of every stack, has a
    -- function named upkeep, which blocked every interruption until
    -- 2026-12-05 (Preempt never fired in a game)
    if(entry.current.upkeep == true or entry.current.interrupted == true) then
      return true;
    end
    entry = entry.next;
  end
  return false;
end

Preempt.blocked = blocked;

-- Notes that the upkeep rules had nothing to do now.
function Preempt.done(player)
  storage.upkeep_done = storage.upkeep_done or {};
  storage.upkeep_done[player.index] = game.tick;
end

-- Whether a task that need not end has kept the upkeep waiting for `starved` ticks.
local function starved(player, machine)
  local entry = machine.goals;
  while(entry ~= nil and not entry.current.open_ended) do entry = entry.next; end
  if(entry == nil) then
    return false;
  end
  local at = storage.upkeep_done and storage.upkeep_done[player.index];
  if(not at) then
    Preempt.done(player); -- (a save of before it was noted: the wait starts now)
    return false;
  end
  return game.tick - at >= Preempt.levels.starved;
end

-- Every `every` ticks: Preempt.now.
function Preempt.tick(player, machine)
  return game.tick % Preempt.levels.every == 0 and Preempt.now(player, machine);
end

-- Puts the tasks of the first urgent upkeep rule, or of the first one with any
-- when the upkeep is starved, on top of `machine`'s stack, the task on top
-- interrupted. True when it did.
function Preempt.now(player, machine)
  if(not Rules.on(player, "preempt") or blocked(machine)) then
    return false;
  end
  local args = {player=player, machine=machine};
  local context = {player=player, reserved=machine:needs(args)};
  local tasks, why = Rules.urgent(context), "";
  if(not tasks and starved(player, machine)) then
    tasks, why = Rules.run("upkeep", context), " (upkeep kept waiting)";
    if(not tasks or #tasks == 0) then
      Preempt.done(player);
      return false;
    end
  end
  if(not tasks) then
    return false;
  end
  local top = machine.goals.current;
  top:interrupt(args);
  top.interrupted = true;
  for i, task in ipairs(tasks) do task.upkeep = true; end
  log("Interrupting " .. (top.toString and top:toString() or "a task") .. " for " .. #tasks .. " upkeep tasks" .. why, "INFO");
  machine:pushStart(tasks);
  return true;
end
