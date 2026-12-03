require 'controllers/rules/rule'
require 'util/logger'

local log = Logger.makeLogger("JamTimeout");

--[[
  JamTimeout: a step of the order that holds the same task on top for
  `minutes` is jammed (a craft that waits for ever, a walk round and round, a
  wait on a blueprint that never fills). The tasks above the order's task (the
  StageTask or MilestoneGoalTask) are dropped, each told so (Task:abort: a
  BuildBlueprintTask takes its ghosts away), and the order goes on with its
  next step. Nothing is given up for good: the blueprint's entry counts as
  started, so the stage passes it over, but a later entry of the same name is
  still built; a research is asked for again (and may jam again). Without it
  the bot stood there until the scenario's stall check ended the run.

  The order's own task on top is no jam: it waits for a stage's needs or the
  labs, and does the upkeep meanwhile.
]]
JamTimeout = Rule:new{name="jam_timeout", where="AIMod.tick_bot",
  does="drops the step whose task stays on top for `minutes`, and the order goes on",
  levels={minutes=10}};

-- Watches `machine`'s top task; drops the step once it has been on top too
-- long. True when it did.
function JamTimeout.tick(player, machine)
  local top = machine.goals and machine.goals.current;
  if(top ~= machine.jam_top) then
    machine.jam_top, machine.jam_since = top, game.tick;
    return false;
  end
  if(not top or top.decides_upkeep or game.tick - machine.jam_since < JamTimeout.levels.minutes * 3600
      or not Rules.on(player, "jam_timeout")) then
    return false;
  end
  local order = machine.goals;
  while(order ~= nil and not order.current.decides_upkeep) do order = order.next; end
  if(not order) then
    return false; -- no order below: nothing to go on with
  end
  local args = {player=player, machine=machine};
  local dropped, entry = {}, machine.goals;
  while(entry ~= order) do
    dropped[#dropped + 1] = entry.current.toString and entry.current:toString() or "a task";
    entry.current:abort(args);
    entry = entry.next;
  end
  log("Jammed for " .. JamTimeout.levels.minutes .. " min, dropping: " .. table.concat(dropped, " < "), "WARN");
  machine.goals = entry;
  machine.jam_top, machine.jam_since = entry.current, game.tick;
  return true;
end
