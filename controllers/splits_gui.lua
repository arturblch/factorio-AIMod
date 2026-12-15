--[[
  SplitsGui: a panel at the left of the screen, as a speedrun timer: the game
  time, the map's seed and the milestones (controllers/milestone.lua) as
  splits, each with the time it was reached, the replay's and the difference.
  The milestone being worked on shows how far the game is past the replay's
  time once it is.

  The tick a milestone's research finished is kept in
  storage.milestone_ticks (tech = tick); a milestone researched before that
  was kept shows "done". Shows only: nothing of the bot reads it.
]]
SplitsGui = {};

local NAME = "aimod_splits";
local AHEAD, BEHIND = {0.4, 1, 0.4}, {1, 0.4, 0.4};

-- Ticks as "m:ss", or "h:mm:ss" from an hour on.
function SplitsGui.clock(ticks)
  local s = math.floor(ticks / 60);
  local h, m = math.floor(s / 3600), math.floor(s / 60) % 60;
  if(h > 0) then
    return string.format("%d:%02d:%02d", h, m, s % 60);
  end
  return string.format("%d:%02d", m, s % 60);
end

-- The difference to the replay as "+m:ss" / "-m:ss".
function SplitsGui.delta(ticks)
  return (ticks > 0 and "+" or "-") .. SplitsGui.clock(math.abs(ticks));
end

-- A research finished at `tick`: kept if it is a milestone's.
function SplitsGui.research_finished(tech, tick)
  if(not Milestone.get(tech)) then
    return;
  end
  storage.milestone_ticks = storage.milestone_ticks or {};
  storage.milestone_ticks[tech] = storage.milestone_ticks[tech] or tick;
end

local function label(parent, args, align)
  local element = parent.add(args);
  if(align) then
    element.style.horizontal_align = align;
    element.style.minimal_width = 56;
  end
  return element;
end

local function build(player)
  local frame = player.gui.left.add{type="frame", name=NAME, direction="vertical", caption="AIMod"};
  label(frame, {type="label", name="time", style="caption_label"});
  label(frame, {type="label", name="seed",
    caption="Seed " .. player.surface.map_gen_settings.seed});
  local splits = frame.add{type="table", name="splits", column_count=4};
  for i, caption in ipairs({"Milestone", "Time", "Replay", "+/-"}) do
    local header = label(splits, {type="label", caption=caption}, i > 1 and "right" or nil);
    header.style.font = "default-bold";
  end
  for i, milestone in ipairs(Milestone.list()) do
    local tech = prototypes.technology[milestone.tech];
    label(splits, {type="label", caption={"", "[technology=" .. milestone.tech .. "] ", tech.localised_name}});
    label(splits, {type="label", name=milestone.tech .. "/time"}, "right");
    label(splits, {type="label", caption=SplitsGui.clock(milestone.minute * 3600)}, "right");
    label(splits, {type="label", name=milestone.tech .. "/delta"}, "right");
  end
  return frame;
end

-- Builds the panel if it isn't there and brings it up to the current tick.
function SplitsGui.update(player)
  local frame = player.gui.left[NAME] or build(player);
  frame.time.caption = "Time " .. SplitsGui.clock(game.tick);
  local ticks = storage.milestone_ticks or {};
  local splits = frame.splits;
  local current = true;
  for i, milestone in ipairs(Milestone.list()) do
    local time, delta = splits[milestone.tech .. "/time"], splits[milestone.tech .. "/delta"];
    local replay = milestone.minute * 3600;
    local at = ticks[milestone.tech];
    local behind = nil;
    if(at) then
      time.caption = SplitsGui.clock(at);
      behind = at - replay;
    elseif(milestone:reached(player.force)) then
      time.caption = "done";
    elseif(current) then
      current = false;
      time.caption = "...";
      if(game.tick > replay) then behind = game.tick - replay; end
    else
      time.caption = "-";
    end
    delta.caption = behind and SplitsGui.delta(behind) or "";
    if(behind) then delta.style.font_color = behind > 0 and BEHIND or AHEAD; end
  end
end
