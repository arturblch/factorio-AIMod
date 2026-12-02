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

local POLE_REACH = 7;  -- a small pole's wire reaches 7.5
local POLE_STEP = 6.9;   -- the longest hop laid, a little short of it

--[[
  The poles to lay from the pole at position `from` towards position `to`
  (nil, with the reason, when there is no way): each hop goes to the free
  tile within POLE_STEP of the last pole that is nearest to `to`, until `to` is
  within POLE_REACH. Poles need no contiguous tiles, the wire jumps what lies
  between (water, a building), so this is no BeltPath search; it gives up when
  no hop gets nearer.
]]
function LayPolesTask.route(surface, from, to, force)
  local path, current = {}, from;
  for _ = 1, 40 do
    if(util.distance(current, to) <= POLE_REACH) then
      return path;
    end
    local tile = BeltPath.tile_of(current);
    local best, best_distance;
    for dx = -6, 6 do
      for dy = -6, 6 do
        local at = {x=tile.x + dx + 0.5, y=tile.y + dy + 0.5};
        if((dx ~= 0 or dy ~= 0) and util.distance(at, current) <= POLE_STEP) then
          local distance = util.distance(at, to);
          if((not best or distance < best_distance) and surface.can_place_entity{name="small-electric-pole", position=at, force=force}) then
            best, best_distance = at, distance;
          end
        end
      end
    end
    if(not best or best_distance >= util.distance(current, to) - 0.5) then
      return nil, "no hop nearer to " .. to.x .. ", " .. to.y .. " from " .. current.x .. ", " .. current.y;
    end
    path[#path + 1] = {position=best};
    current = best;
  end
  return nil, "too far";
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
  local path, reason = LayPolesTask.route(from.surface, from.position, to.position, from.force.name);
  if(not path) then
    return nil, reason;
  end
  return LayPolesTask:new{path=path};
end

--[[
  ConnectPowerTask: joins two networks of ours: the nearest pair of poles on
  different networks, poles laid between them (LayPolesTask). Done once no
  such pair is left; a pair it could not join is remembered
  (storage.power_failed, by the poles' unit numbers) and not tried again.

  Responsible for: the power line between blueprints standing apart.
  Made by: the wire_poles rule (controllers/rules/wire_poles.lua).
]]
ConnectPowerTask = Task:new()

local function pair_key(a, b)
  return math.min(a.unit_number, b.unit_number) .. ":" .. math.max(a.unit_number, b.unit_number);
end

-- The nearest two poles of ours on different networks, not a pair given up
-- on: pole, pole; nil when there is none.
function ConnectPowerTask.pair(surface, force)
  local poles = {};
  for i, pole in ipairs(surface.find_entities_filtered{force=force, type="electric-pole"}) do
    if(pole.electric_network_id) then poles[#poles + 1] = pole; end
  end
  local failed = storage.power_failed or {};
  local best_a, best_b, best_distance;
  for i = 1, #poles do
    for j = i + 1, #poles do
      local a, b = poles[i], poles[j];
      if(a.electric_network_id ~= b.electric_network_id and not failed[pair_key(a, b)]) then
        local distance = util.distance(a.position, b.position);
        if(not best_distance or distance < best_distance) then best_a, best_b, best_distance = a, b, distance; end
      end
    end
  end
  return best_a, best_b;
end

function ConnectPowerTask:achieved(args)
  if(self.failed) then return true; end
  return ConnectPowerTask.pair(args.player.surface, args.player.force) == nil;
end

function ConnectPowerTask:toString()
  return "ConnectPowerTask";
end

function ConnectPowerTask:tick(args)
  local a, b = ConnectPowerTask.pair(args.player.surface, args.player.force);
  if(not a) then return; end
  local key = pair_key(a, b);
  local task, reason = nil, "laid, yet not joined";
  if(self.last ~= key) then
    task, reason = LayPolesTask.connect(a, b);
  end
  self.last = key;
  if(not task) then
    log("No power line: " .. tostring(reason), "WARN");
    storage.power_failed = storage.power_failed or {};
    storage.power_failed[key] = true;
    self.failed = true;
    return;
  end
  args.machine:pushSingle(task);
end
