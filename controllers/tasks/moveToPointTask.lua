require 'task'
require 'util'
require('util/passable');
require 'util/unreachable'

local ACCURACY = 1;
local STUCK_TICKS = 180; -- 3 s without real progress means the way is blocked
local STUCK_DISTANCE = 0.5;
local LOST_TICKS = 600; -- 10 s of walking without getting closer: lost
-- From a narrow gap between two buildings, where steering can wedge the
-- character, the pathfinder finds no route at all. Then it steps this far to
-- a free spot (at most ESCAPE_TICKS) and asks again from there, once.
local ESCAPE_DISTANCE = 1.5;
local ESCAPE_TICKS = 60;
-- Before that, a way out is looked for on a grid of SQUEEZE_STEP tiles
-- (`squeeze_out`): steering slips through gaps narrower than a tile, which
-- the pathfinder does not see, so from inside one it finds no route at all,
-- and a free spot nearby may be one that can't be walked to (2026-12-18,
-- seed 4: the half-tile slit between two steam engines of a power row, shut
-- at its end by a chest; the step aside chose a spot past the chest, the
-- wiggle got one tile along a slit of seven, the next walk steered back in,
-- and the bot stood there 20 minutes). The search goes up to SQUEEZE_RADIUS
-- tiles out to the nearest spot with SQUEEZE_OPEN free all round the
-- character, and the character walks there along the grid's lines.
local SQUEEZE_STEP = 0.1;
local SQUEEZE_RADIUS = 8;
local SQUEEZE_OPEN = 0.5;
-- The open ground there has to go on this far (in x or y): the middle of the
-- gap itself may be open (2026-12-23, seed 4: a strip 3 tiles long between
-- the machines of an AdvCircuitLine; every way out ended in it, no route
-- from there, and the bot stood in the gap from minute 211 on).
local SQUEEZE_ON = 4;
local SQUEEZE_NEAR = 0.12; -- a turn of the way is reached this near (a step is 0.15)
local SQUEEZE_STALL = 60;  -- ticks without moving: the way out is given up
-- Wedged (at the water's edge, say) with no spot around that the game calls
-- free: it walks each of the 8 ways in turn, WIGGLE_TICKS each, until it has
-- got WIGGLE_DISTANCE away.
local WIGGLE_TICKS = 30;
local WIGGLE_DISTANCE = 1;
-- Still no route from the step aside (a cell between the drills of a column,
-- which steering got into past its pole and the pathfinder sees no way out
-- of): the same, but this far, before it gives up.
local WIGGLE_OUT_DISTANCE = 3;
local WIGGLE = {"south", "west", "north", "east", "southwest", "northwest", "northeast", "southeast"};
-- A route to an entity that only has to be within reach ends this much
-- short of the reach around the spot next to it (that spot is up to ~3 tiles
-- from the entity's centre).
local WITHIN_REACH_MARGIN = 4;
-- A walk to reach an entity ends only once it is this much inside the reach:
-- one ending right at its edge left the next task out of reach as soon as
-- the character moved a little (2026-12-05, seed 950356627: the character on
-- a belt pressed against a furnace, a burner 10.05 tiles off with a reach of
-- 10; the walk ended at once, FuelBuildingTask found it out of reach the
-- next tick and walked again, every 3 ticks for 15 minutes).
local REACH_MARGIN = 1;
local num_projections = 6;
local max_turn_rate = 10; -- degrees
local collision_turn_rate = max_turn_rate * 2;
local feeler_width = 0.8;
local debug = false;
local sin = function (x) return math.sin(math.rad(x)) end
local cos = function (x) return math.cos(math.rad(x)) end
local log = Logger.makeLogger("MoveToPointTask");
MoveToPointTask = Task:new()

-- A MoveToPointTask to a spot just above `entity`. The task stops anywhere
-- within ~1.4 tiles of its target, the extra tile keeps the character from
-- ending up inside the entity, or once the entity is within reach
-- (`within_reach`: the pathfinder's route then only has to end within
-- reach, see requestPath).
function MoveToPointTask.next_to(entity)
  local box = entity.prototype.collision_box;
  return MoveToPointTask:new{x=entity.position.x, y=entity.position.y + box.left_top.y - 2, entity=entity, reach=true,
                             within_reach=true};
end

local function sign(x)
   return (x < 0 and -1) or 1
end

-- The turn from bearing `from` to bearing `to` the short way round, in
-- degrees within (-180, 180]. Bearings jump between 359 and 0 when a target
-- is (nearly) due north; a plain `to - from` then turned the character
-- almost all the way round, which could send it off in the wrong direction.
local function shortest_turn(from, to)
  local turn = (to - from) % 360;
  if(turn > 180) then
    turn = turn - 360;
  end
  return turn;
end

--[[
  MoveToPointTask
   - x, y: number; where to walk
   - entity: LuaEntity; (Optional) what the walk is for. If the way turns out
             to be blocked, the entity is remembered as unreachable (see
             util/unreachable.lua) so the caller can pick another one.
   - reach: boolean; (Optional) stop as soon as `entity` is within reach.
            Needed for big entities such as huge rocks, whose center the
            character can never get close to.
   - accuracy: number; (Optional) how near the target the walk ends (times
            sqrt 2), ACCURACY without
   - near: {x=, y=, distance=, reach=}; (Optional) the walk also ends once the
            character is within `distance` of that point (a building to place
            there: the route goes on to the target, the character stops as
            soon as the spot is in reach), or within `reach` when the
            pathfinder knows no route on
  Walking is done by steering (feelers dodge trees and rocks). When that gets
  stuck (buildings, water, cliffs) the game's pathfinder is asked for a
  route, which is then followed waypoint by waypoint. If that gets stuck as
  well, or there is no route, the task gives up (`stuck`).
]]
function MoveToPointTask:achieved (args)
  local player = args.player;
  local maxDistance = (2 * ((self.accuracy or ACCURACY)^2))^0.5
  local reached = self.stuck or util.distance(player.position, {x=self.x, y=self.y}) < maxDistance
  if(self.reach and self.entity ~= nil) then
    reached = reached or (not self.entity.valid) or
      (player.can_reach_entity(self.entity) and MoveToPointTask.well_within_reach(player, self.entity));
  end
  if(self.near) then
    reached = reached or util.distance(player.position, self.near) <= self.near.distance;
  end
  if(reached) then
    self:destroyFeelers();
    -- a walking_state set by script sticks until it is changed
    player.walking_state = {walking = false, direction = defines.direction.north};
  end
  return reached
end

-- Whether `entity`'s box is REACH_MARGIN or more inside `player`'s reach
-- (true when the reach is unknown).
function MoveToPointTask.well_within_reach(player, entity)
  local reach = player.reach_distance;
  local box = entity.bounding_box;
  if(type(reach) ~= "number" or reach > 1000 or not box) then
    return true;
  end
  local p = player.position;
  local lt, rb = box.left_top or box[1], box.right_bottom or box[2];
  local x0, y0 = lt.x or lt[1], lt.y or lt[2];
  local x1, y1 = rb.x or rb[1], rb.y or rb[2];
  local dx = math.max(x0 - p.x, 0, p.x - x1);
  local dy = math.max(y0 - p.y, 0, p.y - y1);
  return (dx * dx + dy * dy) ^ 0.5 <= reach - REACH_MARGIN;
end

function MoveToPointTask:giveUp(player, reason)
  self.stuck = true;
  local what = "";
  if(self.entity and self.entity.valid) then
    Unreachable.mark(self.entity);
    what = " (" .. self.entity.name .. ")";
  end
  local p = player.position;
  log(string.format("%s at (%.1f, %.1f) on the way to (%.1f, %.1f)%s, giving up",
    reason, p.x, p.y, self.x, self.y, what), "WARN");
end

-- Switches to the pathfinder the first time the character stops making
-- progress, gives up the second time. No progress is either not moving for
-- STUCK_TICKS, or, while steering, moving without getting any closer for
-- LOST_TICKS: walking in circles or off in the wrong direction is no better
-- than standing still. (Going round a big rock takes a few seconds, hence
-- the longer limit. The pathfinder's route may lead away from the target
-- for a while, so on it only moving counts.)
function MoveToPointTask:checkProgress(player)
  local p = player.position;
  if(not self.progress_position or util.distance(p, self.progress_position) > STUCK_DISTANCE) then
    self.progress_position = {x=p.x, y=p.y};
    self.progress_tick = game.tick;
  end
  local distance = util.distance(p, {x=self.x, y=self.y});
  if(not self.best_distance or distance < self.best_distance - STUCK_DISTANCE) then
    self.best_distance = distance;
    self.closer_tick = game.tick;
  end
  local steering = not (self.path_requested and not self.following_done);
  local stuck = game.tick - self.progress_tick > STUCK_TICKS;
  local lost = steering and game.tick - self.closer_tick > LOST_TICKS;
  if(stuck or lost) then
    if(self.path_requested and stuck and not self.wiggled) then
      -- (wedged among trees the pathfinder routes past: seed 4 at (137.4, 6.7))
      self:startWiggle(player, WIGGLE_OUT_DISTANCE);
    elseif(self.path_requested) then
      self:giveUp(player, stuck and "Stuck even on the pathfinder's route" or "Lost even after the pathfinder's route");
    else
      log(string.format("%s at (%.1f, %.1f), asking the pathfinder", stuck and "Blocked" or "Not getting closer", p.x, p.y), "INFO");
      self:requestPath(player);
    end
  end
end

function MoveToPointTask:requestPath(player)
  local prototype = player.character.prototype;
  -- big entities (rocks) can't be walked into: getting next to them is enough
  local radius = 1;
  if(self.entity and self.entity.valid and self.reach) then
    local box = self.entity.prototype.collision_box;
    radius = math.max(box.right_bottom.x - box.left_top.x, box.right_bottom.y - box.left_top.y) / 2 + 1.5;
    -- only reach is needed: a burner packed among the buildings of a column
    -- has no free tile within that radius on our side, and the bot stood on
    -- a smelting lane's belt asking for a route to it for the rest of the run
    -- (not once such a request found no route: the pathfinder said so for a
    -- radius of 6 from everywhere, with routes at 2.5 and 4 - the bot walked
    -- to an assembler behind a lake for ever)
    if(self.within_reach and player.reach_distance and not self.narrow) then
      local wide = player.reach_distance - WITHIN_REACH_MARGIN;
      if(wide > radius) then
        radius, self.wide = wide, true;
      end
    end
  end
  self.path_requested = true;
  self.path = nil;
  self.request_id = player.surface.request_path{
    bounding_box = prototype.collision_box,
    collision_mask = prototype.collision_mask,
    start = player.position,
    goal = {x=self.x, y=self.y},
    force = player.force,
    radius = radius,
    entity_to_ignore = player.character,
    pathfind_flags = {cache = false},
  };
end

-- Follows the pathfinder's route. Returns false when there is nothing to
-- follow (route finished), so steering takes over for the last bit.
function MoveToPointTask:followPath(player)
  if(not self.path) then
    local results = storage.path_results;
    local result = results and results[self.request_id];
    player.walking_state = {walking = false, direction = defines.direction.north};
    self.progress_tick = game.tick; -- waiting for the answer isn't being stuck
    if(not result) then
      return true;
    end
    results[self.request_id] = nil;
    if(result.path) then
      self.path = {};
      for i, waypoint in ipairs(result.path) do
        self.path[i] = waypoint.position;
      end
      self.waypoint = 1;
    elseif(result.try_again_later) then
      self:requestPath(player);
    elseif(self.wide and not self.narrow) then
      self.narrow = true;
      self:requestPath(player);
    elseif(self.near and self.near.reach and util.distance(player.position, self.near) <= self.near.reach) then
      -- (stays: the last engine of a power row has no way to it, and trying every way out led out of its reach,
      -- five walks a time: seed 4, 2026-12-26)
      self.stuck = true;
    elseif(not self.escaped and self:startEscape(player)) then
      return true;
    elseif(not self.wiggled) then
      self:startWiggle(player, WIGGLE_OUT_DISTANCE);
      return true;
    else
      self:giveUp(player, "No route");
    end
    return true;
  end

  local p = player.position;
  local target = self.path[self.waypoint];
  while(target and util.distance(p, target) < 0.3) do
    self.waypoint = self.waypoint + 1;
    target = self.path[self.waypoint];
  end
  if(not target) then
    self.path = nil;
    self.following_done = true;
    self.closer_tick = game.tick; -- steering again: give it its full time
    return false;
  end
  local direction = self:getDirection(self:getBearingToTarget(player, target));
  player.walking_state = {walking = true, direction = defines.direction[direction]};
  return true;
end

-- A free spot ESCAPE_DISTANCE away in one of 8 directions, the one nearest
-- the target first, or nil.
function MoveToPointTask:escapeSpot(player)
  local p = player.position;
  local candidates = {};
  for i, d in ipairs({{0, -1}, {1, 0}, {0, 1}, {-1, 0}, {0.7, -0.7}, {0.7, 0.7}, {-0.7, 0.7}, {-0.7, -0.7}}) do
    local spot = {x=p.x + d[1] * ESCAPE_DISTANCE, y=p.y + d[2] * ESCAPE_DISTANCE};
    candidates[#candidates + 1] = {spot=spot, distance=util.distance(spot, {x=self.x, y=self.y}), order=i};
  end
  table.sort(candidates, function(a, b)
    if(a.distance ~= b.distance) then return a.distance < b.distance; end
    return a.order < b.order;
  end);
  for i, candidate in ipairs(candidates) do
    if(player.surface.can_place_entity{name=player.character.name, position=candidate.spot}) then
      return candidate.spot;
    end
  end
  return nil;
end

function MoveToPointTask:startWiggle(player, distance)
  local p = player.position;
  self.wiggled = true;
  self.wiggle = {from={x=p.x, y=p.y}, way=1, started=game.tick, distance=distance};
  log(string.format("No route from (%.1f, %.1f), trying every way out", p.x, p.y), "INFO");
end

--[[
  The way out of a gap the pathfinder can't route from: a list of turns
  ({x=, y=}, the last one the spot reached), or nil when `from` is open
  already or no open spot is reachable within SQUEEZE_RADIUS. Open cells
  count only where their area (joined to 4 neighbours) spans SQUEEZE_ON or
  gets to the edge of the search; where no such cell is reachable, any open
  one does, and `from` being open is enough. Cells are
  SQUEEZE_STEP apart on lines through `from`, joined to their 4 neighbours;
  a cell is passable where the character's box hits no tile and no entity it
  collides with (`character` itself left out), open where that box grown by
  SQUEEZE_OPEN does neither. Of the open cells fewest steps away the one
  nearest `toward` (optional) is taken.
]]
function MoveToPointTask.squeeze_out(surface, character, from, toward)
  local proto = prototypes.entity[character.name];
  local cb, layers = proto.collision_box, proto.collision_mask.layers;
  local function hits(mask)
    if(not mask or mask.colliding_with_tiles_only) then return false; end
    for layer in pairs(mask.layers) do
      if(layers[layer]) then return true; end
    end
    return false;
  end
  local R = SQUEEZE_RADIUS + SQUEEZE_OPEN + 2;
  local buckets = {};
  for i, e in pairs(surface.find_entities{{from.x - R, from.y - R}, {from.x + R, from.y + R}}) do
    if(e.valid and e ~= character and not (character.unit_number and e.unit_number == character.unit_number) and hits(e.prototype.collision_mask)) then
      local b = e.bounding_box;
      local box = {b.left_top.x, b.left_top.y, b.right_bottom.x, b.right_bottom.y};
      for tx = math.floor(box[1]), math.floor(box[3]) do
        for ty = math.floor(box[2]), math.floor(box[4]) do
          local k = tx .. "," .. ty;
          buckets[k] = buckets[k] or {};
          table.insert(buckets[k], box);
        end
      end
    end
  end
  local tiles = {};
  local function tile_blocked(tx, ty)
    local k = tx .. "," .. ty;
    if(tiles[k] == nil) then
      tiles[k] = hits(surface.get_tile(tx, ty).prototype.collision_mask);
    end
    return tiles[k];
  end
  local function free(x, y, m)
    local x0, y0 = x + cb.left_top.x - m, y + cb.left_top.y - m;
    local x1, y1 = x + cb.right_bottom.x + m, y + cb.right_bottom.y + m;
    for tx = math.floor(x0), math.floor(x1 - 1e-6) do
      for ty = math.floor(y0), math.floor(y1 - 1e-6) do
        if(tile_blocked(tx, ty)) then return false; end
        for i, b in ipairs(buckets[tx .. "," .. ty] or {}) do
          if(b[1] < x1 and b[3] > x0 and b[2] < y1 and b[4] > y0) then return false; end
        end
      end
    end
    return true;
  end
  local N = math.floor(SQUEEZE_RADIUS / SQUEEZE_STEP);
  local function key(i, j) return (i + N) * (2 * N + 1) + (j + N); end
  local opens, on = {}, {}; -- by cell: open; its open area goes on
  local function open(a, b)
    local k = key(a, b);
    if(opens[k] == nil) then
      opens[k] = free(from.x + a * SQUEEZE_STEP, from.y + b * SQUEEZE_STEP, SQUEEZE_OPEN);
    end
    return opens[k];
  end
  local function goes_on(a, b)
    if(on[key(a, b)] ~= nil) then return on[key(a, b)]; end
    local span = math.floor(SQUEEZE_ON / SQUEEZE_STEP + 0.5);
    local stack, area, seen, result = {{a, b}}, {key(a, b)}, {[key(a, b)] = true}, false;
    local a0, a1, b0, b1 = a, a, b, b;
    while(#stack > 0) do
      local c = table.remove(stack);
      a0, a1, b0, b1 = math.min(a0, c[1]), math.max(a1, c[1]), math.min(b0, c[2]), math.max(b1, c[2]);
      if(a1 - a0 >= span or b1 - b0 >= span or math.abs(c[1]) == N or math.abs(c[2]) == N) then
        result = true;
        break;
      end
      for i, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
        local k = key(c[1] + d[1], c[2] + d[2]);
        if(not seen[k] and open(c[1] + d[1], c[2] + d[2])) then
          seen[k] = true;
          area[#area + 1] = k;
          stack[#stack + 1] = {c[1] + d[1], c[2] + d[2]};
        end
      end
    end
    for i, k in ipairs(area) do on[k] = result; end
    return result;
  end
  local from_open = open(0, 0);
  if(from_open and goes_on(0, 0)) then return nil; end
  -- (breadth first: of the open cells fewest steps away, the one nearest `toward`)
  local parent, queue, head = {[key(0, 0)] = false}, {{0, 0, 0}}, 1;
  local goal, goal_far;
  local any, any_far; -- the same among all the open cells
  while(queue[head] and not (goal and queue[head][3] >= goal[3])) do
    local c = queue[head];
    head = head + 1;
    for i, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do
      local a, b = c[1] + d[1], c[2] + d[2];
      local k = key(a, b);
      if(math.abs(a) <= N and math.abs(b) <= N and parent[k] == nil) then
        local x, y = from.x + a * SQUEEZE_STEP, from.y + b * SQUEEZE_STEP;
        if(free(x, y, 0)) then
          parent[k] = c;
          queue[#queue + 1] = {a, b, c[3] + 1};
          if(open(a, b)) then
            local cell = queue[#queue];
            local far = toward and util.distance({x=x, y=y}, toward) or 0;
            if(not any or (cell[3] == any[3] and far < any_far)) then
              any, any_far = cell, far;
            end
            if((not goal or far < goal_far) and goes_on(a, b)) then
              goal, goal_far = cell, far;
            end
          end
        else
          parent[k] = false; -- seen, not passable (only the start has false and is passable)
        end
      end
    end
  end
  if(not goal and not from_open) then goal = any; end
  if(not goal) then return nil; end
  local cells = {};
  local c = goal;
  while(c) do
    table.insert(cells, 1, c);
    c = parent[key(c[1], c[2])];
  end
  -- only the turns, and the end
  local turns = {};
  for i = 2, #cells do
    local nxt = cells[i + 1];
    local prev, cur = cells[i - 1], cells[i];
    if(not nxt or (cur[1] - prev[1] ~= nxt[1] - cur[1]) or (cur[2] - prev[2] ~= nxt[2] - cur[2])) then
      turns[#turns + 1] = {x=from.x + cur[1] * SQUEEZE_STEP, y=from.y + cur[2] * SQUEEZE_STEP};
    end
  end
  return turns;
end

-- Walks the way out along the grid's lines, one axis at a time; at its end,
-- or when it stops moving, asks the pathfinder again.
function MoveToPointTask:tickSqueeze(player)
  local sq = self.squeeze;
  local p = player.position;
  self.progress_tick = game.tick; -- getting out isn't being stuck
  if(not sq.at or util.distance(p, sq.at) > 0.02) then
    sq.at, sq.moved = {x=p.x, y=p.y}, game.tick;
  end
  local target = sq.turns[sq.turn];
  while(target and math.abs(target.x - p.x) <= SQUEEZE_NEAR and math.abs(target.y - p.y) <= SQUEEZE_NEAR) do
    sq.turn = sq.turn + 1;
    target = sq.turns[sq.turn];
  end
  if(not target or game.tick - sq.moved > SQUEEZE_STALL) then
    if(target) then
      log(string.format("Way out stopped at (%.1f, %.1f)", p.x, p.y), "INFO");
    end
    self.squeeze = nil;
    player.walking_state = {walking = false, direction = defines.direction.north};
    self:requestPath(player);
    return;
  end
  local dx, dy = target.x - p.x, target.y - p.y;
  local direction;
  if(math.abs(dx) >= math.abs(dy)) then
    direction = dx > 0 and "east" or "west";
  else
    direction = dy > 0 and "south" or "north";
  end
  player.walking_state = {walking = true, direction = defines.direction[direction]};
end

function MoveToPointTask:startEscape(player)
  local p = player.position;
  self.escaped = true;
  local turns = player.character and player.surface.find_entities and
    MoveToPointTask.squeeze_out(player.surface, player.character, p, {x=self.x, y=self.y});
  if(turns) then
    local last = turns[#turns];
    self.squeeze = {turns=turns, turn=1};
    log(string.format("No route from (%.1f, %.1f), squeezing out to (%.1f, %.1f) by %d turns",
      p.x, p.y, last.x, last.y, #turns), "INFO");
    return true;
  end
  local spot = self:escapeSpot(player);
  if(not spot) then
    self:startWiggle(player, WIGGLE_DISTANCE);
    return true;
  end
  self.escape = spot;
  self.escape_until = game.tick + ESCAPE_TICKS;
  log(string.format("No route from (%.1f, %.1f), stepping to (%.1f, %.1f) to ask again", p.x, p.y, spot.x, spot.y), "INFO");
  return true;
end

-- Debug feelers are LuaRenderObjects (see tick); plain `true` placeholders
-- are used when debug drawing is off.
function MoveToPointTask:destroyFeelers()
  if(not self.feelers) then return end
  for i, feeler in pairs(self.feelers) do
    if(type(feeler) ~= "boolean" and feeler.valid) then
      feeler.destroy();
    end
  end
  self.feelers = nil;
end

-- Interrupted (Task:interrupt): the walk starts over from wherever the
-- character is when it is back on top: the route, the escape and the progress
-- so far belong to the old position.
function MoveToPointTask:interrupt(args)
  Task.interrupt(self, args);
  self:destroyFeelers();
  self.path, self.path_requested, self.request_id, self.waypoint, self.following_done = nil, nil, nil, nil, nil;
  self.escape, self.escape_until, self.escaped, self.wiggle, self.wiggled = nil, nil, nil, nil, nil;
  self.squeeze = nil;
  self.wide, self.narrow = nil, nil;
  self.progress_position, self.progress_tick, self.best_distance, self.closer_tick = nil, nil, nil, nil;
  self.current_bearing = nil;
end

function MoveToPointTask:toString()
  return string.format("MoveToPointTask - (%.1f, %.1f)", self.x, self.y);
end

function MoveToPointTask:getBearingToTarget(player, target)
  target = target or {x=self.x, y=self.y};
  -- determine quadrant
  local dX = target.x - player.position.x;
  local dY = target.y - player.position.y;
  local theta = 0;
  local opp;
  local adj;

  if(dY <= 0 and dX < 0) then -- top left
    opp = dY;
    adj = dX;
    theta = math.deg(math.atan(-dY / -dX));
    return theta + 270;
  elseif(dX >= 0 and dY < 0) then -- top right
    theta = math.deg(math.atan(dX / -dY));
    return theta;
  elseif(dX > 0 and dY >= 0) then -- bottom right
    theta = math.deg(math.atan(dY / dX));
    return theta + 90;
  elseif(dX <= 0 and dY > 0) then -- bottom left
    theta = math.deg(math.atan(-dX / dY));
    return theta + 180;
  end
  log("Didn't match any quadrants?!", "WARN");

  return theta; --north ¯\_(ツ)_/¯
end

function MoveToPointTask:getDirection(bearing)
  if(bearing < 22.5) then
    return "north"
  end
  local bucket_dir = math.floor((bearing - 22.5) / 45);
  local dir_list = {
    "northeast",
    "east",
    "southeast",
    "south",
    "southwest",
    "west",
    "northwest",
    "north"
  }
  return dir_list[bucket_dir + 1]
end

function MoveToPointTask:multiplyBearing(bearing, i)
  local turn_amount = collision_turn_rate - math.abs(bearing);
  if(turn_amount < 0) then
    turn_amount = collision_turn_rate;
  end
  return sign(bearing) * (1/i) * turn_amount;
end

function MoveToPointTask:clampBearing()
  self.current_bearing = self.current_bearing % 360;
end

function MoveToPointTask:tickWiggle(player)
  local wiggle = self.wiggle;
  local way = wiggle.way + math.floor((game.tick - wiggle.started) / WIGGLE_TICKS);
  self.progress_tick = game.tick; -- trying the ways out isn't being stuck
  if(util.distance(player.position, wiggle.from) >= (wiggle.distance or WIGGLE_DISTANCE) or way > #WIGGLE) then
    self.wiggle = nil;
    player.walking_state = {walking = false, direction = defines.direction.north};
    self:requestPath(player);
    return;
  end
  player.walking_state = {walking = true, direction = defines.direction[WIGGLE[way]]};
end

function MoveToPointTask:tick (args)
  local player = args.player;
  if(self.wiggle) then
    self:tickWiggle(player);
    return;
  end
  if(self.squeeze) then
    self:tickSqueeze(player);
    return;
  end
  self:checkProgress(player);
  if(self.stuck) then
    return;
  end
  if(self.escape) then
    if(util.distance(player.position, self.escape) < 0.3 or game.tick >= self.escape_until) then
      self.escape = nil;
      self:requestPath(player);
    else
      local direction = self:getDirection(self:getBearingToTarget(player, self.escape));
      player.walking_state = {walking = true, direction = defines.direction[direction]};
    end
    return;
  end
  if(self.path_requested and not self.following_done and self:followPath(player)) then
    return;
  end
  local target_bearing = self:getBearingToTarget(player);
  if(not self.current_bearing) then
    self.current_bearing = target_bearing;
  end
  local turn_amount = shortest_turn(self.current_bearing, target_bearing);
  self.current_bearing = self.current_bearing + (sign(turn_amount) * math.min(max_turn_rate, math.abs(turn_amount)));

  if(not self.feelers) then
    self.feelers = {};
    for i=1, num_projections do
      if(debug) then
        local feeler = rendering.draw_circle{
          color={r=1, g=0.5, b=0, a=0.8},
          radius=feeler_width / 2,
          width=2,
          target=player.position,
          surface=player.surface
        };
        self.feelers[#self.feelers + 1] = feeler;
      else
        self.feelers[#self.feelers + 1] = true;
      end
    end
  end
  local x_ratio = 0;
  local y_ratio = 0;

  if(self.current_bearing <= 90) then
    x_ratio = sin(self.current_bearing);
    y_ratio = -cos(self.current_bearing);
  elseif(self.current_bearing <= 180) then
    x_ratio = sin(180 - self.current_bearing);
    y_ratio = cos(180 - self.current_bearing);
  elseif(self.current_bearing <= 270) then
    x_ratio =  -sin(self.current_bearing - 180);
    y_ratio = cos(self.current_bearing - 180);
  elseif(self.current_bearing <= 360) then
    x_ratio =  -sin(360 - self.current_bearing);
    y_ratio = -cos(360 - self.current_bearing);
  end
  local has_collision = false;
  local total_steering_force = 0;
  for i, feeler in pairs(self.feelers) do
    local new_position = {x=player.position.x, y=player.position.y};
    new_position.x = new_position.x + ((i - 1) * feeler_width * x_ratio);
    new_position.y = new_position.y + ((i - 1) * feeler_width * y_ratio);
    if(not has_collision) then
      local half_feeler = (feeler_width/2);
      local collision_area = {left_top={x=new_position.x - half_feeler, y=new_position.y - half_feeler},
                              right_bottom={x=new_position.x + half_feeler, y=new_position.y + half_feeler}};
      local tile = player.surface.get_tile(new_position.x + half_feeler, new_position.y + half_feeler);
      if(not isTilePassable(player, tile)) then
        has_collision = true;
        local tile_position = {x=tile.position.x + 0.5, y=tile.position.y + 0.5};
        local tile_bearing = self:getBearingToTarget(player, tile_position);
        local relative_bearing = self.current_bearing - tile_bearing;
        log("Terrain collision detected at (" .. tile_position.x .. ", ".. tile_position.y ..") -> " .. relative_bearing, "DEBUG");
        --self.current_bearing = self.current_bearing - relative_bearing;
      end
      --trees and rocks (in 2.0 small-rock is only a decorative, not an obstacle)
      for z, filter in pairs({{"type", "tree"}, {"name", {"huge-rock", "big-rock", "big-sand-rock"}}}) do
        local params = {area=collision_area}
        params[filter[1]] = filter[2];
        local entities = player.surface.find_entities_filtered(params);
        if(#entities > 0) then
          --has_collision = true;
          local closest = entities[1];
          local closest_distance = util.distance(player.position, closest.position);
          for j, entity in pairs(entities) do
            local entity_bearing = self:getBearingToTarget(player, entity.position);
            local relative_bearing = entity_bearing - self.current_bearing;
            log("Entity collision detected at (" .. entity.position.x .. ", ".. entity.position.y ..") -> " .. relative_bearing, "DEBUG");
            total_steering_force = total_steering_force + self:multiplyBearing(relative_bearing, i);
          end
        end
      end
    end
    if(debug) then
      feeler.target = new_position;
    end
  end
  self.current_bearing = self.current_bearing - total_steering_force;
  if(total_steering_force ~= 0) then
    log("Applying steering force of " .. total_steering_force, "DEBUG");
  end
  self:clampBearing();
  local direction = self:getDirection(self.current_bearing);
  if(direction) then
    log("Bearing: " .. self.current_bearing .. " -> " .. direction, "DEBUG");

    player.walking_state = {walking = true, direction = defines.direction[direction]}
  else
    log("Bearing: " .. self.current_bearing .. " -> nil", "WARN");
  end
end
