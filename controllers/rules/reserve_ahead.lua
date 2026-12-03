require 'controllers/rules/rule'
require 'util/logger'
-- (BuildBlueprintTask, BlueprintLibrary and MilestoneGoalTask are used at run
-- time only: requiring them here would be circular)

local log = Logger.makeLogger("ReserveAhead");

--[[
  ReserveAhead: the shore the next power blueprints of the plan will take is
  held for them. When a power blueprint (boilers and engines by the water)
  picks its spot, the next `ahead` power blueprints of the plan's chain (later
  stages and milestones included) are placed in thought, each where it would
  go: the blueprint takes the nearest spot that leaves as many of them a place
  as there are without it. Once it has its spot, the coming ones are placed
  with it standing and
  held in storage.reserved[player.index] until the next power blueprint picks
  its spot: every other blueprint keeps off them meanwhile (the assemblers and
  labs that go next to our poles took the shore a later power row needed). A
  coming one with no place at all holds nothing. Only power blueprints for
  now; poles laid between networks (ConnectPowerTask) don't look at it.
]]
ReserveAhead = Rule:new{name="reserve_ahead", where="BuildBlueprintTask:findLocation",
  does="a power blueprint keeps the shore the next ones of the plan will take free of other blueprints",
  levels={ahead=2, tries=5}};

-- The boxes in play during a search, not kept: the spots placed in thought.
-- `planning`: only these count, not those held in storage.
local trial, planning = {}, false;

-- The tiles a blueprint at `position` covers, as a box of tile centers.
function ReserveAhead.box(blueprint, position)
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge;
  for i, item in pairs(blueprint.geometry) do
    local x, y = position.x + item.position.x, position.y + item.position.y;
    x0, x1 = math.min(x0, x), math.max(x1, x);
    y0, y1 = math.min(y0, y), math.max(y1, y);
  end
  return {name=blueprint.name, x0=x0, y0=y0, x1=x1, y1=y1, x=position.x, y=position.y};
end

-- The boxes held for `player`'s coming blueprints.
function ReserveAhead.held(player)
  return storage.reserved and storage.reserved[player.index] or {};
end

local function inside(box, x, y)
  return x >= box.x0 - 0.5 and x <= box.x1 + 0.5 and y >= box.y0 - 0.5 and y <= box.y1 + 0.5;
end

-- Whether the tile with its center at (x, y) is held for a blueprint other
-- than one named `name`.
function ReserveAhead.covers(player, x, y, name)
  for i, box in ipairs(trial) do
    if(inside(box, x, y)) then
      return true;
    end
  end
  if(planning) then
    return false;
  end
  for i, box in ipairs(ReserveAhead.held(player)) do
    if(box.name ~= name and inside(box, x, y)) then
      return true;
    end
  end
  return false;
end

-- The plan being played: the order of the MilestoneGoalTask on the stack.
local function plan(player)
  local machine = storage.goal_machines and storage.goal_machines[player.index];
  local entry = machine and machine.goals;
  while(entry ~= nil) do
    if(type(entry.current.order) == "string") then
      return entry.current.order;
    end
    entry = entry.next;
  end
  return AIMod.DEFAULT_ORDER;
end

-- The next `ahead` power blueprints of the plan's whole chain once one named
-- `name` is built: those of the chain less as many of each name as stand and
-- this one.
function ReserveAhead.coming(player, name)
  local built = {[name] = 1};
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    built[blueprint.name] = (built[blueprint.name] or 0) + 1;
  end
  local result = {};
  for i, entry in ipairs(MilestoneGoalTask.queue(plan(player))) do
    local blueprint = BlueprintLibrary.get(entry);
    if(blueprint and blueprint.power) then
      if((built[entry] or 0) > 0) then
        built[entry] = built[entry] - 1;
      elseif(#result < ReserveAhead.levels.ahead) then
        result[#result + 1] = entry;
      end
    end
  end
  return result;
end

-- Whether `task`'s spot is to be picked by ReserveAhead.choose.
function ReserveAhead.wants(player, task)
  return not planning and task.blueprint.power == true and Rules.on(player, "reserve_ahead");
end

-- The boxes of `names` placed in thought one after the other, each keeping
-- off those of `trial` and those placed before it (no place: left out).
local function place(player, names)
  local boxes = {};
  for i, name in ipairs(names) do
    local blueprint = BlueprintLibrary.get(name);
    local position = BuildBlueprintTask:new{blueprint=blueprint}:findLocation(player);
    if(position) then
      local box = ReserveAhead.box(blueprint, position);
      boxes[#boxes + 1] = box;
      trial[#trial + 1] = box;
    end
  end
  return boxes;
end

-- The spot of `task`'s blueprint (BuildBlueprintTask:findLocation): the
-- nearest that leaves as many of the coming power blueprints a place as there
-- are now; of `tries` spots none does: the one of them leaving the most (the
-- nearest among equals). The coming ones are then held where they go with it
-- standing.
function ReserveAhead.choose(player, task)
  local names = ReserveAhead.coming(player, task.blueprint.name);
  local ok, result = pcall(function()
    planning, trial = true, {};
    local room = #place(player, names);
    local tries, best, fitted = 0, nil, false;
    task.accept = function(position)
      if(tries >= ReserveAhead.levels.tries) then
        return true; -- (the best of those tried is taken instead)
      end
      trial = {ReserveAhead.box(task.blueprint, position)};
      local count = #place(player, names);
      trial = {};
      if(not best or count > best.count) then
        best = {position=position, count=count};
      end
      fitted = count >= room;
      if(not fitted) then
        tries = tries + 1;
      end
      return fitted;
    end;
    trial = {};
    local position = task:findLocation(player);
    task.accept = nil;
    if(not fitted and best) then
      -- none of the spots tried leaves them all room: the one leaving the most
      position = best.position;
    end
    if(tries > 0) then
      log(task.blueprint.name .. ": " .. tries .. " spots left a coming power blueprint no room", "INFO");
    end
    if(position) then
      trial = {ReserveAhead.box(task.blueprint, position)};
      local boxes = place(player, names);
      storage.reserved = storage.reserved or {};
      storage.reserved[player.index] = boxes;
      local told = {};
      for i, box in ipairs(boxes) do told[i] = box.name .. " at " .. box.x .. ", " .. box.y; end
      if(#told > 0) then
        log("Held for what comes after " .. task.blueprint.name .. ": " .. table.concat(told, "; "), "INFO");
      end
    end
    return position;
  end);
  trial, planning = {}, false;
  task.accept = nil; -- (no function may stay in storage)
  if(not ok) then
    error(result);
  end
  return result;
end
