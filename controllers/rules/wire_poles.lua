require 'util'
require 'controllers/rules/rule'
-- (ConnectPowerTask is loaded by MilestoneGoalTask: requiring it here would be circular)

--[[
  WirePoles: where poles of ours stand on networks that are not joined, poles
  are laid between the nearest two. A blueprint carries the poles for its own
  machines; this joins it to the rest once it stands (the rule is asked
  between the steps of the order, so not before a blueprint is built).
  Applies on every thirtieth tick while two networks of ours stand apart (a
  search over all our poles is not for every tick).
]]
WirePoles = Rule:new{name="wire_poles", kind="upkeep",
  does="lays poles between the nearest two networks of ours that stand apart"};

function WirePoles.when(player)
  if(game.tick % 30 ~= 0 or not player.surface) then return false; end
  return ConnectPowerTask.pair(player.surface, player.force) ~= nil;
end

function WirePoles:run(context)
  return {ConnectPowerTask:new{}};
end
