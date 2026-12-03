require 'util'
require 'controllers/rules/rule'
-- (ConnectPowerTask is loaded by MilestoneGoalTask: requiring it here would be circular)

--[[
  WirePoles: where poles of ours stand on networks that are not joined, poles
  are laid between the nearest two. A blueprint carries the poles for its own
  machines; this joins it to the rest once it stands (the rule is asked
  between the steps of the order, so not before a blueprint is built).
  Applies while two networks of ours stand apart. The search over all our poles
  is not for every tick: its answer is kept (storage.wire_poles_check) and
  worked out again once the number of our poles changes or RECHECK ticks
  have passed, so a blueprint's poles are seen the tick it stands.
]]
WirePoles = Rule:new{name="wire_poles", kind="upkeep",
  does="lays poles between the nearest two networks of ours that stand apart"};

WirePoles.RECHECK = 30;

function WirePoles.when(player)
  local surface = player.surface;
  if(not surface) then return false; end
  local poles = surface.count_entities_filtered{force=player.force, type="electric-pole"};
  storage.wire_poles_check = storage.wire_poles_check or {};
  local check = storage.wire_poles_check[player.index];
  if(not check or check.poles ~= poles or game.tick - check.tick >= WirePoles.RECHECK) then
    check = {tick=game.tick, poles=poles, apart=ConnectPowerTask.pair(surface, player.force) ~= nil};
    storage.wire_poles_check[player.index] = check;
  end
  return check.apart;
end

function WirePoles:run(context)
  return {ConnectPowerTask:new{}};
end
