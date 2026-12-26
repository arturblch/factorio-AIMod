require 'util/floorplan'
require 'util/logger'

local log = Logger.makeLogger("Floorplan");

--[[
  Floorplan in the game: the plan of the whole build order made once, when the
  bot is set up (Floorplan.compute, util/floorplan.lua), and what the bot asks
  of it while it builds. storage.floorplan[player.index]:
   - cells: {[slot] = {x=, y= (the corner), name=, from=, till= (stage
     indices, till nil: for good), after= (the item of a head straight at a
     sender's end, Floorplan.ALL: every head, a copy of a stack), before= (the items of its ends straight on a
     taker's head, "a|b"), turned= (the last belts of its ends turned aside, Plan:turn_ends), kept= (a power row's: the tile keys past its coal belt)}}; a slot is "<stage key>#<n>" or, a fill pair's,
     "<stage key>#f<pair>.<n>" (StageTask:slot_of);
   - nets: {{o=, t= (slots), item=, w=, from=, till=, tiles={{x, y, dir 0..3,
     kind "b"|"i"|"o"}} or nil (no way), and on the coal bus: tap={x=, y=, d=
     (the bus's tile and way), sx=, sy= (the splitter's other half), on= (the
     id of the net split)}, whose tiles start past the splitter, or join={x=,
     y=, d= (into the bus), on=}, o's end coming into the bus's side (t: only
     what the net is counted to); failed= once the game gives a tap or a join
     up (connect_belts)}};
   - row_y: the height of the furnace row;
   - fills: {[stage key] = pairs placed}, stage_index: {[stage key] = i};
   - reserved: {[tile key] = {{id=, from=, till=, port=, kept=}}}: the ground of every cell
     and planned belt, kept from anything else that stands at the same time
     (Floorplan.covers).
  A cell whose spot the game no longer takes is placed anew (Floorplan.replan:
  the others stay), or refused with the reason when no spot lets its belts
  through; one given up on is let go (Floorplan.release).
]]

Floorplan.CHUNKS = 8; -- chunks generated and planned on round the landing
Floorplan.PROFILE = false; -- the time of each step of the plan to the game's log

local key = SiteMap.key;
local INF = math.huge;
local floor = math.floor;
local DIR16 = {[0]=defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west};
local DIR4 = {[defines.direction.north]=0, [defines.direction.east]=1, [defines.direction.south]=2, [defines.direction.west]=3};
Floorplan.DIR16, Floorplan.DIR4 = DIR16, DIR4;

function Floorplan.get(player)
  return storage.floorplan and storage.floorplan[player.index];
end

local function box()
  local r = Floorplan.CHUNKS * 32;
  return {x0=-r, y0=-r, x1=r + 31, y1=r + 31};
end

-- A Plan of `order` on the map as it stands, with what storage holds put back
-- into it but for slot `except` and its nets (nil: nothing put back).
-- (`sections`: the copies of a stack as the cells they are stored as.)
local function plan_of(player, fp, sections)
  local surface = player.surface;
  local map = SiteMap.scan(surface, player.force, box());
  local stages = MilestoneGoalTask.stages(fp and fp.order or storage.floorplan_order or AIMod.DEFAULT_ORDER);
  return Floorplan.new{map=map, stages=stages, library=BlueprintLibrary.get, variants=BlueprintLibrary.variants,
    seed=surface.map_gen_settings.seed, replace=Rules.on(player, "replace_burners"),
    turns=(storage.orientation or {}).turns, landing={0, 0}, row_y=fp and fp.row_y, sections=sections}, stages;
end

-- Holds the tiles of `keys` for id (a cell's buildings, the tiles ahead of
-- its ends and behind its heads (`port`), the tile past a power row's coal belt
-- (`kept`), a net's belt).
local function reserve(fp, id, keys, from, till, port, kept)
  for i, k in ipairs(keys) do
    local list = fp.reserved[k];
    if(not list) then list = {}; fp.reserved[k] = list; end
    list[#list + 1] = {id=id, from=from, till=till, port=port, kept=kept};
  end
end
local function unreserve(fp, id)
  for k, list in pairs(fp.reserved) do
    local kept = {};
    for i, r in ipairs(list) do if(r.id ~= id) then kept[#kept + 1] = r; end end
    fp.reserved[k] = #kept > 0 and kept or nil;
  end
end
local function finite(v) return v ~= INF and v or nil; end
local function net_id(n) return n.o .. ">" .. n.t .. "|" .. n.item; end
Floorplan.net_id = net_id;

local function store_cell(fp, c)
  fp.cells[c.id] = {x=c.at.x, y=c.at.y, after=c.at.after, before=c.at.before, name=c.name, from=c.from, till=finite(c.till),
    over=c.over and true or nil, -- (burner drills go for it)
    tail=c.tail and true or nil, -- (its blueprint's tail, carrying on a row)
    turned=c.turned, -- (ends turned aside, off a line of another item)
    orient=c.orient, -- (turned otherwise than the base: a power row)
    kept=c.bp.power and c.bp.reserved and c.kept_keys or nil, -- (past its coal belt: free once it is built too)
    reserve=c.reserve and true or nil}; -- (ground kept, never built: release_unbuilt leaves it)
  reserve(fp, c.id, c.bld_keys or {}, c.from, finite(c.till));
  reserve(fp, c.id, c.prt_keys or {}, c.from, finite(c.till), true);
end
local function store_net(fp, n)
  local tiles;
  if(n.path) then
    tiles = {};
    for i, t in ipairs(n.path.tiles) do tiles[i] = {t[1], t[2], t[3], t[4]}; end
  end
  local stored = {o=n.o.id, t=n.t.id, item=n.item, w=n.w, from=n.from, till=finite(n.till), tiles=tiles,
    tap=n.tap, join=n.join};
  fp.nets[#fp.nets + 1] = stored;
  local keys = {};
  for i, t in ipairs(tiles or {}) do keys[i] = key(t[1], t[2]); end
  if(n.tap) then keys[#keys + 1] = key(n.tap.sx, n.tap.sy); end
  reserve(fp, net_id(stored), keys, n.from, finite(n.till));
end

--[[
  The plan of build order `order` for `player`'s base, made now and kept in
  storage (the chunks round the landing are generated first). One call: a
  few seconds of the game standing still.
]]
function Floorplan.compute(player, order)
  local surface = player.surface;
  surface.request_to_generate_chunks({0, 0}, Floorplan.CHUNKS);
  surface.force_generate_chunk_requests();
  local profiler = helpers.create_profiler();
  storage.floorplan_order = order;
  local P, stages = plan_of(player, {order=order});
  local timers = {};
  if(Floorplan.PROFILE) then
    -- (where the time goes: each method's calls summed, nested ones counted in each)
    for i, name in ipairs({"place", "candidates", "try_at", "settle", "improve", "route_all", "place_burner", "autoplace"}) do
      local f, acc = P[name], helpers.create_profiler(true);
      timers[name] = acc;
      P[name] = function(...)
        local t = helpers.create_profiler();
        local a, b, c = f(...);
        t.stop();
        acc.add(t);
        return a, b, c;
      end
    end
  end
  Router.stats = Floorplan.PROFILE and {calls=0, visits=0, fails=0, fail_visits=0} or nil;
  local stats = P:place_all();
  if(Router.stats) then _G.log("[Floorplan] routes " .. serpent.line(Router.stats)); Router.stats = nil; end
  for name, acc in pairs(timers) do _G.log{"", "[Floorplan] ", name, " ", acc}; end
  profiler.stop();
  local fp = {order=order, cells={}, nets={}, fills=P.fills, stage_index={}, reserved={}, stats=stats, row_y=P.row_y};
  -- (the ore the bot keeps away from while the stages up to `upto` run)
  if(P.far_upto > 0) then
    fp.far = {rects=P:far_rects(), upto=P.far_upto};
    for i, r in ipairs(fp.far.rects) do
      log("  far ore, closed until stage " .. P.far_upto .. ": " .. r.ore .. " (" .. r.x0 .. ", " .. r.y0 .. ")-(" .. r.x1 .. ", " .. r.y1 .. ")", "INFO");
    end
  end
  -- (what the ground holds to mine, for the stages that follow the speedrun's drills; nothing is built from it yet)
  for i, line in ipairs(Capacity.report(P:capacity())) do log(line, "INFO"); end
  for i, st in ipairs(stages) do fp.stage_index[st.key] = i; end
  local left = {};
  for i, c in ipairs(P.cells) do
    if(c.at) then store_cell(fp, c); else left[#left + 1] = c.id .. " " .. c.name; end
    if(c.at and (c.tail or c.bp.power)) then
      log("  " .. c.id .. " " .. c.bp.name .. " at " .. c.at.x .. ", " .. c.at.y, "INFO");
    end
    if(c.over) then
      local old = {};
      for j, o in ipairs(c.over) do old[j] = o.id .. " " .. o.name; end
      log("  " .. c.id .. " " .. c.name .. " has taken down: " .. table.concat(old, ", "), "INFO");
    end
  end
  if(#left > 0) then log("  not placed (the bot's search when built): " .. table.concat(left, ", "), "INFO"); end
  for i, n in ipairs(P.nets) do
    store_net(fp, n);
    log("  belt " .. net_id(fp.nets[#fp.nets]) .. ": " .. (n.path and (#n.path.tiles .. " tiles, " .. n.path.ug .. " underground") or "no way") ..
      (n.tap and (", split off at " .. n.tap.x .. ", " .. n.tap.y) or n.join and (", into the side at " .. n.join.x .. ", " .. n.join.y) or ""), "INFO");
  end
  storage.floorplan = storage.floorplan or {};
  storage.floorplan[player.index] = fp;
  log("Plan of " .. order .. ": " .. stats.placed .. " of " .. stats.cells .. " blueprints placed, " .. stats.nets ..
    " belts (" .. stats.no_way .. " with no way), " .. stats.rounds .. " rounds, " .. stats.moves .. " moves", "INFO");
  _G.log{"", "[Floorplan] computed in ", profiler};
  return fp;
end

-- What holds tile (x, y) in the plan for something other than `slot`
-- standing at the same time as it (a slot not in the plan: from stage `from`
-- on, or from the start): the id of the cell or belt, or nil. A head in line
-- (`in_line`, BuildBlueprintTask) stands on the tile ahead of a sender's end, a
-- tail's first belt (`in_line.joint`: its tile key) on the one the row before keeps.
function Floorplan.held_by(player, x, y, slot, from, in_line)
  local fp = Floorplan.get(player);
  local tx, ty = floor(x), floor(y);
  local list = fp and fp.reserved[key(tx, ty)];
  if(not list) then return nil; end
  local me = slot and fp.cells[slot];
  local a_from, a_till = me and me.from or from or 0, me and me.till or INF;
  local here = in_line and in_line[tx .. "," .. ty];
  for i, r in ipairs(list) do
    if(r.id ~= slot and r.from < a_till and a_from < (r.till or INF) and not (r.port and here)
        and not (r.kept and in_line and in_line.joint == tx .. "," .. ty)) then return r.id; end
  end
  return nil;
end
function Floorplan.covers(player, x, y, slot, from, in_line)
  return Floorplan.held_by(player, x, y, slot, from, in_line) ~= nil;
end

-- Slot's blueprint stands (BuildBlueprintTask has its buildings placed): its
-- ground is what stands on it from now on, the plan lets it go, but for the tile
-- past a power row's coal belt: nothing stands there, and nothing is to but a tail.
function Floorplan.built(player, slot)
  local fp = Floorplan.get(player);
  if(fp and slot and fp.cells[slot]) then
    local cell = fp.cells[slot];
    unreserve(fp, slot);
    if(cell.kept) then reserve(fp, slot, cell.kept, cell.from, cell.till, nil, true); end
    cell.built = true;
  end
end

-- Why `task`'s blueprint does not fit at `position` (the center of its tile
-- (0, 0)), as BuildBlueprintTask:canBuildAtPosition and partialFit see it: the
-- first thing wrong, for the log.
function Floorplan.why(player, task, position)
  local surface, bp = player.surface, task.blueprint;
  local corner = {x=floor(position.x), y=floor(position.y)};
  local function tile_why(x, y, item)
    local tile = surface.get_tile(x, y);
    if(not tile.valid) then return "no tile"; end
    local water = tile.collides_with("water_tile");
    if(item and item.tile == "water") then
      if(not water) then return "no water before the pump"; end
    elseif(water and not (item and item.shore)) then
      return "water";
    end
    if(Floorplan.far(player, x, y)) then return "far ore, closed for now"; end
    local held = Floorplan.held_by(player, x, y, task.slot, Floorplan.stage_now(player), task.in_line);
    if(held) then return "held for " .. held; end
    if(task:onPortTile(player, {x=x + 0.5, y=y + 0.5})) then return "the tile beside a line's end"; end
    local area = {{x + 0.1, y + 0.1}, {x + 0.9, y + 0.9}};
    for i, e in pairs(surface.find_entities_filtered{area=area, force=player.force}) do
      if(e.type ~= "character" and not (task.reusing and task.reusing[e.unit_number])) then return "ours: " .. e.name; end
    end
    if(surface.count_entities_filtered{area=area, type="cliff", limit=1} > 0) then return "a cliff"; end
    local ore = surface.find_entities_filtered{area=area, type="resource", limit=1}[1];
    if(bp.resource == nil and not bp.shared and ore) then return "ore " .. ore.name; end
    if(item and item.resource and not (ore and ore.name == item.resource)) then return "no " .. item.resource .. " under a drill"; end
    return nil;
  end
  local function at(x, y, why) return why .. " at " .. x .. ", " .. y; end
  if(bp.partial) then
    local drills = 0;
    for i, b in ipairs(bp.buildings) do
      local area = BlueprintString.footprint(prototypes.entity[b.type],
        {x=corner.x + b.position.x, y=corner.y + b.position.y}, b.direction or defines.direction.north);
      if(prototypes.entity[b.type].type == "mining-drill") then
        drills = drills + 1;
      else
        for x = area.x0, area.x1 do
          for y = area.y0, area.y1 do
            local why = tile_why(x, y, nil);
            if(why) then return at(x, y, b.type .. ": " .. why); end
          end
        end
      end
    end
    if(not task:portsFree(surface, player.force, corner)) then return "the tile beside an end or a head is taken"; end
    local skip, kept = task:partialFit(player, position);
    return "drills that fit: " .. tostring(kept or 0) .. " of " .. drills;
  end
  for i, item in pairs(bp.geometry) do
    local x, y = floor(position.x + item.position.x), floor(position.y + item.position.y);
    local why = tile_why(x, y, item);
    if(why) then return at(x, y, why); end
  end
  if(not task:keepsLanes(player, position)) then return "no lane round it"; end
  if(not task:portsFree(surface, player.force, corner)) then return "the tile beside an end or a head is taken"; end
  if(not task:drillsMineOnlyTheirResource(surface, corner)) then return "a drill would mine other ore"; end
  return "the pump: the tile rules of the game";
end

-- covers as a function of (x, y) for what is laid now and stays (a belt or
-- poles not in the plan): the ground of whatever of the plan stands now or comes
-- later, but for the ids of `except`.
function Floorplan.avoid(player, except)
  local fp = Floorplan.get(player);
  if(not fp) then return nil; end
  local now = Floorplan.stage_now(player);
  return function(x, y)
    for i, r in ipairs(fp.reserved[key(floor(x), floor(y))] or {}) do
      if(not (except and except[r.id]) and now < (r.till or INF)) then return true; end
    end
    return false;
  end
end

-- The ground held for the power tails not built yet (cells with `tail`), as a function of (x, y), or nil.
function Floorplan.tails(player)
  local fp = Floorplan.get(player);
  if(not fp) then return nil; end
  return function(x, y)
    for i, r in ipairs(fp.reserved[key(floor(x), floor(y))] or {}) do
      local cell = fp.cells[r.id];
      if(cell and cell.tail) then return true; end
    end
    return false;
  end
end

-- The index of the stage running now (the first not through), for what is not in the plan.
-- Whether (x, y) lies on far ore the bot keeps away from at this stage: building there and mining there
-- (see Floorplan.C.FAR_*). Nothing is closed without a plan or once the stages up to FAR_UNTIL are past.
function Floorplan.far(player, x, y)
  local fp = Floorplan.get(player);
  local far = fp and fp.far;
  if(not far or Floorplan.stage_now(player) > far.upto) then return false; end
  for i, r in ipairs(far.rects) do
    if(x >= r.x0 and x < r.x1 + 1 and y >= r.y0 and y < r.y1 + 1) then return true; end
  end
  return false;
end

function Floorplan.stage_now(player)
  local fp = Floorplan.get(player);
  return fp and storage.floorplan_stage and storage.floorplan_stage[player.index] or 0;
end
function Floorplan.set_stage(player, stage_key)
  local fp = Floorplan.get(player);
  if(not fp or not fp.stage_index[stage_key]) then return; end
  storage.floorplan_stage = storage.floorplan_stage or {};
  storage.floorplan_stage[player.index] = fp.stage_index[stage_key];
end

-- Lets slot go: a blueprint given up on keeps no ground, and its belts go too.
function Floorplan.release(player, slot)
  local fp = Floorplan.get(player);
  if(not (fp and slot and fp.cells[slot])) then return; end
  fp.cells[slot] = nil;
  unreserve(fp, slot);
  local kept = {};
  for i, n in ipairs(fp.nets) do
    -- (a column joining the bus stands without the block its belt is counted to)
    if(n.o == slot or (n.t == slot and not n.join)) then unreserve(fp, net_id(n)); else kept[#kept + 1] = n; end
  end
  fp.nets = kept;
end

-- Lets go of the slots of stage `key` that stand unbuilt now it is through (a fill that found no place, a blueprint
-- given up on): their lines will not come, and what they were to feed is free for another end.
function Floorplan.release_unbuilt(player, key)
  local fp = Floorplan.get(player);
  if(not (fp and key)) then return; end
  local prefix, gone = key .. "#", {};
  for slot, cell in pairs(fp.cells) do
    if(slot:sub(1, #prefix) == prefix and not cell.built and not cell.reserve) then gone[#gone + 1] = slot; end
  end
  table.sort(gone);
  for i, slot in ipairs(gone) do
    log("Stage " .. key .. " is through without " .. slot .. " " .. fp.cells[slot].name .. ": released from the plan", "INFO");
    Floorplan.release(player, slot);
  end
end

-- The planned net from slot o's end to slot t's head of `item`, or nil.
function Floorplan.net(player, o, t, item)
  local fp = Floorplan.get(player);
  for i, n in ipairs(fp and fp.nets or {}) do
    if(n.o == o and n.t == t and n.item == item) then return n; end
  end
  return nil;
end
-- The planned net leaving slot o's end of `item` (kind "out") or reaching slot t's head ("in"), or nil.
function Floorplan.net_at(player, slot, item, kind)
  local fp = Floorplan.get(player);
  for i, n in ipairs(fp and fp.nets or {}) do
    -- (a tap is not its column's own line, nor a join the head's)
    if(n.item == item and not n.failed and
        ((kind == "out" and n.o == slot and not n.tap) or (kind == "in" and n.t == slot and not n.join))) then return n; end
  end
  return nil;
end

-- The head of `blueprint` taking `item` (Floorplan.ALL: every head) at corner: {["x,y"] = building index}
-- (BuildBlueprintTask.in_line). With `before` ("a|b") the ends sending those too: what they lead straight onto may stand
-- already, and the tile behind its head is this end's. Without it the second circuit line gave way to the engine line
-- built before it and stood apart, the products of the first with no way on (seed 4, 2026-12-22).
function Floorplan.in_line_of(blueprint, corner, item, before)
  local heads;
  for i, port in ipairs(before and blueprint.ports or {}) do
    if(port.kind == "out" and ("|" .. before .. "|"):find("|" .. port.item .. "|", 1, true)) then
      local b = blueprint.buildings[port.index];
      heads = heads or {};
      heads[floor(corner.x + b.position.x) .. "," .. floor(corner.y + b.position.y)] = port.index;
    end
  end
  for i, port in ipairs(item and blueprint.ports or {}) do
    if(port.kind == "in" and (port.item == item or item == Floorplan.ALL)) then
      local b = blueprint.buildings[port.index];
      heads = heads or {};
      heads[floor(corner.x + b.position.x) .. "," .. floor(corner.y + b.position.y)] = port.index;
      if(item ~= Floorplan.ALL) then break; end
    end
  end
  if(heads and item == Floorplan.ALL) then Floorplan.carry_tiles(blueprint, corner, heads); end
  return heads;
end

-- The tiles of a copy of `blueprint` at `corner` stacked on the one before (straight on its ends, the step its
-- extent along the line) where a belt of its own carries the line of an end of the one before straight on though
-- it is no head: the belt of packs of a science segment (2026-12-17), which the one before sends on and this one
-- adds to. Added to `tiles` (tile key -> the end's index), which the spot checks let a line's end lead onto.
function Floorplan.carry_tiles(blueprint, corner, tiles)
  local min_x, min_y, max_x, max_y = math.huge, math.huge, -math.huge, -math.huge;
  for i, g in pairs(blueprint.geometry or {}) do
    min_x, max_x = math.min(min_x, g.position.x), math.max(max_x, g.position.x);
    min_y, max_y = math.min(min_y, g.position.y), math.max(max_y, g.position.y);
  end
  local V = {[defines.direction.north]={0, -1}, [defines.direction.east]={1, 0},
    [defines.direction.south]={0, 1}, [defines.direction.west]={-1, 0}};
  for i, port in ipairs(blueprint.ports or {}) do
    local b = blueprint.buildings[port.index];
    local v = port.kind == "out" and V[b.direction or defines.direction.north];
    if(v) then
      local step = {x=v[1] * (max_x - min_x + 1), y=v[2] * (max_y - min_y + 1)};
      -- the end of the copy before stands at this end's place less the step; the tile beside it is this copy's
      local x, y = b.position.x - step.x + v[1], b.position.y - step.y + v[2];
      for j, other in ipairs(blueprint.buildings) do
        if(other.type == b.type and other.position.x == x and other.position.y == y and other.direction == b.direction) then
          local key = floor(corner.x + x) .. "," .. floor(corner.y + y);
          tiles[key] = tiles[key] or port.index;
        end
      end
    end
  end
  return tiles;
end

-- Whether the spot (x, y corner, after, before) fits `task` in the game; sets task.skip
-- of a drill column. The planned ground is the task's own (task.slot). With
-- `burners` (BuildBlueprintTask:burners) those under it may go (task.take_down).
local function fits(player, task, x, y, after, before, burners)
  local position = {x=x + 0.5, y=y + 0.5};
  if(task:isBadSpot(position)) then return nil; end
  task.in_plan = true;
  task.in_line = Floorplan.in_line_of(task.blueprint, {x=x, y=y}, after, before);
  local ok;
  if(task.blueprint.partial) then
    task.over = burners and burners.entities or nil;
    local skip = task:partialFit(player, position);
    task.over = nil;
    if(skip) then
      task.skip, ok = skip, true;
      task.take_down = burners and task:under(player, position, skip, burners) or nil;
    end
  else
    ok = task:canBuildAtPosition(player, position);
  end
  task.in_line = nil;
  if(not ok) then task.in_plan = nil; return nil; end
  return position;
end

-- `blueprint` with the belts of `turned` ({{index=, d= (0..3)}}, Plan:turn_ends) facing that way: a copy, the library's
-- own is every block's.
function Floorplan.with_turned(blueprint, turned)
  local copy = setmetatable({}, getmetatable(blueprint));
  for field, v in pairs(blueprint) do copy[field] = v; end
  copy.buildings = {};
  for i, building in ipairs(blueprint.buildings) do copy.buildings[i] = building; end
  for i, e in ipairs(turned) do
    local building = {};
    for field, v in pairs(blueprint.buildings[e.index]) do building[field] = v; end
    building.direction = DIR16[e.d];
    copy.buildings[e.index] = building;
  end
  return copy;
end

--[[
  The planned spot of `task` (a BuildBlueprintTask with a slot), placed anew
  if the game no longer takes it. nil when it has none (the bot's own search
  then); nil and the reason when it has belts in the plan and no spot for them
  (Floorplan.replan): it is not to be built.
]]
function Floorplan.spot(player, task)
  local fp = Floorplan.get(player);
  local cell = fp and task.slot and fp.cells[task.slot];
  if(not cell or cell.name ~= task.blueprint.name) then return nil; end
  if(cell.orient and not cell.tail) then task.blueprint = BlueprintLibrary.get(cell.name, cell.orient); end
  -- (before the spot is checked: the line it is turned off may lie there already)
  if(cell.turned) then task.blueprint = Floorplan.with_turned(task.blueprint, cell.turned); end
  -- (against a column's burner buildings: BuildBlueprintTask:findAtColumn finds
  -- the spot, the ground the plan holds beside the column being its own)
  if(task.blueprint.shared) then return nil; end
  -- (planned to carry on a row: BuildBlueprintTask:findAtTail looks there first; it found no row to carry on,
  -- so the whole row goes elsewhere)
  if(cell.tail) then return Floorplan.replan(player, task); end
  local burners = cell.over and Rules.on(player, "replace_burners") and task:burners(player) or nil;
  local position = fits(player, task, cell.x, cell.y, cell.after, cell.before, burners);
  if(position) then return position; end
  task.in_plan, task.in_line = true, Floorplan.in_line_of(task.blueprint, {x=cell.x, y=cell.y}, cell.after, cell.before);
  local why = Floorplan.why(player, task, {x=cell.x + 0.5, y=cell.y + 0.5});
  task.in_plan, task.in_line = nil, nil;
  log("The planned spot of " .. task.slot .. " " .. cell.name .. " at " .. cell.x .. ", " .. cell.y .. " no longer fits (" ..
    why .. "): placing it anew", "WARN");
  return Floorplan.replan(player, task, why);
end

--[[
  Slot task.slot placed anew on the map as it stands, everything else of the
  plan where it is; its belts routed again. The position, or nil (the cell
  let go): with the reason where it has belts in the plan and no spot takes it
  ("no room") or lets every belt through that had a way ("no way"), as it is
  not built then (user, 2026-12-19: away from its belts it feeds nothing; a
  drill pair of 6 drills went 180 tiles off, seed 4). One with no belts is the
  bot's own search's. `why`: (optional) what is wrong with the planned spot.
]]
function Floorplan.replan(player, task, why)
  local fp = Floorplan.get(player);
  local slot = task.slot;
  -- (what its ends were turned off is not at the new spot)
  local was = fp.cells[slot];
  if(was and was.turned) then task.blueprint = BlueprintLibrary.get(was.name, was.orient); end
  local P = plan_of(player, fp, true);
  local s = P.cell[slot];
  if(not s) then Floorplan.release(player, slot); return nil; end
  for id, stored in pairs(fp.cells) do
    local c = P.cell[id];
    if(c and id ~= slot) then
      c.at, c.till = {x=stored.x, y=stored.y, after=stored.after, before=stored.before}, stored.till or INF;
      if(stored.orient) then P:turn(c, stored.orient); end
      if(stored.tail) then P:to_tail(c, stored.orient); end
    end
  end
  for i, c in ipairs(P.cells) do
    if(c.at) then P:put(c); end
  end
  local mine = {};
  for i, stored in ipairs(fp.nets) do
    local o, t = P.cell[stored.o], P.cell[stored.t];
    if(o and t) then
      local n = P:net(o, t, stored.item, stored.w);
      n.tap, n.join = stored.tap, stored.join;
      n.had = stored.tiles ~= nil and not stored.failed; -- (it had a way, so it is to have one)
      if(stored.o == slot or (stored.t == slot and not stored.join)) then
        mine[#mine + 1] = n;
        -- (the splitter's other half stays free of the cell placed anew)
        if(n.tap) then SiteMap.add(P.map.use, key(n.tap.sx, n.tap.sy), {from=n.from, till=n.till}); end
      elseif(stored.tiles) then
        local ug_at = {};
        for j, tile in ipairs(stored.tiles) do if(tile[4] ~= "b") then ug_at[key(tile[1], tile[2])] = true; end end
        n.path = {tiles=stored.tiles, ug=0, ug_at=ug_at};
        Router.put(P.map, n);
      end
    end
  end
  -- the spots the plan would give it now, best first, routed
  local cands;
  if((#s.shape.takes == 0 and #s.shape.sends == 0) or s.bp.power) then
    local found = (s.kind == "burner" and P:place_burner(s)) or P:autoplace(s);
    cands = found and {{x=s.at.x, y=s.at.y}} or {};
    s.at = nil;
    if(found and s.orient) then task.blueprint = s.bp; end
  else
    cands = P:candidates(s, mine);
  end
  local best, bc;
  local room, blocked = 0, nil; -- (the spots with room, the first belt that had no way from one)
  for i = 1, math.min(#cands, Floorplan.C.TOP * 2) do
    local c = cands[i];
    if(fits(player, task, c.x, c.y, c.after, c.before)) then
      room = room + 1;
      local v, lost = 0, {};
      if(#mine > 0) then v, lost = P:try_at(s, c, mine); end
      local shut;
      for j, n in ipairs(lost) do if(n.had) then shut = shut or n; end end
      blocked = blocked or shut;
      if(not shut and (not bc or v < bc)) then best, bc = c, v; end
    end
  end
  Floorplan.release(player, slot);
  if(not best) then
    log("No new spot for " .. slot .. " in the plan", "WARN");
    if(#mine == 0) then return nil; end
    if(blocked) then
      return nil, "no way for its belt of " .. blocked.item .. " from " .. blocked.o.id .. " " .. blocked.o.name .. " to " ..
        blocked.t.id .. " " .. blocked.t.name .. ", from any of the " .. room .. " spots with room";
    end
    return nil, "no room at its belts" .. (why and " (its planned spot: " .. why .. ")" or "");
  end
  P:settle(s, best, mine);
  store_cell(fp, s);
  for i, n in ipairs(mine) do store_net(fp, n); end
  log("Placed " .. slot .. " anew at " .. best.x .. ", " .. best.y, "INFO");
  return fits(player, task, best.x, best.y, best.after, best.before);
end

return Floorplan;
