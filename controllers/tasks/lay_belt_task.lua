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
  LayPolesTask is the same for electric poles along a path, to wire a blueprint
  to the power of ours (LayPolesTask.connect).
  Made by: LayBeltTask.connect (from the entities to join), which a stage
  of the build order is to call (not in blueprints/orders.lua yet).

   - path: {{position={x=, y=}, direction=}, ...} the belts, first to last
   - type: the entity laid ("transport-belt", for LayPolesTask a pole)
   - tries: {index = n} how often a tile was built and did not stand
   - failed: true once given up
]]
LayBeltTask = Task:new{type="transport-belt"}
local log = Logger.makeLogger("LayBeltTask");

local BATCH = 20;     -- belts got in one go
local MAX_TRIES = 3;  -- builds of one tile before giving up

-- The belt (or pole) of ours standing on `step`'s tile, or nil.
local function belt_at(surface, step, name)
  local p = step.position;
  return surface.find_entities_filtered{name=name, area={{p.x - 0.4, p.y - 0.4}, {p.x + 0.4, p.y + 0.4}}}[1];
end

-- The index of the first tile that holds no belt facing the right way, or nil.
-- A belt facing another way is turned on the way.
function LayBeltTask:first_left(surface)
  for i, step in ipairs(self.path) do
    local belt = belt_at(surface, step, self.type);
    if(belt and step.direction and belt.direction ~= step.direction) then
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
    if(not belt_at(surface, step, self.type)) then count = count + 1; end
  end
  return count;
end

function LayBeltTask:achieved (args)
  return self.failed == true or self:first_left(args.player.surface) == nil;
end

function LayBeltTask:toString()
  return "LayBeltTask - " .. #self.path .. " " .. self.type;
end

-- The belts still to place, as a total (see Task:needs).
function LayBeltTask:needs (args)
  if(self.failed) then return nil; end
  return {[self.type] = self:remaining(args.player.surface)};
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
  local have = player.get_main_inventory().get_item_count(self.type);
  if(have < 1) then
    -- GatherResourceTask's qty is the total wanted in the inventory
    args.machine:pushSingle(GatherResourceTask:new{type=self.type, qty=math.min(self:remaining(player.surface), BATCH)});
    return;
  end
  self.tries[index] = (self.tries[index] or 0) + 1;
  local step = self.path[index];
  args.machine:pushSingle(BuildBuildingTask:new{type=self.type, position=step.position, direction=step.direction});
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

--[[
  LayPolesTask: small electric poles along a path, no more than `reach` tiles
  apart, so that the game wires each to the one before it. A path from
  BeltPath.find is thinned out to the poles the reach asks for.
]]
LayPolesTask = LayBeltTask:new{type="small-electric-pole"}

local POLE_REACH = 7; -- a small pole's wire reaches 7.5

-- The poles along `path` (BeltPath.find's tiles), laid from the pole at `from`
-- (a position) to the one at `to`: a tile gets a pole when the next point
-- (the next tile, or `to` after the last) would be beyond POLE_REACH of the
-- last pole.
function LayPolesTask.thin(path, from, to)
  local result, last = {}, from;
  for i, step in ipairs(path) do
    local ahead = path[i + 1] and path[i + 1].position or to;
    if(util.distance(ahead, last) > POLE_REACH) then
      result[#result + 1] = {position=step.position};
      last = step.position;
    end
  end
  return result;
end

-- The free tile (corner) next to `position` nearest to `toward`, or nil.
local function free_neighbour(surface, position, toward)
  local best, best_distance;
  local tile = BeltPath.tile_of(position);
  for dx = -1, 1 do
    for dy = -1, 1 do
      local at = {x=tile.x + dx + 0.5, y=tile.y + dy + 0.5};
      if((dx ~= 0 or dy ~= 0) and surface.can_place_entity{name="small-electric-pole", position=at, force="player"}) then
        local distance = util.distance(at, toward);
        if(not best or distance < best_distance) then best, best_distance = {x=tile.x + dx, y=tile.y + dy}, distance; end
      end
    end
  end
  return best;
end

--[[
  The task to wire pole `to` to pole `from` (entities): poles between them, or
  nil with the reason when the way is blocked. Nil with reason "wired" when
  they already reach one another.
]]
function LayPolesTask.connect(from, to)
  if(util.distance(from.position, to.position) <= POLE_REACH) then
    return nil, "wired";
  end
  local surface = from.surface;
  local start = free_neighbour(surface, from.position, to.position);
  local goal = free_neighbour(surface, to.position, from.position);
  local path = start and goal and BeltPath.find(surface, start, goal, from.force.name);
  if(not path) then
    return nil, "no way for poles from " .. from.position.x .. ", " .. from.position.y;
  end
  return LayPolesTask:new{path=LayPolesTask.thin(path, from.position, to.position)};
end

--[[
  ConnectPowerTask: wires the pole standing at `position` to a network of ours
  that it is not joined to yet: the nearest such pole, poles laid between
  (LayPolesTask). Done once no pole of ours on another network is left, or
  when the way is blocked (failed).

  Responsible for: the power line to a blueprint built away from our poles.
  Made by: BuildBlueprintTask, after a powered blueprint on ore.
]]
ConnectPowerTask = Task:new()

-- The pole at `position` and the nearest pole of ours on another network.
function ConnectPowerTask:poles(surface)
  local mine = surface.find_entities_filtered{name="small-electric-pole", position=self.position, radius=1}[1];
  if(not mine) then return nil; end
  local best, best_distance;
  for i, pole in ipairs(surface.find_entities_filtered{force=mine.force, type="electric-pole"}) do
    if(pole.electric_network_id and pole.electric_network_id ~= mine.electric_network_id) then
      local distance = util.distance(pole.position, mine.position);
      if(not best or distance < best_distance) then best, best_distance = pole, distance; end
    end
  end
  return mine, best;
end

function ConnectPowerTask:achieved(args)
  if(self.failed) then return true; end
  local mine, other = self:poles(args.player.surface);
  return mine == nil or other == nil;
end

function ConnectPowerTask:toString()
  return "ConnectPowerTask - " .. self.position.x .. ", " .. self.position.y;
end

function ConnectPowerTask:tick(args)
  self.tries = (self.tries or 0) + 1;
  if(self.tries > 3) then
    log("Can't wire the pole at " .. self.position.x .. ", " .. self.position.y .. ", giving up", "WARN");
    self.failed = true;
    return;
  end
  local mine, other = self:poles(args.player.surface);
  local task, reason = LayPolesTask.connect(other, mine);
  if(not task) then
    log("No power line: " .. tostring(reason), "WARN");
    self.failed = true;
    return;
  end
  args.machine:pushSingle(task);
end
