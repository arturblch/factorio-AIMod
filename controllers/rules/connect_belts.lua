require 'util'
require 'util/logger'
require 'util/router'
require 'controllers/floorplan'
require 'controllers/rules/rule'
-- (LayBeltTask is loaded by control.lua: requiring it here would be circular)

local log = Logger.makeLogger("ConnectBelts");

--[[
  ConnectBelts: a blueprint of ours that sends an item by the open end of its
  belt (blueprint.sends, a drill column) and one that takes it at the head of
  its belt (blueprint.takes, a furnace block) are joined by a belt line
  (LayBeltTask) where none runs from the one to the other. Whether one does is
  asked of the belts themselves (belt_neighbours), so a line that is broken is
  laid again. One column feeds one block. With a plan of the base (Floorplan)
  an end and a head it joins by a planned belt are joined to each other only,
  along the planned tiles while they are free; any other two ends, the nearest
  free two. A belt not planned, or whose tiles are taken, is routed on the map
  as it stands round the ground the plan holds (Router: turns cost, underground
  pairs once logistics is researched).
  A furnace block sends its plates on the same way to an assembler that takes
  them, and that one what it leaves to the next: a chain from the furnaces.
  A pair with no way, or still apart after MAX_TRIES lines, is left be
  (storage.belt_tries).
]]
ConnectBelts = Rule:new{name="connect_belts", kind="upkeep",
  does="lays a belt from a drill column to a furnace block, or from a furnace block to an assembler, that no belt joins"};

ConnectBelts.RECHECK = 60;
local MAX_TRIES = 3;
-- (two ends the plan of the base does not join are joined only this near, as
-- the crow flies: a line further off is no part of the base's layout)
ConnectBelts.UNPLANNED_MAX = 60;
local MAX_LINE = 300; -- belts followed

-- The tile beside the port belt of `blueprint`: ahead of the end it sends
-- from (`ahead` = 1), or behind the head it takes at (-1).
function ConnectBelts.beside(entity, ahead)
  local v = ({[defines.direction.north]={0, -1}, [defines.direction.east]={1, 0},
    [defines.direction.south]={0, 1}, [defines.direction.west]={-1, 0}})[entity.direction];
  return {x=math.floor(entity.position.x + v[1] * ahead), y=math.floor(entity.position.y + v[2] * ahead)};
end

-- Whether the items on belt `from` get to belt `to`.
function ConnectBelts.reaches(from, to)
  local current = from;
  for _ = 1, MAX_LINE do
    if(current == to) then return true; end
    local next = current.type == "underground-belt" and current.belt_to_ground_type == "input" and current.underground_belt_neighbour
      or current.belt_neighbours.outputs[1];
    if(not next) then return false; end
    current = next;
  end
  return false;
end

-- Every end of ours: {entity=, item=, name=, blueprint=} each, those that
-- send and those that take (a blueprint may have several, `ports`), in the
-- order their blueprints were built.
local function ends(player)
  local senders, takers = {}, {};
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, port in ipairs(blueprint.ports or {}) do
      local entity = blueprint:entity(port.index);
      if(entity) then
        local list = port.kind == "out" and senders or takers;
        list[#list + 1] = {entity=entity, item=port.item, name=blueprint.name, blueprint=blueprint};
      end
    end
  end
  return senders, takers;
end

-- Whether a line of another blueprint reaches the head of `taker`.
local function fed(senders, taker)
  for i, sender in ipairs(senders) do
    if(sender.blueprint ~= taker.blueprint and sender.item == taker.item and
        ConnectBelts.reaches(sender.entity, taker.entity)) then
      return true;
    end
  end
  return false;
end

-- The tiles beside the ends of ours, where their lines run or are to run:
-- {["x,y"] = {item=, sends=}}. Nothing else is built on them.
function ConnectBelts.port_tiles(player)
  local senders, takers = ends(player);
  local tiles = {};
  for k, list in ipairs({senders, takers}) do
    for i, port in ipairs(list) do
      local tile = ConnectBelts.beside(port.entity, k == 1 and 1 or -1);
      tiles[tile.x .. "," .. tile.y] = {item=port.item, sends=k == 1};
    end
  end
  return tiles;
end

-- Whether the head of `blueprint` taking `item` (any it takes, when nil) gets
-- it by a line.
function ConnectBelts.fed(player, blueprint, item)
  local senders, takers = ends(player);
  for i, taker in ipairs(takers) do
    if(taker.blueprint == blueprint and (item == nil or taker.item == item)) then return fed(senders, taker); end
  end
  return false;
end

-- The ends of ours that no line joins, those that send and those that take.
-- A sender joins nothing until it has its item: one that passes on what it
-- takes (an assembler's plate belt) only once its own head is fed, so lines
-- go out from the furnaces and never make a ring of machines with nothing
-- coming in. With `waiting`, also those still waiting for their item (where
-- the next machine of a chain may stand: BuildBlueprintTask:findInLine).
function ConnectBelts.open(player, waiting)
  local senders, takers = ends(player);
  local open_takers, open_senders = {}, {};
  for j, taker in ipairs(takers) do
    taker.fed = fed(senders, taker);
    if(not taker.fed) then open_takers[#open_takers + 1] = taker; end
  end
  for i, sender in ipairs(senders) do
    local live = true;
    for j, taker in ipairs(takers) do
      if(taker.blueprint == sender.blueprint and taker.item == sender.item) then live = taker.fed; end
    end
    local joined = false;
    for j, taker in ipairs(takers) do
      joined = joined or (taker.blueprint ~= sender.blueprint and taker.item == sender.item and
        ConnectBelts.reaches(sender.entity, taker.entity));
    end
    if((live or waiting) and not joined) then open_senders[#open_senders + 1] = sender; end
  end
  return open_senders, open_takers;
end

-- Whether `taker`'s head may be joined to `sender`'s end: a blueprint fed by
-- one of its own (blueprint.fed_by) takes from no other.
function ConnectBelts.fits(sender, taker)
  local fed_by = taker.blueprint.fed_by;
  return fed_by == nil or sender.name == fed_by;
end

-- The ends of `blueprint`.fed_by standing with no line yet.
function ConnectBelts.waiting_for(player, blueprint)
  local list = {};
  for i, sender in ipairs((ConnectBelts.open(player, true))) do
    if(sender.name == blueprint.fed_by) then list[#list + 1] = sender; end
  end
  return list;
end

local function pair_key(sender, taker)
  return sender.entity.unit_number .. ":" .. taker.entity.unit_number;
end

-- The planned net (Floorplan) of an end ("out") or a head ("in"), or nil.
local function planned(player, port, kind)
  local slot = port.blueprint.slot;
  return slot and Floorplan.net_at(player, slot, port.item, kind) or nil;
end

-- The two ends of the same item to join, or nil: a pair the plan joins first,
-- else the nearest two neither of which the plan keeps for another (or that
-- the plan joins with no way), within UNPLANNED_MAX.
function ConnectBelts.pair(player)
  local senders, takers = ConnectBelts.open(player);
  local tries = storage.belt_tries or {};
  local best_a, best_b, best_distance;
  for i, sender in ipairs(senders) do
    local ns = planned(player, sender, "out");
    for j, taker in ipairs(takers) do
      if(sender.item == taker.item and sender.blueprint ~= taker.blueprint and
          ConnectBelts.fits(sender, taker) and (tries[pair_key(sender, taker)] or 0) < MAX_TRIES) then
        local nt = planned(player, taker, "in");
        local distance;
        if((ns or nt) and not (ns == nt and not (ns.tiles and #ns.tiles > 0))) then
          if(ns == nt) then distance = -1; end
        else
          -- (no net of the plan, or one it found no way for: as near as unplanned ones)
          distance = util.distance(sender.entity.position, taker.entity.position);
          if(distance > ConnectBelts.UNPLANNED_MAX) then distance = nil; end
        end
        if(distance and (not best_distance or distance < best_distance)) then
          best_a, best_b, best_distance = sender, taker, distance;
        end
      end
    end
  end
  return best_a, best_b;
end

-- A step of LayBeltTask's path from a tile of Router's ({x, y, dir 0..3, kind}).
local function step_of(t)
  local step = {position={x=t[1] + 0.5, y=t[2] + 0.5}, direction=Floorplan.DIR16[t[3]]};
  if(t[4] == "i" or t[4] == "o") then
    step.type, step.belt_end = "underground-belt", t[4] == "i" and "input" or "output";
  end
  return step;
end

-- The path of the planned net while each of its tiles is free land with
-- nothing of ours on it (and its underground pairs can be made), else nil.
function ConnectBelts.planned_path(player, net)
  if(not (net and net.tiles and #net.tiles > 0)) then return nil; end
  local surface, path = player.surface, {};
  local underground = player.force.technologies["logistics"].researched;
  for i, t in ipairs(net.tiles) do
    if(t[4] ~= "b" and not underground) then return nil; end
    local tile = surface.get_tile(t[1], t[2]);
    if(not tile.valid or tile.collides_with("water_tile")) then return nil; end
    local area = {{t[1] + 0.1, t[2] + 0.1}, {t[1] + 0.9, t[2] + 0.9}};
    for j, entity in pairs(surface.find_entities_filtered{area=area, force=player.force}) do
      if(entity.type ~= "character") then return nil; end
    end
    if(surface.count_entities_filtered{area=area, type="cliff", limit=1} > 0) then return nil; end
    path[i] = step_of(t);
  end
  return path;
end

-- The belt from `sender`'s end to `taker`'s head on the map as it stands,
-- round what is ours, the tiles beside the other ends and the ground the plan
-- holds (but net's own, if planned), or nil.
function ConnectBelts.route(player, sender, taker, net)
  local s, g = ConnectBelts.beside(sender.entity, 1), ConnectBelts.beside(taker.entity, -1);
  local M = Router.MARGIN;
  local box = {x0=math.min(s.x, g.x) - M, y0=math.min(s.y, g.y) - M, x1=math.max(s.x, g.x) + M, y1=math.max(s.y, g.y) + M};
  local map = SiteMap.scan(player.surface, player.force, box);
  local avoid = Floorplan.avoid(player, net and {[Floorplan.net_id(net)]=true});
  if(avoid) then
    for x = box.x0, box.x1 do
      for y = box.y0, box.y1 do
        if(avoid(x + 0.5, y + 0.5)) then map.blocked[SiteMap.key(x, y)] = true; end
      end
    end
  end
  for k in pairs(ConnectBelts.port_tiles(player)) do
    local x, y = k:match("^(-?%d+),(-?%d+)$");
    x, y = tonumber(x), tonumber(y);
    if(not ((x == s.x and y == s.y) or (x == g.x and y == g.y))) then map.blocked[SiteMap.key(x, y)] = true; end
  end
  map.blocked[SiteMap.key(s.x, s.y)], map.blocked[SiteMap.key(g.x, g.y)] = nil, nil;
  local n = {id="live", from=0, till=math.huge, ug=player.force.technologies["logistics"].researched};
  local e = {s={s.x, s.y}, sd=Floorplan.DIR4[sender.entity.direction], g={g.x, g.y},
    gd=Floorplan.DIR4[taker.entity.direction], direct=false};
  local r = Router.route(map, n, e, math.huge);
  if(not r or #r.tiles == 0) then return nil; end
  local path = {};
  for i, t in ipairs(r.tiles) do path[i] = step_of(t); end
  return path;
end

function ConnectBelts.when(player)
  storage.connect_belts_check = storage.connect_belts_check or {};
  local manager = storage.resource_managers and storage.resource_managers[player.index];
  local count = manager and #manager.sources or 0;
  local check = storage.connect_belts_check[player.index];
  if(not check or check.count ~= count or game.tick - check.tick >= ConnectBelts.RECHECK) then
    check = {tick=game.tick, count=count, apart=ConnectBelts.pair(player) ~= nil};
    storage.connect_belts_check[player.index] = check;
  end
  return check.apart;
end

function ConnectBelts:run(context)
  local player = context.player;
  local sender, taker = ConnectBelts.pair(player);
  if(not sender) then return nil; end
  storage.belt_tries = storage.belt_tries or {};
  local key = pair_key(sender, taker);
  local net = planned(player, sender, "out");
  if(net ~= planned(player, taker, "in")) then net = nil; end
  local path, how = ConnectBelts.planned_path(player, net), "planned";
  if(not path) then
    path, how = ConnectBelts.route(player, sender, taker, net), net and "routed anew" or "routed";
  end
  if(not path) then
    storage.belt_tries[key] = MAX_TRIES;
    log("No way for a belt from " .. sender.name .. " to " .. taker.name, "WARN");
    return nil;
  end
  path[#path].direction = taker.entity.direction; -- into the head
  storage.belt_tries[key] = (storage.belt_tries[key] or 0) + 1;
  storage.connect_belts_check = nil;
  local pairs_under = 0;
  for i, step in ipairs(path) do if(step.belt_end == "input") then pairs_under = pairs_under + 1; end end
  log("A belt of " .. #path .. " (" .. how .. ", " .. pairs_under .. " underground) from " .. sender.name .. " to " .. taker.name, "INFO");
  return {LayBeltTask:new{path=path}};
end
