require 'util'
require 'util/logger'
require 'util/belt_path'
require 'controllers/rules/rule'
-- (LayBeltTask is loaded by control.lua: requiring it here would be circular)

local log = Logger.makeLogger("ConnectBelts");

--[[
  ConnectBelts: a blueprint of ours that sends an item by the open end of its
  belt (blueprint.sends, a drill column) and one that takes it at the head of
  its belt (blueprint.takes, a furnace block) are joined by a belt line
  (LayBeltTask) where none runs from the one to the other. Whether one does is
  asked of the belts themselves (belt_neighbours), so a line that is broken is
  laid again. One column feeds one block: the nearest free two are joined.
  A furnace block sends its plates on the same way to an assembler that takes
  them, and that one what it leaves to the next: a chain from the furnaces.
  A pair with no way, or still apart after MAX_TRIES lines, is left be
  (storage.belt_tries).
]]
ConnectBelts = Rule:new{name="connect_belts", kind="upkeep",
  does="lays a belt from a drill column to a furnace block, or from a furnace block to an assembler, that no belt joins"};

ConnectBelts.RECHECK = 60;
local MAX_TRIES = 3;
local MAX_LINE = 300; -- belts followed

-- The tile beside the port belt of `blueprint`: ahead of the end it sends
-- from (`ahead` = 1), or behind the head it takes at (-1).
function ConnectBelts.beside(entity, ahead)
  local v = ({[defines.direction.north]={0, -1}, [defines.direction.east]={1, 0},
    [defines.direction.south]={0, 1}, [defines.direction.west]={-1, 0}})[entity.direction];
  return BeltPath.tile_of({x=entity.position.x + v[1] * ahead, y=entity.position.y + v[2] * ahead});
end

-- Whether the items on belt `from` get to belt `to`.
function ConnectBelts.reaches(from, to)
  local current = from;
  for _ = 1, MAX_LINE do
    if(current == to) then return true; end
    local next = current.type == "underground-belt" and current.belt_to_ground_type == "input" and current.neighbours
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

local function pair_key(sender, taker)
  return sender.entity.unit_number .. ":" .. taker.entity.unit_number;
end

-- The nearest two ends of the same item to join, or nil.
function ConnectBelts.pair(player)
  local senders, takers = ConnectBelts.open(player);
  local tries = storage.belt_tries or {};
  local best_a, best_b, best_distance;
  for i, sender in ipairs(senders) do
    for j, taker in ipairs(takers) do
      if(sender.item == taker.item and sender.blueprint ~= taker.blueprint and
          (tries[pair_key(sender, taker)] or 0) < MAX_TRIES) then
        local distance = util.distance(sender.entity.position, taker.entity.position);
        if(not best_distance or distance < best_distance) then
          best_a, best_b, best_distance = sender, taker, distance;
        end
      end
    end
  end
  return best_a, best_b;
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
  local path = BeltPath.find(player.surface, ConnectBelts.beside(sender.entity, 1), ConnectBelts.beside(taker.entity, -1),
    player.force.name);
  if(not path) then
    storage.belt_tries[key] = MAX_TRIES;
    log("No way for a belt from " .. sender.name .. " to " .. taker.name, "WARN");
    return nil;
  end
  path[#path].direction = taker.entity.direction; -- into the head
  storage.belt_tries[key] = (storage.belt_tries[key] or 0) + 1;
  storage.connect_belts_check = nil;
  log("A belt of " .. #path .. " from " .. sender.name .. " to " .. taker.name, "INFO");
  return {LayBeltTask:new{path=path}};
end
