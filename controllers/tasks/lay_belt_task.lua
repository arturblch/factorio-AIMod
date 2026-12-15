require 'task'
require 'util'
require 'util/logger'
require 'controllers/tasks/gatherResourcesTask'
require 'controllers/tasks/build_building_task'

--[[
  LayBeltTask: lays a belt line, tile by tile along a path (the plan's net or a
  Router's), from one blueprint's end to another's head. Gets the belts first (GatherResourceTask), then has each
  tile built in turn (BuildBuildingTask: the area cleared, the walk, the
  placing). A tile that already holds a belt of ours is turned to face the
  way the path goes. Gives up when a tile can't be built after a few tries.

  Responsible for: the belts between two buildings, nothing else: the
  buildings, and whatever puts the products on the first tile, are the
  blueprints'.
  LayPolesTask is the same for electric poles along a path, to wire a blueprint
  to the power of ours (LayPolesTask.connect).
  Made by: the connect_belts rule.

   - path: {{position={x=, y=}, direction=}, ...} the belts, first to last; a
     step with type="underground-belt" and belt_end="input"|"output" is an end of
     an underground pair (Router), both facing the way the items go; a step with
     type="splitter" and replaces={x=, y=} (a tile's centre) is a splitter put
     where a belt of ours runs (a branch off the coal bus)
   - type: the entity laid ("transport-belt", for LayPolesTask a pole)
   - tries: {index = n} how often a tile was built and did not stand
   - failed: true once given up
   - line: (optional) the unit number a pipe line is for, told in storage.pipes_broke when it ends
  A tile given up on (a biter stands there) is a bad spot for a while: lines
  planned meanwhile keep off it (LayBeltTask.bad), and whoever wanted the
  line plans the rest of it later (connect_pipes, ConnectPowerTask).
]]
LayBeltTask = Task:new{type="transport-belt"}
local log = Logger.makeLogger("LayBeltTask");

local BATCH = 20;     -- belts got in one go
local MAX_TRIES = 3;  -- builds of one tile before giving up

LayBeltTask.BAD_FOR = 36000; -- ticks a tile a line broke off at is kept off

-- Whether a line broke off at the tile of `x`, `y` not long ago.
function LayBeltTask.bad(x, y)
  local spots = storage.bad_spots;
  local till = spots and spots[math.floor(x) .. "," .. math.floor(y)];
  return till ~= nil and game.tick < till;
end

-- The belt (or pole, or the underground end) of ours standing on `step`'s tile, or nil.
local function belt_at(surface, step, name)
  local p = step.position;
  local found = surface.find_entities_filtered{name=step.type or name, area={{p.x - 0.4, p.y - 0.4}, {p.x + 0.4, p.y + 0.4}}}[1];
  if(found and step.belt_end and found.belt_to_ground_type ~= step.belt_end) then
    return nil;
  end
  return found;
end

-- The index of the first tile that holds no belt facing the right way, or nil.
-- A belt facing another way is turned on the way.
function LayBeltTask:first_left(surface)
  for i, step in ipairs(self.path) do
    local belt = belt_at(surface, step, self.type);
    if(belt and step.direction and not step.belt_end and belt.direction ~= step.direction) then
      belt.direction = step.direction;
    end
    if(not belt) then
      return i;
    end
  end
  return nil;
end

-- How many tiles still have no belt (of `name`: the belts, or the underground ends).
function LayBeltTask:remaining(surface, name)
  local count = 0;
  for i, step in ipairs(self.path) do
    if((step.type or self.type) == (name or self.type) and not belt_at(surface, step, self.type)) then count = count + 1; end
  end
  return count;
end

-- A pipe line ended, laid whole or given up: connect_pipes looks whether it joins.
function LayBeltTask:ended()
  if(self.line) then
    storage.pipes_broke = storage.pipes_broke or {};
    storage.pipes_broke[self.line] = true;
  end
end

function LayBeltTask:achieved (args)
  if(self.failed) then return true; end
  if(self:first_left(args.player.surface) ~= nil) then return false; end
  self:ended();
  return true;
end

function LayBeltTask:toString()
  return "LayBeltTask - " .. #self.path .. " " .. self.type;
end

-- The belts still to place, as a total (see Task:needs).
function LayBeltTask:needs (args)
  if(self.failed) then return nil; end
  local needs = {[self.type] = self:remaining(args.player.surface)};
  for i, step in ipairs(self.path) do
    if(step.type and not needs[step.type]) then needs[step.type] = self:remaining(args.player.surface, step.type); end
  end
  return needs;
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
    local p = self.path[index].position;
    storage.bad_spots = storage.bad_spots or {};
    storage.bad_spots[math.floor(p.x) .. "," .. math.floor(p.y)] = game.tick + LayBeltTask.BAD_FOR;
    self:ended();
    return;
  end
  local step = self.path[index];
  local name = step.type or self.type;
  local have = player.get_main_inventory().get_item_count(name);
  if(have < 1) then
    -- GatherResourceTask's qty is the total wanted in the inventory (an underground pair: two)
    args.machine:pushSingle(GatherResourceTask:new{type=name, qty=math.min(self:remaining(player.surface, name), BATCH)});
    return;
  end
  self.tries[index] = (self.tries[index] or 0) + 1;
  args.machine:pushSingle(BuildBuildingTask:new{type=name, position=step.position, direction=step.direction,
    building=step.belt_end and {type=name, belt_end=step.belt_end} or nil, replaces=step.replaces});
end

--[[
  LayPolesTask: small electric poles along a path, no more than `reach` tiles
  apart, so that the game wires each to the one before it.
]]
LayPolesTask = LayBeltTask:new{type="small-electric-pole"}

local POLE_REACH = 7;  -- a small pole's wire reaches 7.5
local POLE_STEP = 6.9;   -- the longest hop laid, a little short of it

--[[
  The poles to lay from the pole at position `from` towards position `to`
  (nil, with the reason, when there is no way): each hop goes to the free
  tile within POLE_STEP of the last pole that is nearest to `to`, until `to` is
  within POLE_REACH, none where `avoid(x, y)` (optional) says to keep off. Poles need no contiguous tiles, the wire jumps what lies
  between (water, a building), so this is no route search; it gives up when
  no hop gets nearer.
]]
function LayPolesTask.route(surface, from, to, force, avoid)
  local path, current = {}, from;
  -- (some 1300 tiles: oil lies a few hundred out)
  for _ = 1, 200 do
    if(util.distance(current, to) <= POLE_REACH) then
      return path;
    end
    local tile = {x=math.floor(current.x), y=math.floor(current.y)};
    local best, best_distance;
    for dx = -6, 6 do
      for dy = -6, 6 do
        local at = {x=tile.x + dx + 0.5, y=tile.y + dy + 0.5};
        if((dx ~= 0 or dy ~= 0) and util.distance(at, current) <= POLE_STEP) then
          local distance = util.distance(at, to);
          if((not best or distance < best_distance) and not (avoid and avoid(at.x, at.y)) and
              not LayBeltTask.bad(at.x, at.y) and surface.can_place_entity{name="small-electric-pole", position=at, force=force}) then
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

local AROUND = 40; -- how far beyond the two poles a way round may go

--[[
  The same as route, but the long way round if need be: breadth first over the tiles a pole may stand on, so
  the fewest poles, also past ground held in one piece that no hop jumps (a power row's) and that route, always
  going nearer, stops at.
]]
function LayPolesTask.around(surface, from, to, force, avoid)
  local hops = {};
  for dx = -6, 6 do
    for dy = -6, 6 do
      local d = dx * dx + dy * dy;
      if(d > 0 and d <= POLE_STEP * POLE_STEP) then hops[#hops + 1] = {dx, dy, d}; end
    end
  end
  table.sort(hops, function(a, b) -- (the longest hops first, so the line runs straight)
    if(a[3] ~= b[3]) then return a[3] > b[3]; end
    if(a[1] ~= b[1]) then return a[1] < b[1]; end
    return a[2] < b[2];
  end);
  local x0, x1 = math.floor(math.min(from.x, to.x)) - AROUND, math.floor(math.max(from.x, to.x)) + AROUND;
  local y0, y1 = math.floor(math.min(from.y, to.y)) - AROUND, math.floor(math.max(from.y, to.y)) + AROUND;
  local function key(x, y) return x .. "," .. y; end
  local sx, sy = math.floor(from.x), math.floor(from.y);
  local seen, queue = {[key(sx, sy)] = true}, {{sx, sy}};
  local n = 1;
  while(queue[n]) do
    local tile = queue[n];
    n = n + 1;
    if(util.distance({x=tile[1] + 0.5, y=tile[2] + 0.5}, to) <= POLE_REACH) then
      local path = {};
      while(tile.from) do
        table.insert(path, 1, {position={x=tile[1] + 0.5, y=tile[2] + 0.5}});
        tile = tile.from;
      end
      return path;
    end
    for i, hop in ipairs(hops) do
      local x, y = tile[1] + hop[1], tile[2] + hop[2];
      local k = key(x, y);
      if(not seen[k] and x >= x0 and x <= x1 and y >= y0 and y <= y1) then
        seen[k] = true;
        local at = {x=x + 0.5, y=y + 0.5};
        if(not (avoid and avoid(at.x, at.y)) and not LayBeltTask.bad(at.x, at.y) and surface.can_place_entity{name="small-electric-pole", position=at, force=force}) then
          queue[#queue + 1] = {x, y, from=tile};
        end
      end
    end
  end
  return nil, "no way round to " .. to.x .. ", " .. to.y;
end

--[[
  The task to wire pole `to` to pole `from` (entities): poles between them, or
  nil with the reason when the way is blocked. Nil with reason "wired" when
  they already reach one another.
]]
function LayPolesTask.connect(from, to, avoid, keep)
  if(util.distance(from.position, to.position) <= POLE_REACH) then
    return nil, "wired";
  end
  local path, reason = LayPolesTask.route(from.surface, from.position, to.position, from.force.name, avoid);
  if(not path and avoid) then
    path = LayPolesTask.around(from.surface, from.position, to.position, from.force.name, avoid);
  end
  if(not path and avoid) then
    -- (no way round what is held: through it, as power now matters more; on
    -- seed 950356627 the held shore lay between the base and a power row)
    -- (but not through `keep`, optional, while there is a way round it: a pole there would take a power
    -- row's tail its ground for good, Floorplan.tails)
    path, reason = LayPolesTask.route(from.surface, from.position, to.position, from.force.name, keep);
    if(not path and keep) then
      path = LayPolesTask.around(from.surface, from.position, to.position, from.force.name, keep);
    end
    if(not path and keep) then
      path, reason = LayPolesTask.route(from.surface, from.position, to.position, from.force.name);
    end
  end
  if(not path) then
    return nil, reason;
  end
  return LayPolesTask:new{path=path};
end

--[[
  ConnectPowerTask: joins two networks of ours: the nearest pair of poles on
  different networks, poles laid between them (LayPolesTask). Done once no
  such pair is left. A line that broke off goes on from where it got to (that
  is then the nearest pair); a pair it could not join is tried again later, a
  few times (storage.power_failed, by the poles' unit numbers).

  Responsible for: the power line between blueprints standing apart.
  Made by: the wire_poles rule (controllers/rules/wire_poles.lua).
]]
ConnectPowerTask = Task:new()

local function pair_key(a, b)
  return math.min(a.unit_number, b.unit_number) .. ":" .. math.max(a.unit_number, b.unit_number);
end
-- (two networks the nearest pair of whose poles is too far apart: every pair is)
local function nets_key(p, q)
  return "net" .. math.min(p, q) .. ":" .. math.max(p, q);
end

ConnectPowerTask.RETRY = 7200; -- ticks before a pair that could not be joined is tried again
ConnectPowerTask.TRIES = 5;    -- times at most

-- Whether a pair (or two networks) is not to be tried now.
local function given_up(failed, key)
  local entry = failed[key];
  return entry == true or (type(entry) == "table" and game.tick < entry.again);
end

-- The nearest two poles of ours on different networks, not a pair given up
-- on: pole, pole; nil when there is none. Of equally near pairs, the first by the poles' order.
-- Each pole is read once, and only poles of two networks not given up on are compared: the wire_poles rule
-- asks twice a second, and reading both networks for every pair of 248 poles cost about 12 ms more a call
-- (seed 4, end of the logistic stage).
function ConnectPowerTask.pair(surface, force)
  local poles, nets, ids = {}, {}, {};
  for i, pole in ipairs(surface.find_entities_filtered{force=force, type="electric-pole"}) do
    local id = pole.electric_network_id;
    if(id) then
      if(not nets[id]) then
        nets[id] = {};
        ids[#ids + 1] = id;
      end
      local position = pole.position;
      poles[#poles + 1] = pole;
      table.insert(nets[id], {at=#poles, x=position.x, y=position.y});
    end
  end
  local failed = storage.power_failed or {};
  local best_i, best_j, best; -- (best: the squared distance)
  for m = 1, #ids do
    for n = m + 1, #ids do
      if(not given_up(failed, nets_key(ids[m], ids[n]))) then
        for _, a in ipairs(nets[ids[m]]) do
          for _, b in ipairs(nets[ids[n]]) do
            local dx, dy = a.x - b.x, a.y - b.y;
            local distance = dx * dx + dy * dy;
            if(not best or distance <= best) then
              local i, j = math.min(a.at, b.at), math.max(a.at, b.at);
              if((not best or distance < best or i < best_i or (i == best_i and j < best_j))
                  and not given_up(failed, pair_key(poles[i], poles[j]))) then
                best_i, best_j, best = i, j, distance;
              end
            end
          end
        end
      end
    end
  end
  if(not best) then return nil; end
  return poles[best_i], poles[best_j];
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
    task, reason = LayPolesTask.connect(a, b, Floorplan.avoid(args.player), Floorplan.tails(args.player));
  end
  self.last = key;
  if(not task) then
    log("No power line: " .. tostring(reason), "WARN");
    storage.power_failed = storage.power_failed or {};
    local entry = storage.power_failed[key];
    local tries = (type(entry) == "table" and entry.tries or 0) + 1;
    storage.power_failed[key] = reason == "too far" or tries >= ConnectPowerTask.TRIES or
      {tries=tries, again=game.tick + ConnectPowerTask.RETRY};
    if(reason == "too far") then storage.power_failed[nets_key(a.electric_network_id, b.electric_network_id)] = true; end
    self.failed = true;
    return;
  end
  args.machine:pushSingle(task);
end
