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
  Coal is one bus (the plan's nets with `tap` and `join`, ConnectBelts.branch):
  once the belt a branch comes off stands, a splitter takes the place of one of
  its tiles and the branch runs from the other half to a head; another coal
  column comes into the side of it. A branch that can't be had is given up
  (net.failed) and its head or end joined as any other.
]]
ConnectBelts = Rule:new{name="connect_belts", kind="upkeep", field=true,
  does="lays a belt from a drill column to a furnace block, or from a furnace block to an assembler, that no belt joins"};

-- seq [belt]: the order builds a sender before its taker (docs/build-order.md); they are joined here once both stand
ConnectBelts.RECHECK = 60;
local MAX_TRIES = 3;
-- (two ends the plan of the base does not join are joined only this near, as
-- the crow flies: a line further off is no part of the base's layout)
ConnectBelts.UNPLANNED_MAX = 60;
-- coal further: its patch is where it is, and a block it is not brought to is fed by hand for good (the
-- speedrun columns' coal, 92 tiles from the plastic plant, 2026-12-11)
ConnectBelts.UNPLANNED_MAX_OF = {coal=100};
local MAX_LINE = 3000; -- belts followed (the coal bus and its branches are one tree)

-- The belts the items on belt `from` go to next: an underground belt's exit, both ways out of a splitter.
local function nexts(belt)
  if(belt.type == "underground-belt" and belt.belt_to_ground_type == "input" and belt.underground_belt_neighbour) then
    return {belt.underground_belt_neighbour};
  end
  return belt.belt_neighbours.outputs;
end

-- The belts the items on belt `from` pass: {[unit_number] = true}. `known`: a table of the caller's, empty at first,
-- for several walks at once: {[unit_number] = {{belt, unit_number}, ...}}, the next ones of a belt, asked of the game
-- once though many lines run over it (the coal bus).
local function chain(from, known)
  local belts, queue, n = {[from.unit_number] = true}, {{from, from.unit_number}}, 1;
  while(queue[n] and n <= MAX_LINE) do
    local belt, unit = queue[n][1], queue[n][2];
    if(not known[unit]) then
      known[unit] = {};
      for i, next in ipairs(nexts(belt)) do known[unit][i] = {next, next.unit_number}; end
    end
    for _, next in ipairs(known[unit]) do
      if(not belts[next[2]]) then
        belts[next[2]] = true;
        queue[#queue + 1] = next;
      end
    end
    n = n + 1;
  end
  return belts;
end

-- The tile beside the port belt of `blueprint`: ahead of the end it sends
-- from (`ahead` = 1), or behind the head it takes at (-1).
function ConnectBelts.beside(entity, ahead)
  local v = ({[defines.direction.north]={0, -1}, [defines.direction.east]={1, 0},
    [defines.direction.south]={0, 1}, [defines.direction.west]={-1, 0}})[entity.direction];
  return {x=math.floor(entity.position.x + v[1] * ahead), y=math.floor(entity.position.y + v[2] * ahead)};
end

-- Whether the items on belt `from` get to belt `to`.
function ConnectBelts.reaches(from, to)
  return chain(from, {})[to.unit_number] == true;
end

-- Where the line that starts at belt `from` stops, for the log: "(x, y) facing d; ahead: names".
function ConnectBelts.stops_at(from)
  local current = from;
  for _ = 1, MAX_LINE do
    local next = current.type == "underground-belt" and current.belt_to_ground_type == "input" and current.underground_belt_neighbour
      or current.belt_neighbours.outputs[1];
    if(not next) then break; end
    current = next;
  end
  local v = ({[defines.direction.north]={0, -1}, [defines.direction.east]={1, 0},
    [defines.direction.south]={0, 1}, [defines.direction.west]={-1, 0}})[current.direction] or {0, 0};
  local x, y = math.floor(current.position.x) + v[1] + 0.5, math.floor(current.position.y) + v[2] + 0.5;
  local names = {};
  for _, e in pairs(current.surface.find_entities_filtered{area={{x - 0.4, y - 0.4}, {x + 0.4, y + 0.4}}}) do
    names[#names + 1] = e.name .. (e.type == "transport-belt" and (" dir " .. e.direction) or "");
  end
  return string.format("(%.1f, %.1f) %s facing %d; ahead (%.1f, %.1f): %s", current.position.x, current.position.y,
    current.name, current.direction, x, y, #names > 0 and table.concat(names, ", ") or "nothing");
end

-- Every end of ours: {entity=, item=, name=, blueprint=} each, those that
-- send and those that take (a blueprint may have several, `ports`), in the
-- order their blueprints were built.
local function ends(player)
  local senders, takers = {}, {};
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, port in ipairs(blueprint.ports or {}) do
      local entity = (port.carrier or "belt") == "belt" and blueprint:entity(port.index);
      if(entity) then
        local list = port.kind == "out" and senders or takers;
        list[#list + 1] = {entity=entity, item=port.item, name=blueprint.name, blueprint=blueprint, lane=port.lane};
      end
    end
  end
  return senders, takers;
end

-- Whether a line really brings `input` (an entry of blueprint.inputs, `line = true`) to its machine: a line
-- joins the head (`fed`, the belts only reach it) and the machine holds a craft's worth of the item or is
-- crafting. A line that reaches the head but brings nothing (the plates upstream run out, a belt broken
-- further on) leaves the machine empty, so the bot goes on carrying the item until plates arrive.
-- The belts are walked only for a machine that has some: it is asked every tick the bot has nothing to build.
-- `seen` (optional): see ConnectBelts.fed.
function ConnectBelts.supplied(player, blueprint, input, seen)
  if(not input.line) then return false; end
  local machine = blueprint:entity(input.building);
  if(not (machine and machine.valid)) then return false; end
  if(not (machine.is_crafting() or machine.get_item_count(input.type) > 0)) then return false; end
  return ConnectBelts.fed(player, blueprint, input.type, seen);
end

-- What every line from a maker of plates (an end of a blueprint that takes none of the item) brings and
-- asks for: {{item=, from=, make=, want=, takers={name = count}}}, `make` the maker's full-work rate (nil when
-- unknown), `want` what the machines of the takers it reaches (and on through those that pass the item on)
-- take at full work. A report: it walks the belts.
function ConnectBelts.budget(player)
  local senders, takers = ends(player);
  local rows = {};
  for _, root in ipairs(senders) do
    local make = root.blueprint:portRate("out", root.item);
    if(make) then
      local want, names, seen, queue = 0, {}, {}, {root};
      local n = 1;
      while(queue[n]) do
        local sender = queue[n];
        n = n + 1;
        for _, taker in ipairs(takers) do
          if(taker.item == root.item and taker.blueprint ~= sender.blueprint and not seen[taker] and
              ConnectBelts.reaches(sender.entity, taker.entity)) then
            seen[taker] = true;
            want = want + (taker.blueprint:portRate("in", taker.item) or 0);
            names[taker.name] = (names[taker.name] or 0) + 1;
            for _, next in ipairs(senders) do
              if(next.blueprint == taker.blueprint and next.item == root.item) then queue[#queue + 1] = next; end
            end
          end
        end
      end
      -- a belt carries so much (half on one lane): the line brings no more than that
      local carry = Ratios.belt("transport-belt") / (root.lane and 2 or 1);
      rows[#rows + 1] = {item=root.item, from=root.name, make=make, want=want, takers=names, carry=carry};
    end
  end
  return rows;
end

-- A row of ConnectBelts.budget as a line: "iron-plate from IronFurnaceLine: makes 7.5/s, takers want 2.4/s (A x2, B)".
function ConnectBelts.budget_line(row)
  local names = {};
  for name, count in pairs(row.takers) do names[#names + 1] = name .. (count > 1 and (" x" .. count) or ""); end
  table.sort(names);
  return string.format("%s from %s: makes %.2f/s, takers want %.2f/s%s (%s)", row.item, row.from, row.make, row.want,
    row.want > math.min(row.make, row.carry) + 1e-9 and " - SHORT" or "", #names > 0 and table.concat(names, ", ") or "none yet");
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
-- it by a line. `seen` (optional): a table of the caller's, empty at first, for one round of asking about many
-- heads: the ends and the belts each sender's items pass are looked up once (without it every question walks
-- all the lines again, which at the end of the logistic stage was 35 ms a tick). Not for keeping: belts change.
function ConnectBelts.fed(player, blueprint, item, seen)
  seen = seen or {};
  if(not seen.takers) then
    seen.senders, seen.takers = ends(player);
    seen.chains, seen.belts = {}, {};
  end
  for i, taker in ipairs(seen.takers) do
    if(taker.blueprint == blueprint and (item == nil or taker.item == item)) then
      for j, sender in ipairs(seen.senders) do
        if(sender.blueprint ~= taker.blueprint and sender.item == taker.item) then
          local from = sender.entity.unit_number;
          seen.chains[from] = seen.chains[from] or chain(sender.entity, seen.belts);
          if(seen.chains[from][taker.entity.unit_number]) then return true; end
        end
      end
      return false;
    end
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
  -- each sender's belts followed once, as ConnectBelts.reaches follows them,
  -- not once for every taker of its item
  local passed, known = {}, {};
  local function reaches(sender, taker)
    passed[sender] = passed[sender] or chain(sender.entity, known);
    return passed[sender][taker.entity.unit_number] == true;
  end
  local function fed(taker)
    for i, sender in ipairs(senders) do
      if(sender.blueprint ~= taker.blueprint and sender.item == taker.item and reaches(sender, taker)) then
        return true;
      end
    end
    return false;
  end
  local open_takers, open_senders = {}, {};
  for j, taker in ipairs(takers) do
    taker.fed = fed(taker);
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
        reaches(sender, taker));
    end
    if((live or waiting) and not joined) then open_senders[#open_senders + 1] = sender; end
  end
  return open_senders, open_takers, senders, takers;
end

-- Whether `taker`'s head may be joined to `sender`'s end: a blueprint fed by
-- one of its own (blueprint.fed_by) takes from no other; its coal, from any.
-- An item named in blueprint.takes_from comes from that blueprint's end only.
function ConnectBelts.fits(sender, taker)
  local from = (taker.blueprint.takes_from or {})[taker.item];
  if(from and sender.name ~= from) then return false; end
  local fed_by = taker.blueprint.fed_by;
  return fed_by == nil or sender.name == fed_by or taker.item == "coal";
end

-- The ends of `blueprint`.fed_by standing with no line yet.
function ConnectBelts.waiting_for(player, blueprint)
  local list = {};
  for i, sender in ipairs((ConnectBelts.open(player, true))) do
    if(sender.name == blueprint.fed_by) then list[#list + 1] = sender; end
  end
  return list;
end


-- The planned net (Floorplan) of an end ("out") or a head ("in"), or nil.
local function planned(player, port, kind)
  local slot = port.blueprint.slot;
  if(not slot) then return nil; end
  local net = Floorplan.net_at(player, slot, port.item, kind);
  if(not net) then
    -- another item on the other lane of the same belt end: the plan has the one line for both
    for i, other in ipairs(port.blueprint.ports or {}) do
      if(not net and other.index == port.index and other.item ~= port.item and other.kind == port.kind) then
        net = Floorplan.net_at(player, slot, other.item, kind);
      end
    end
  end
  return net;
end

local function pair_key(sender, taker)
  return sender.entity.unit_number .. ":" .. taker.entity.unit_number;
end

-- The belt or splitter of ours on tile (x, y), or nil.
local function belt_on(player, x, y)
  return player.surface.find_entities_filtered{area={{x + 0.4, y + 0.4}, {x + 0.6, y + 0.6}},
    type={"transport-belt", "splitter"}, force=player.force}[1];
end

-- The splitter of net n's tap standing where it was planned, or nil.
local function splitter_of(player, tap)
  local found = belt_on(player, tap.x, tap.y);
  return found and found.type == "splitter" and found or nil;
end

local function tap_key(taker) return "tap:" .. taker.entity.unit_number; end

-- Whether the belt branch `net` comes off will never stand where planned: the net it was counted on is gone or
-- given up, or its head is fed some other way.
local function lost(player, net, takers)
  local fp = Floorplan.get(player);
  local on = (net.tap or net.join).on;
  for i, parent in ipairs(fp.nets) do
    if(Floorplan.net_id(parent) == on) then
      if(parent.failed) then return true; end
      for j, taker in ipairs(takers) do
        if(taker.fed and taker.item == parent.item and taker.blueprint.slot == parent.t and not parent.join) then
          return true;
        end
      end
      return false;
    end
  end
  return true;
end

-- A branch of the coal bus that can be laid now: sender, taker (a join: the sender again), net; or nil. `ends`:
-- what ConnectBelts.open gives. A branch that never will be is given up (net.failed) on the way.
function ConnectBelts.branch(player, open_senders, open_takers, senders, takers)
  local fp = Floorplan.get(player);
  if(not fp) then return nil; end
  local tries = storage.belt_tries or {};
  local function at(list, slot, item)
    for i, port in ipairs(list) do
      if(port.blueprint.slot == slot and port.item == item) then return port; end
    end
    return nil;
  end
  for i, net in ipairs(fp.nets) do
    local b = net.tap or net.join;
    if(b and not net.failed) then
      local sender, taker, key;
      if(net.tap) then
        -- (a splitter needs logistics)
        if(player.force.technologies["logistics"].researched) then
          sender, taker = at(senders, net.o, net.item), at(open_takers, net.t, net.item);
          key = taker and tap_key(taker);
        end
      else
        sender = at(open_senders, net.o, net.item);
        taker, key = sender, sender and pair_key(sender, sender);
      end
      if(sender and taker) then
        local belt = belt_on(player, b.x, b.y);
        if((tries[key] or 0) >= MAX_TRIES or (not belt and lost(player, net, takers))) then
          log("The coal bus's branch " .. Floorplan.net_id(net) .. " is given up: joined as it can be", "WARN");
          net.failed = true;
        elseif(belt) then
          return sender, taker, net;
        end
      end
    end
  end
  return nil;
end

-- The two ends of the same item to join, or nil: a pair the plan joins first,
-- else the nearest two neither of which the plan keeps for another (or that
-- the plan joins with no way), within UNPLANNED_MAX.
function ConnectBelts.pair(player)
  local senders, takers, all_senders, all_takers = ConnectBelts.open(player);
  local from, to, net = ConnectBelts.branch(player, senders, takers, all_senders, all_takers);
  if(from) then return from, to, net; end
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
          if(distance > (ConnectBelts.UNPLANNED_MAX_OF[taker.item] or ConnectBelts.UNPLANNED_MAX)) then distance = nil; end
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
  local surface, path, seen = player.surface, {}, {};
  local underground = player.force.technologies["logistics"].researched;
  for i, t in ipairs(net.tiles) do
    if(t[4] ~= "b" and not underground) then return nil; end
    local key = t[1] .. ":" .. t[2];
    if(seen[key]) then return nil; end   -- (a plan from before the router stopped crossing itself)
    seen[key] = true;
    local tile = surface.get_tile(t[1], t[2]);
    if(not tile.valid or tile.collides_with("water_tile")) then return nil; end
    -- (a little inside the tile: an offshore pump reaches 0.1 onto the next one, which takes a belt all the same,
    -- and the query counts a touching box)
    local area = {{t[1] + 0.15, t[2] + 0.15}, {t[1] + 0.85, t[2] + 0.85}};
    for j, entity in pairs(surface.find_entities_filtered{area=area, force=player.force}) do
      if(entity.type ~= "character") then return nil; end
    end
    if(surface.count_entities_filtered{area=area, type="cliff", limit=1} > 0) then return nil; end
    path[i] = step_of(t);
  end
  return path;
end

-- The belt from tile `s` (left way `sd`) to tile `g` (entered way `gd`; defines.direction) on the map as it
-- stands, round what is ours, the tiles beside the other ends and the ground the plan holds (but net's own, if
-- planned) and the tile `not_on` (optional), or nil.
local function way(player, s, sd, g, gd, net, not_on)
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
  if(not_on) then map.blocked[SiteMap.key(not_on.x, not_on.y)] = true; end
  local n = {id="live", from=0, till=math.huge, ug=player.force.technologies["logistics"].researched};
  local e = {s={s.x, s.y}, sd=Floorplan.DIR4[sd], g={g.x, g.y}, gd=Floorplan.DIR4[gd], direct=false};
  local r = Router.route(map, n, e, math.huge);
  if(not r or #r.tiles == 0) then return nil; end
  local path = {};
  for i, t in ipairs(r.tiles) do path[i] = step_of(t); end
  return path;
end

-- The belt from `sender`'s end to `taker`'s head on the map as it stands, or nil.
function ConnectBelts.route(player, sender, taker, net)
  return way(player, ConnectBelts.beside(sender.entity, 1), sender.entity.direction,
    ConnectBelts.beside(taker.entity, -1), taker.entity.direction, net);
end

-- The steps of net's tiles as they are, built or not.
local function steps_of(net)
  local path = {};
  for i, t in ipairs(net.tiles or {}) do path[i] = step_of(t); end
  return path;
end

-- The path of the branch off the bus: the splitter in place of a bus tile, then on to the head; or nil.
local function tap_path(player, taker, net)
  local tap = net.tap;
  local splitter = {position={x=(tap.x + tap.sx) / 2 + 0.5, y=(tap.y + tap.sy) / 2 + 0.5},
    direction=Floorplan.DIR16[tap.d], type="splitter", replaces={x=tap.x + 0.5, y=tap.y + 0.5}};
  local branch;
  if(splitter_of(player, tap)) then
    -- (laid before and not joining yet: what is missing of it)
    branch = steps_of(net);
  else
    local side = {{tap.sx + 0.15, tap.sy + 0.15}, {tap.sx + 0.85, tap.sy + 0.85}};
    for i, entity in pairs(player.surface.find_entities_filtered{area=side, force=player.force}) do
      if(entity.type ~= "character") then return nil; end
    end
    local tile = player.surface.get_tile(tap.sx, tap.sy);
    if(not tile.valid or tile.collides_with("water_tile")) then return nil; end
    if(net.tiles and #net.tiles == 0) then
      branch = {}; -- the splitter's half runs straight into the head
    else
      branch = ConnectBelts.planned_path(player, net);
    end
    if(not branch) then
      local v = ({[0]={0, -1}, {1, 0}, {0, 1}, {-1, 0}})[tap.d];
      branch = way(player, {x=tap.sx + v[1], y=tap.sy + v[2]}, Floorplan.DIR16[tap.d],
        ConnectBelts.beside(taker.entity, -1), taker.entity.direction, net, {x=tap.sx, y=tap.sy});
    end
  end
  if(not branch) then return nil; end
  if(#branch > 0) then branch[#branch].direction = taker.entity.direction; end -- into the head
  table.insert(branch, 1, splitter);
  return branch;
end

-- The path of a column's belt into the side of the bus; or nil.
local function join_path(player, sender, net)
  local join = net.join;
  local path = ConnectBelts.planned_path(player, net);
  if(path) then return path; end
  local v = ({[0]={0, -1}, {1, 0}, {0, 1}, {-1, 0}})[join.d];
  return way(player, ConnectBelts.beside(sender.entity, 1), sender.entity.direction,
    {x=join.x - v[1], y=join.y - v[2]}, Floorplan.DIR16[join.d], net);
end

-- The task that lays a branch of the coal bus (ConnectBelts.branch), or nil, the branch given up.
function ConnectBelts.lay_branch(player, sender, taker, net)
  local key = net.tap and tap_key(taker) or pair_key(sender, sender);
  local path;
  if(net.tap) then path = tap_path(player, taker, net); else path = join_path(player, sender, net); end
  if(not path) then
    log("No way for the coal bus's branch " .. Floorplan.net_id(net) .. ": joined as it can be", "WARN");
    net.failed = true;
    storage.connect_belts_check = nil;
    return nil;
  end
  storage.belt_tries = storage.belt_tries or {};
  storage.belt_tries[key] = (storage.belt_tries[key] or 0) + 1;
  storage.connect_belts_check = nil;
  log("A branch of the coal bus of " .. #path .. " from " .. sender.name ..
    (net.tap and (" split off at " .. net.tap.x .. ", " .. net.tap.y .. " to " .. taker.name)
      or (" into the side at " .. net.join.x .. ", " .. net.join.y)), "INFO");
  return {LayBeltTask:new{path=path}};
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
  local sender, taker, branch = ConnectBelts.pair(player);
  if(not sender) then return nil; end
  if(branch) then return ConnectBelts.lay_branch(player, sender, taker, branch); end
  storage.belt_tries = storage.belt_tries or {};
  local key = pair_key(sender, taker);
  if((storage.belt_tries[key] or 0) > 0) then
    log("A line laid from " .. sender.name .. " to " .. taker.name .. " does not reach it: stops at " ..
      ConnectBelts.stops_at(sender.entity) .. "; the head is at (" .. taker.entity.position.x .. ", " ..
      taker.entity.position.y .. ")", "WARN");
  end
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
  log("A belt of " .. #path .. " (" .. how .. ", " .. pairs_under .. " underground) from " .. sender.name .. " to " .. taker.name ..
    " (" .. sender.item .. ", (" .. path[1].position.x .. ", " .. path[1].position.y .. ") to (" ..
    path[#path].position.x .. ", " .. path[#path].position.y .. "))", "INFO");
  return {LayBeltTask:new{path=path}};
end
