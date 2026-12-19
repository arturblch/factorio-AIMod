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
  worked out again once the bot has put up or taken down buildings of its own
  (WirePoles.changed, so a blueprint's poles are seen the tick it stands) or
  RECHECK ticks have passed (anything else that happens to a pole). Not by
  counting the poles every tick: a search of the whole surface goes through
  all its chunks, about 5 ms with 3000 of them (seed 4, end of the logistic stage).
]]
WirePoles = Rule:new{name="wire_poles", kind="upkeep", field=true,
  does="lays poles between the nearest two networks of ours that stand apart"};

WirePoles.RECHECK = 30;

function WirePoles.when(player)
  local surface = player.surface;
  if(not surface) then return false; end
  storage.wire_poles_check = storage.wire_poles_check or {};
  local check = storage.wire_poles_check[player.index];
  if(not check or game.tick - check.tick >= WirePoles.RECHECK) then
    check = {tick=game.tick, apart=ConnectPowerTask.pair(surface, player.force) ~= nil};
    storage.wire_poles_check[player.index] = check;
  end
  return check.apart;
end

-- A pole of ours was put up or taken down: look again at the next asking.
function WirePoles.changed()
  storage.wire_poles_check = nil;
end

function WirePoles:run(context)
  return {ConnectPowerTask:new{}};
end
