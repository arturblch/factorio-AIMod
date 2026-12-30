require 'controllers/rules/rule'
require 'util/logger'
require 'util/site_map'
require 'util/router'
require 'util/nearest'

local log = Logger.makeLogger("ConnectPipes");

--[[
  ConnectPipes: a pumpjack's crude goes into the tank of the oil port (blueprint
  OilPort), by a line of mostly underground pipes: pairs of pipe-to-ground
  reach 10 tiles, so two tiles in eleven take ground and the character walks
  between them (user, 2026-12-11: pipes on the ground would wall it in). The
  line is laid once a pumpjack and a tank stand apart, as a belt is
  (LayBeltTask), to the tank or into a pipe of its segment, whichever is nearer:
  further pumpjacks of a field join the first one's line. The pumpjack is turned
  to where the pipe leaves it (wells stand against each other). A line that
  broke off (a piece could not be put down), or does not join them when all of
  it stands, is taken up RETRY later from where the fluid gets to, round the
  tile it broke at; one there was no way for is
  planned anew; TRIES times at most. A tank no way leaves any more (all its outlets taken or shut in) gives a further
  taker its fluid from a pipe that is on it already (`branch`).
  A blueprint with `joins` (LubricantRefinery: water, and its gas into the common tanks) gets its `fluid_in` last.
  A line keeps off the open end of a row that is still to grow (`open_ends`) while there is another way.
]]
ConnectPipes = Rule:new{name="connect_pipes", kind="upkeep", field=true,
  does="pipes the crude of a pumpjack into the oil port's tank, mostly underground"};

local MARGIN = 40;
local NEST_KEEP = 2; -- tiles a line keeps from a nest or a worm
-- of the router's costs: a pipe 1, a pair of pipe ends 0.6 to 1.4 besides its entrance: cheaper than the pipes it
-- stands for at any length, so plain ones are left only where there is no room for a pair
-- (`h` near what a tile of pairs costs: at ug_step the search spread over the whole box and gave up on a
-- well 400 tiles out, 2026-12-11)
local NET = {from=0, till=math.huge, ug=true, ug_max=10, ug_step=0.1, ug_pen=-0.5, h=0.25};
local DIRECTION = {[0]=defines.direction.north, defines.direction.east, defines.direction.south,
  defines.direction.west};
local STEP = {[0]={0, -1}, {1, 0}, {0, 1}, {-1, 0}};

-- The way (0..3: north, east, south, west) from `from` to `to`, next tiles.
local function way(from, to)
  local dx, dy = to.x - from.x, to.y - from.y;
  if(math.abs(dx) > math.abs(dy)) then return dx > 0 and 1 or 3; end
  return dy > 0 and 2 or 0;
end

-- The tiles a pipe may join `entity` at: {{x, y, way=(out of the entity)}, ...}.
local function joints(entity)
  local result = {};
  for i, connection in ipairs(entity.get_fluid_box_pipe_connections(1)) do
    local to = connection.target_position;
    -- (a pipe-to-ground's other end is a connection too)
    if(connection.connection_type == "normal") then
      result[#result + 1] = {math.floor(to.x), math.floor(to.y), way=way(connection.position, to)};
    end
  end
  return result;
end

-- The fluid segment of `entity`'s box `index`, or nil (a machine's boxes have none).
local function segment_of(entity, index)
  if(entity.fluids_count < (index or 1)) then return nil; end
  local ok, id = pcall(entity.get_fluid_segment_id, index or 1);
  return ok and id or nil;
end

-- Whether the crude of `pumpjack` gets into `tank`: a pumpjack is in no fluid
-- segment itself, what stands at its output is.
function ConnectPipes.joined(pumpjack, tank)
  local segment, own = tank.get_fluid_segment_id(1), segment_of(pumpjack);
  if(own) then return own == segment; end
  for i, connection in ipairs(pumpjack.get_fluid_box_pipe_connections(1)) do
    if(connection.target and segment_of(connection.target, connection.target_fluidbox_index) == segment) then return true; end
  end
  return false;
end

-- what carries a fluid and joins what stands beside it
ConnectPipes.FLUID = {"pipe", "pipe-to-ground", "storage-tank", "pump", "assembling-machine", "mining-drill"};

-- plain pipes of the tank's segment a pumpjack's line is tried into, besides the tank, and routes tried at most
local TAPS = 4;
local ROUTES = 24;

-- The ends nearest `entity` that a line to `to` may go into: `to`, and for a pumpjack the pipes of its segment.
local function sinks(player, from, to, tap)
  local result = {to};
  if(not tap) then return result; end
  local segment = to.get_fluid_segment_id(1);
  local taps = {};
  -- (plain ones: a pipe end under ground joins on one side, and it is taken)
  for i, pipe in ipairs(player.surface.find_entities_filtered{force=player.force, type="pipe"}) do
    if(pipe.get_fluid_segment_id(1) == segment) then taps[#taps + 1] = pipe; end
  end
  Nearest.sort(taps, from.position);
  for i = 1, math.min(#taps, TAPS) do result[#result + 1] = taps[i]; end
  return result;
end

-- The pieces to lay from `from` (a pumpjack) to `to` (a tank), as LayBeltTask
-- takes them, over the ground the plan of the base holds for nothing; nil when
-- there is no way. A pumpjack is left turned the way the line starts. `tap`
-- (optional): into a pipe of the tank's segment too, as a pumpjack's line does
-- (what is left of one starts at a pipe). `keep` (optional, {[SiteMap.key] = true}): ground no piece goes on.
function ConnectPipes.path(player, from, to, tap, keep)
  -- {from, to} joints of every way the line may start and end
  local ends = sinks(player, from, to, tap or from.type == "mining-drill");
  local goals = {};
  for i, sink in ipairs(ends) do
    for j, g in ipairs(joints(sink)) do goals[#goals + 1] = g; end
  end
  local starts = {};
  local turns = from.type == "mining-drill" and {0, 4, 8, 12} or {from.direction};
  local facing = from.direction;
  for i, direction in ipairs(turns) do
    if(#turns > 1) then from.direction = direction; end
    for j, s in ipairs(joints(from)) do
      s.direction = direction;
      starts[#starts + 1] = s;
    end
  end
  if(#turns > 1) then from.direction = facing; end
  local box = {x0=math.huge, y0=math.huge, x1=-math.huge, y1=-math.huge};
  for i, list in ipairs({starts, goals}) do
    for j, t in ipairs(list) do
      box.x0, box.y0 = math.min(box.x0, t[1] - MARGIN), math.min(box.y0, t[2] - MARGIN);
      box.x1, box.y1 = math.max(box.x1, t[1] + MARGIN), math.max(box.y1, t[2] + MARGIN);
    end
  end
  local map = SiteMap.scan(player.surface, player.force, box);
  -- no piece where another fluid's pipe, tank or machine would take it in: the two would be joined, or the
  -- game refuses the piece half way (the plastic plant's gas against the crude pipe, 2026-12-11)
  local ours = {[segment_of(from) or 0]=true, [segment_of(to) or 0]=true};
  local area = {{box.x0, box.y0}, {box.x1 + 1, box.y1 + 1}};
  for i, entity in ipairs(player.surface.find_entities_filtered{area=area, force=player.force, type=ConnectPipes.FLUID}) do
    for box_index = 1, entity.fluids_count do
      local segment = segment_of(entity, box_index);
      if(entity ~= from and entity ~= to and not (segment and ours[segment])) then
        for j, connection in ipairs(entity.get_fluid_box_pipe_connections(box_index)) do
          local at = connection.target_position;
          map.blocked[SiteMap.key(math.floor(at.x), math.floor(at.y))] = true;
        end
      end
    end
  end
  -- nor a pair over a pipe end that stands or within a pair, along the same line: an end joins the nearest one that looks
  -- its way (the crude line of the lubricant block went over the end of its gas line and joined that, 2026-12-27)
  for i, piece in ipairs(player.surface.find_entities_filtered{area=area, force=player.force, type="pipe-to-ground"}) do
    local side = piece.direction / 4; -- (it joins on that side, and goes under ground the other way)
    local step, far = STEP[(side + 2) % 4], NET.ug_max;
    for j, connection in ipairs(piece.get_fluid_box_pipe_connections(1)) do
      local mate = connection.connection_type == "underground" and connection.target;
      if(mate) then far = math.abs(mate.position.x - piece.position.x) + math.abs(mate.position.y - piece.position.y); end
    end
    for n = 0, far do
      local k = SiteMap.key(math.floor(piece.position.x) + n * step[1], math.floor(piece.position.y) + n * step[2]);
      map.ends[k] = (map.ends[k] == nil or map.ends[k] == side % 2) and side % 2 or true;
    end
  end
  -- nor on a nest or a worm, nor right by one: its biters stand about, and the game takes no piece under
  -- them (two lines of the far wells broke off there, 2026-12-11)
  for i, nest in ipairs(player.surface.find_entities_filtered{area=area, force="enemy", type={"unit-spawner", "turret"}}) do
    local b = nest.bounding_box;
    for x = math.floor(b.left_top.x) - NEST_KEEP, math.floor(b.right_bottom.x) + NEST_KEEP do
      for y = math.floor(b.left_top.y) - NEST_KEEP, math.floor(b.right_bottom.y) + NEST_KEEP do
        map.blocked[SiteMap.key(x, y)] = true;
      end
    end
  end
  -- nor where a line broke off a while ago, nor right by it (what stood there moves about)
  for spot in pairs(storage.bad_spots or {}) do
    local x, y = spot:match("(-?%d+),(-?%d+)");
    x, y = tonumber(x), tonumber(y);
    if(LayBeltTask.bad(x, y)) then
      for dx = -1, 1 do
        for dy = -1, 1 do map.blocked[SiteMap.key(x + dx, y + dy)] = true; end
      end
    end
  end
  -- nor where a pumpjack and its pole are to stand later
  for i, well in ipairs(player.surface.find_entities_filtered{area=area, name="crude-oil"}) do
    local x, y = math.floor(well.position.x), math.floor(well.position.y);
    for dx = -1, 1 do
      for dy = -1, 1 do map.blocked[SiteMap.key(x + dx, y + dy)] = true; end
    end
    map.blocked[SiteMap.key(x + 2, y)] = true;
  end
  local avoid = Floorplan and Floorplan.avoid(player);
  if(avoid) then
    for x = box.x0, box.x1 do
      for y = box.y0, box.y1 do
        if(avoid(x + 0.5, y + 0.5)) then map.blocked[SiteMap.key(x, y)] = true; end
      end
    end
  end
  for k in pairs(keep or {}) do map.blocked[k] = true; end
  local pairs_ = {};
  for i, s in ipairs(starts) do
    for j, g in ipairs(goals) do
      if(not map.blocked[SiteMap.key(s[1], s[2])] and not map.blocked[SiteMap.key(g[1], g[2])]) then
        pairs_[#pairs_ + 1] = {s=s, g=g, apart=math.abs(s[1] - g[1]) + math.abs(s[2] - g[2]), order=#pairs_};
      end
    end
  end
  table.sort(pairs_, function(a, b)
    if(a.apart ~= b.apart) then return a.apart < b.apart; end
    return a.order < b.order;
  end);
  -- the nearest ends first, the first way found. A pumpjack's line starts with a plain pipe, for the next
  -- pumpjack's line to come into (pipe ends under ground leave no side free)
  local best, turned, first;
  for i = 1, math.min(#pairs_, ROUTES) do
    local s, g = pairs_[i].s, pairs_[i].g;
    local x, y = s[1], s[2];
    if(from.type == "mining-drill") then
      local step = STEP[s.way];
      x, y = x + step[1], y + step[2];
      first = {s[1], s[2]};
    end
    best = Router.route(map, NET, {s={x, y}, sd=s.way, g={g[1], g[2]}, gd=(g.way + 2) % 4}, math.huge);
    if(best) then turned = s.direction; break; end
  end
  if(not best) then return nil; end
  if(#turns > 1) then from.direction = turned; end
  if(first) then table.insert(best.tiles, 1, first); end
  local pieces = {};
  for i, t in ipairs(best.tiles) do
    local piece = {position={x=t[1] + 0.5, y=t[2] + 0.5}};
    -- (a pipe-to-ground's direction is the side it joins above ground)
    if(t[4] == "i") then
      piece.type, piece.direction = "pipe-to-ground", DIRECTION[(t[3] + 2) % 4];
    elseif(t[4] == "o") then
      piece.type, piece.direction = "pipe-to-ground", DIRECTION[t[3]];
    end
    pieces[i] = piece;
  end
  return pieces;
end

-- A row is ROW machines or more, each within NEAR tiles of another, and it goes on over the free ground past its ends, FAR
-- tiles at most: what stands within SKIN tiles of an end does not close it, the first thing beyond them does (as
-- tools/why-room.js --grow measures it).
local ROW, NEAR, SKIN, FAR = 4, 14, 12, 72;

-- Puts the free lines past both ends of `row` (entities), each as long as the row is wide, into `keep`, {[SiteMap.key] = true}.
-- A pole is no hindrance.
local function keep_ends(player, row, keep)
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge;
  for i, entity in ipairs(row) do
    local b = entity.bounding_box;
    x0, y0 = math.min(x0, math.floor(b.left_top.x)), math.min(y0, math.floor(b.left_top.y));
    x1, y1 = math.max(x1, math.ceil(b.right_bottom.x) - 1), math.max(y1, math.ceil(b.right_bottom.y) - 1);
  end
  local across = x1 - x0 >= y1 - y0; -- (it runs east-west)
  local ground = SiteMap.scan(player.surface, player.force, across and {x0=x0 - FAR, y0=y0, x1=x1 + FAR, y1=y1} or
    {x0=x0, y0=y0 - FAR, x1=x1, y1=y1 + FAR}, function(entity) return entity.type == "electric-pole"; end);
  for side = -1, 1, 2 do
    for n = 1, FAR do
      local line, free = {}, true;
      for i = across and y0 or x0, across and y1 or x1 do
        local k = across and SiteMap.key(side < 0 and x0 - n or x1 + n, i) or SiteMap.key(i, side < 0 and y0 - n or y1 + n);
        line[#line + 1], free = k, free and not (ground.water[k] or ground.blocked[k]);
      end
      for i, k in ipairs(free and line or {}) do keep[k] = true; end
      if(not free and n > SKIN) then break; end
    end
  end
end

-- The open ends of the rows still to grow, labs and power (rule 7 of the root CLAUDE.md): {[SiteMap.key] = true}. That is from
-- the first stage of a phase whose goal has no rate on (blueprints/base.lua; the order gives it no `power`): it wants more of both
-- than the order has, and for what is in no plan no ground is held (Floorplan.avoid). The other phases have all of theirs in it.
-- (seed 4, 2026-12-27: the crude line of the lubricant block took one of the 9 tiles left past the sixteen labs)
function ConnectPipes.open_ends(player)
  local keep, order = {}, storage.floorplan_order;
  local stage = order and MilestoneGoalTask.stages(order)[Floorplan.stage_now(player)];
  if(not stage) then return keep; end
  for i, section in ipairs(MilestoneGoalTask.ORDERS[order]) do
    if(section.milestone == stage.milestone and section.power) then return keep; end
  end
  for i, types in ipairs({{"lab"}, {"boiler", "generator"}}) do
    local left = player.surface.find_entities_filtered{force=player.force, type=types};
    while(#left > 0) do
      local row = {table.remove(left)};
      for j, one in ipairs(row) do -- (the list grows meanwhile)
        for n = #left, 1, -1 do
          local at = left[n].position;
          if(math.abs(at.x - one.position.x) <= NEAR and math.abs(at.y - one.position.y) <= NEAR) then
            row[#row + 1] = table.remove(left, n);
          end
        end
      end
      if(#row >= ROW) then keep_ends(player, row, keep); end
    end
  end
  return keep;
end

-- Our buildings of `type` that stand (asked of the game: going through every
-- blueprint took 3 ms a look, 2026-12-11).
local function standing(player, type)
  return player.surface.find_entities_filtered{force=player.force, name=type};
end

-- The first entity of ours of a blueprint whose `field` is `fluid`, that `wanted` takes, or nil.
local function of_blueprint(player, field, fluid, wanted)
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    if(blueprint[field] == fluid) then
      for j, building in ipairs(blueprint.buildings) do
        local entity = building.entity;
        if(entity and entity.valid and wanted(entity)) then return entity; end
      end
    end
  end
  return nil;
end

-- The tank of ours that holds `fluid` (a blueprint's `fluid_out`), or nil.
function ConnectPipes.tank(player, fluid)
  return of_blueprint(player, "fluid_out", fluid, function(e) return e.type == "storage-tank"; end);
end

-- A network of pipes wider or higher than EXTENT tiles gives nothing to any machine, whatever it holds (status
-- pipeline_overextended; default_pipeline_extent of the game's utility constants, pumps aside); SLACK is kept for the
-- detours of a line.
ConnectPipes.EXTENT = 320;
ConnectPipes.SLACK = 20;

-- The box round the pipes, tanks and pipe ends that hold `fluid` with our tank of it, or nil without a tank.
function ConnectPipes.extent(player, fluid)
  local tank = ConnectPipes.tank(player, fluid);
  return tank and tank.get_fluid_segment_extent_bounding_box(1);
end

-- Whether a well at `position` (3 x 3 tiles) can be piped into the network of `box` (ConnectPipes.extent) without
-- stretching it past the limit. With no network yet, any can.
function ConnectPipes.in_extent(box, position)
  if(not box) then return true; end
  local limit = ConnectPipes.EXTENT - ConnectPipes.SLACK;
  return math.max(box.right_bottom.x, position.x + 1.5) - math.min(box.left_top.x, position.x - 1.5) <= limit and
    math.max(box.right_bottom.y, position.y + 1.5) - math.min(box.left_top.y, position.y - 1.5) <= limit;
end

-- The lines wanted: {{from=, to=}, ...}, `to` being the end that joins `from`'s fluid segment (a tank):
-- every pumpjack into the oil port, the tank of every further blueprint with the same `fluid_out` onto the first one's
-- (each Refinery has a tank of its own, and what takes the gas is piped to the first: the second would feed nothing,
-- 2026-12-24), the `joins` of every blueprint that has some, each from the tank of its fluid, and the machine of every
-- blueprint with a `fluid_in` onto its tank, once all its `joins` are made: with no water, or no way out for its gas, a
-- refinery would only keep crude from the others.
local function wanted(player)
  local lines = {};
  local port = of_blueprint(player, "port_of", "crude-oil", function(e) return e.type == "storage-tank"; end) or
    standing(player, "storage-tank")[1];
  if(port) then
    for i, pumpjack in ipairs(standing(player, "pumpjack")) do
      lines[#lines + 1] = {taker=pumpjack, tank=port, from=pumpjack, to=port};
    end
  end
  local first = {};
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    for j, building in ipairs(blueprint.fluid_out and blueprint.buildings or {}) do
      local entity = building.entity;
      if(entity and entity.valid and entity.type == "storage-tank") then
        local tank = first[blueprint.fluid_out];
        if(tank) then
          lines[#lines + 1] = {taker=entity, tank=tank, from=entity, to=tank};
        else
          first[blueprint.fluid_out] = entity;
        end
        break; -- (the one ConnectPipes.tank finds: another tank of the same blueprint may hold another fluid)
      end
    end
  end
  for i, blueprint in ipairs(Rule.blueprints(player)) do
    local joined = true;
    for j, building in ipairs(blueprint.joins and blueprint.buildings or {}) do
      local fluid, entity = blueprint.joins[j], building.entity;
      if(fluid) then
        local tank = ConnectPipes.tank(player, fluid);
        if(tank and entity and entity.valid) then
          lines[#lines + 1] = {taker=entity, tank=tank, from=tank, to=entity};
          joined = joined and ConnectPipes.joined(entity, tank);
        else
          joined = false;
        end
      end
    end
    local tank = joined and blueprint.fluid_in and ConnectPipes.tank(player, blueprint.fluid_in);
    if(tank) then
      for j, building in ipairs(blueprint.buildings) do
        local entity = building.entity;
        local takes = blueprint.fluid_in_at and j == blueprint.fluid_in_at or
          (not blueprint.fluid_in_at and building.type ~= "pipe" and entity and entity.valid and
            entity.type == "assembling-machine");
        if(takes and entity and entity.valid) then
          lines[#lines + 1] = {taker=entity, tank=tank, from=tank, to=entity};
        end
      end
    end
  end
  return lines;
end

-- ticks between looks: a pipe is in no hurry
ConnectPipes.LOOK = 600;
ConnectPipes.RETRY = 7200; -- ticks before a line that broke off, or had no way, is planned again
ConnectPipes.TRIES = 5;    -- plans of one line at most

-- The last piece of `path` that the fluid of `source` gets into and a further pipe can join, or nil.
local function end_of(player, path, source)
  -- (a pumpjack is in no segment itself: what stands at its output is)
  local first = source;
  if(source.type == "mining-drill") then first = source.get_fluid_box_pipe_connections(1)[1].target; end
  local segment = first and first.get_fluid_segment_id(1);
  if(not segment) then return nil; end
  for i = #path, 1, -1 do
    local piece = player.surface.find_entities_filtered{force=player.force, name=path[i].type or "pipe",
      position=path[i].position}[1];
    if(piece and piece.get_fluid_segment_id(1) == segment) then
      for j, t in ipairs(joints(piece)) do
        if(player.surface.can_place_entity{name="pipe", position={t[1] + 0.5, t[2] + 0.5}, force=player.force}) then
          return piece;
        end
      end
    end
  end
  return nil;
end

-- The way to `to` from a pipe that `tank` is on already, for when no way leaves the tank itself: {path, the pipe}, or nil.
-- (seed 4, 2026-12-26: two of the acid tank's four outlets are on water, the plant and the first line have the others, so the
-- second taker of the acid got none.) Of the plain pipes with a free side the nearest to `to` are tried.
function ConnectPipes.branch(player, tank, to, keep)
  local segment = tank.get_fluid_segment_id(1);
  local pipes = {};
  for i, pipe in ipairs(player.surface.find_entities_filtered{force=player.force, type="pipe"}) do
    if(segment and pipe.get_fluid_segment_id(1) == segment) then
      for j, t in ipairs(joints(pipe)) do
        if(player.surface.can_place_entity{name="pipe", position={t[1] + 0.5, t[2] + 0.5}, force=player.force}) then
          pipes[#pipes + 1] = pipe;
          break;
        end
      end
    end
  end
  table.sort(pipes, function(a, b)
    local da, db = util.distance(to.position, a.position), util.distance(to.position, b.position);
    if(da ~= db) then return da < db; end
    return a.unit_number < b.unit_number;
  end);
  for i = 1, math.min(#pipes, TAPS) do
    local path = ConnectPipes.path(player, pipes[i], to, nil, keep);
    if(path) then return path, pipes[i]; end
  end
  return nil;
end

-- The way of `line` from `from`: {path, the piece it starts at}, or nil.
local function way_of(player, from, line, keep)
  local path = ConnectPipes.path(player, from, line.to, line.from.type == "mining-drill", keep);
  if(not path and from.type == "storage-tank") then return ConnectPipes.branch(player, from, line.to, keep); end
  return path, from;
end

function ConnectPipes:run(context)
  local player = context.player;
  storage.pipes_look = storage.pipes_look or {};
  if(game.tick < (storage.pipes_look[player.index] or 0)) then return nil; end
  storage.pipes_look[player.index] = game.tick + ConnectPipes.LOOK;
  for i, line in ipairs(wanted(player)) do
    storage.pipes_laid = storage.pipes_laid or {};
    local id = line.taker.unit_number;
    local state = storage.pipes_laid[id];
    if(storage.pipes_broke and storage.pipes_broke[id] and state) then
      storage.pipes_broke[id] = nil;
      state.again = game.tick + ConnectPipes.RETRY;
    end
    local due = state == nil or (state.again ~= nil and game.tick >= state.again and state.tries < ConnectPipes.TRIES);
    if(due and not ConnectPipes.joined(line.taker, line.tank)) then
      state = state or {tries=0, path={}};
      storage.pipes_laid[id] = state;
      state.tries, state.again = state.tries + 1, nil;
      -- (from where the fluid got to on what was laid before; nothing of it, from the start)
      local from = end_of(player, state.path, line.from) or line.from;
      local keep = ConnectPipes.open_ends(player);
      local path, start = way_of(player, from, line, keep);
      if(not path and next(keep)) then path, start = way_of(player, from, line); end -- (the only way)
      if(path) then
        for j, piece in ipairs(path) do state.path[#state.path + 1] = piece; end
        log("A line of " .. #path .. " pipe pieces from the " .. start.name .. " at " .. start.position.x ..
          ", " .. start.position.y .. " to the " .. line.to.name .. " at " .. line.to.position.x .. ", " ..
          line.to.position.y, "INFO");
        return {LayBeltTask:new{type="pipe", path=path, line=id}};
      end
      state.again = game.tick + ConnectPipes.RETRY;
      log("No way for a pipe to the " .. line.taker.name .. " at " .. line.taker.position.x .. ", " ..
        line.taker.position.y, "WARN");
    end
  end
  return nil;
end
