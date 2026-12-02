require 'task'
require 'util'
require 'util/logger'
require 'util/belt_path'
require 'controllers/tasks/gatherResourcesTask'
require 'controllers/tasks/build_building_task'

--[[
  LayBeltTask: lays a belt line, tile by tile along a path (util/belt_path.lua),
  so that what one building drops on its first tile reaches the tile another
  building picks from. Gets the belts first (GatherResourceTask), then has each
  tile built in turn (BuildBuildingTask: the area cleared, the walk, the
  placing). A tile that already holds a belt of ours is turned to face the
  way the path goes. Gives up when a tile can't be built after a few tries.

  Responsible for: the belts between two buildings, nothing else: the
  buildings, and whatever puts the products on the first tile, are the
  blueprints'.
  Made by: LayBeltTask.connect (from the entities to join), which a stage
  of the build order is to call (not in blueprints/orders.lua yet).

   - path: {{position={x=, y=}, direction=}, ...} the belts, first to last
   - tries: {index = n} how often a tile was built and did not stand
   - failed: true once given up
]]
LayBeltTask = Task:new()
local log = Logger.makeLogger("LayBeltTask");

local BATCH = 20;     -- belts got in one go
local MAX_TRIES = 3;  -- builds of one tile before giving up

-- The belt of ours standing on `step`'s tile, or nil.
local function belt_at(surface, step)
  local p = step.position;
  return surface.find_entities_filtered{name="transport-belt", area={{p.x - 0.4, p.y - 0.4}, {p.x + 0.4, p.y + 0.4}}}[1];
end

-- The index of the first tile that holds no belt facing the right way, or nil.
-- A belt facing another way is turned on the way.
function LayBeltTask:first_left(surface)
  for i, step in ipairs(self.path) do
    local belt = belt_at(surface, step);
    if(belt and belt.direction ~= step.direction) then
      belt.direction = step.direction;
    end
    if(not belt) then
      return i;
    end
  end
  return nil;
end

-- How many tiles still have no belt.
function LayBeltTask:remaining(surface)
  local count = 0;
  for i, step in ipairs(self.path) do
    if(not belt_at(surface, step)) then count = count + 1; end
  end
  return count;
end

function LayBeltTask:achieved (args)
  return self.failed == true or self:first_left(args.player.surface) == nil;
end

function LayBeltTask:toString()
  return "LayBeltTask - " .. #self.path .. " belts";
end

-- The belts still to place, as a total (see Task:needs).
function LayBeltTask:needs (args)
  if(self.failed) then return nil; end
  return {["transport-belt"] = self:remaining(args.player.surface)};
end

function LayBeltTask:tick (args)
  local player = args.player;
  local index = self:first_left(player.surface);
  if(not index) then
    return;
  end
  self.tries = self.tries or {};
  if((self.tries[index] or 0) >= MAX_TRIES) then
    log("Can't lay a belt at " .. self.path[index].position.x .. ", " .. self.path[index].position.y .. ", giving up", "WARN");
    self.failed = true;
    return;
  end
  local have = player.get_main_inventory().get_item_count("transport-belt");
  if(have < 1) then
    -- GatherResourceTask's qty is the total wanted in the inventory
    args.machine:pushSingle(GatherResourceTask:new{type="transport-belt", qty=math.min(self:remaining(player.surface), BATCH)});
    return;
  end
  self.tries[index] = (self.tries[index] or 0) + 1;
  local step = self.path[index];
  args.machine:pushSingle(BuildBuildingTask:new{type="transport-belt", position=step.position, direction=step.direction});
end

--[[
  The task to lay the belt line from where `source` drops to where `target`
  picks from (BeltPath.ends: a mining drill or inserter, and an inserter), or
  nil with the reason when there is none: an end that is no such entity, or no
  way between them.
]]
function LayBeltTask.connect(source, target)
  local start, goal = BeltPath.ends(source, target);
  if(not start) then
    return nil, goal; -- the reason
  end
  local path = BeltPath.find(source.surface, start, goal, source.force.name);
  if(not path) then
    return nil, "no way for a belt from " .. start.x .. ", " .. start.y .. " to " .. goal.x .. ", " .. goal.y;
  end
  return LayBeltTask:new{path=path};
end
