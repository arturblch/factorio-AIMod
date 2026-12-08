require 'util/site_map'
require 'util/router'
require 'util/ratios'
require 'util/blueprint_string'

--[[
  Floorplan.make: the base laid out as a chip is, the whole build order at once
  (the planner's chip.js: keep the two in step;
  controllers/floorplan.lua is what the game asks of it).

  A blueprint of the order is a cell, the belt between two a net weighted by
  its flow (items a second). Cells ("R23#2", a fill pair's "R44#f3.1") stand
  from their stage until a later stage removes their name. In this order:
  - burner buildings on ore as near the landing as fits, drill columns on
    their ore (one short of room may have burners taken down for it,
    Floorplan.tight), power on the shore, then the rest in the order's order;
    a taker with no sender placed yet waits for the rest;
  - a taker's head is fed by the sender of its item standing by then with most
    flow left (ore at least CHAIN_MIN), each open end feeds one head;
  - a cell with nets goes where flow x estimated belt length is least (ten
    tiles off a drill column), of the best TOP the one whose belts the router
    really lays shortest; a drill column looks ahead to the taker after it;
  - every net routed together (Router.route_all), then the cells whose belts
    run furthest over their estimate moved in turn (simulated annealing, the
    map's seed: a map always gives the same plan), the best plan kept.
  The red science that stands against a burner column goes beside it as that
  column is placed (Plan:attach); other cells with no belt and no ore or water
  (labs) are left to the bot's search when they are built.
]]
Floorplan = Floorplan or {};

Floorplan.C = {
  TOP=4,          -- spots routed before one is taken
  LOOK=6,         -- spots of a drill column tried with its taker
  CANDS=60,       -- legal spots gathered for a cell
  ROUNDS=3, WORST=5, T0=20,   -- improvement: rounds, cells moved a round, starting temperature
  PULL=0.05,      -- a cell's pull to the landing per tile (the bot walks there and back)
  GAP_FAULT=1000, -- an ore belt shorter than ORE_GAP
  FAIL=150,       -- a net with no way costs as many tiles
  ORE_GAP=10,     -- belt tiles between a drill column and its furnaces (also BuildBlueprintTask:findAtSource)
  CHAIN_MIN=1.0,  -- ore a second left on a line for another block
  SPIRAL=110,     -- how far from its origin a cell is looked for
  COLUMN_TRIES=20000, SPOT_TRIES=8000,
  FILL_MAX=4,     -- pairs of a fill stage without fill_max
  -- The far ore: of each ore the FAR_KEEP patches nearest the landing may be built on and mined; the others
  -- (with FAR_MARGIN tiles round them) are closed to the cells of the stages up to the last one of milestone
  -- FAR_UNTIL (the bot does not go there; see Floorplan.far in controllers/floorplan.lua).
  FAR_KEEP=1, FAR_MARGIN=3, FAR_UNTIL="electric-mining-drill",
  -- Where an electric drill column gets fewer than TIGHT of its drills on free ground, the burner drills of
  -- its ore may be taken down for it (with what stands against them), for at least GAIN_MIN drills more and
  -- more ore than the burners dug (an electric drill digs as two burner ones). Floorplan.worth.
  TIGHT=2 / 3, GAIN_MIN=3,
};
local C = Floorplan.C;

local key, overlaps = SiteMap.key, SiteMap.overlaps;
local DXY = Router.DXY;
local INF = math.huge;
local floor, abs, min, max, sqrt, exp = math.floor, math.abs, math.min, math.max, math.sqrt, math.exp;
local EMPTY = {};
local DIR4 = {[0]=0, [4]=1, [8]=2, [12]=3};
local LINE = {[0]={0, 1}, [1]={-1, 0}, [2]={0, -1}, [3]={1, 0}};   -- the way the lines run (Orientation)

-- Whether a column of `electric` drills getting `free` on free ground has too little room.
function Floorplan.tight(electric, free)
  return electric > 0 and free < math.ceil(Floorplan.C.TIGHT * electric);
end
-- Whether `placed` drills against `free` are worth taking `burners` burner drills down for.
function Floorplan.worth(placed, free, burners)
  return placed - free >= Floorplan.C.GAIN_MIN and (placed - free) * 2 > burners;
end

local function is_ore(item) return item:sub(-4) == "-ore"; end
-- A list of items from a blueprint's `takes` or `sends` (an item or a list).
function Floorplan.items(v)
  if(type(v) == "string") then return {v}; end
  return v or {};
end
local function round(v) return floor(v + 0.5); end

local RATE;
local function rate()
  if(not RATE) then
    RATE = {ed=Ratios.drill("electric-mining-drill", "iron-ore"),
      furnace=Ratios.makes("stone-furnace", "iron-plate", "iron-plate"),
      belt=Ratios.belt("transport-belt")};
  end
  return RATE;
end

-- ---------------------------------------------------------------- shapes
--[[
  What the plan needs of a parsed blueprint (BlueprintString.parse), relative to
  its geometry tile (0, 0), the corner: the buildings' tiles ({index=, name=,
  kind=, x0=, y0=, x1=, y1=, drill=, mines=, water=}), w and h, the ports by
  item ({x, y, d}: the port belt's tile, d 0..3), the furnaces and how many
  drop on a belt of it, its electric drills, what its assemblers take a second.
]]
local shapes = setmetatable({}, {__mode="k"});
function Floorplan.shape(bp)
  if(shapes[bp]) then return shapes[bp]; end
  local sh = {parts={}, ports={["in"]={}, out={}}, w=0, h=0, furnaces=0, on_belt=0, electric=0, burners=0, wants={},
    takes=Floorplan.items(bp.takes), sends=Floorplan.items(bp.sends)};
  local owner = {};
  for i, b in ipairs(bp.buildings) do
    local proto = prototypes.entity[b.type];
    local dir = b.direction or defines.direction.north;
    local t = BlueprintString.footprint(proto, b.position, dir);
    local p = {index=i, name=b.type, kind=proto.type, x0=t.x0, y0=t.y0, x1=t.x1, y1=t.y1};
    if(proto.type == "mining-drill") then
      p.drill = true;
      p.mines = BlueprintString.mining_area(proto, b.position);
      if(b.type == "electric-mining-drill") then sh.electric = sh.electric + 1; else sh.burners = sh.burners + 1; end
    elseif(proto.type == "offshore-pump") then
      p.water = BlueprintString.water_tiles(proto, b.position, dir);
    elseif(proto.type == "furnace") then
      sh.furnaces = sh.furnaces + 1;
    elseif(proto.type == "assembling-machine" and b.recipe) then
      for j, ingredient in pairs(prototypes.recipe[b.recipe].ingredients) do
        sh.wants[ingredient.name] = (sh.wants[ingredient.name] or 0) + Ratios.uses(b.type, b.recipe, ingredient.name);
      end
    end
    for x = t.x0, t.x1 do for y = t.y0, t.y1 do owner[key(x, y)] = p; end end
    sh.parts[i] = p;
  end
  for i, g in ipairs(bp.geometry) do
    sh.w, sh.h = max(sh.w, g.position.x + 1), max(sh.h, g.position.y + 1);
  end
  -- the furnaces an inserter takes from onto a belt of the blueprint
  local on_belt = {};
  for i, b in ipairs(bp.buildings) do
    local proto = prototypes.entity[b.type];
    if(proto.type == "inserter") then
      local function at(v)
        local r = BlueprintString.rotate(v, b.direction or defines.direction.north);
        return owner[key(floor(b.position.x + r.x), floor(b.position.y + r.y))];
      end
      local from, to = at(proto.inserter_pickup_position), at(proto.inserter_drop_position);
      if(from and from.kind == "furnace" and to and (to.kind == "transport-belt" or to.kind == "underground-belt")) then
        on_belt[from] = true;
      end
    end
  end
  for p in pairs(on_belt) do sh.on_belt = sh.on_belt + 1; end
  for i, port in ipairs(bp.ports or {}) do
    local b = bp.buildings[port.index];
    if(not sh.ports[port.kind][port.item]) then
      sh.ports[port.kind][port.item] = {x=floor(b.position.x), y=floor(b.position.y), d=DIR4[b.direction or 0] or 0};
    end
  end
  shapes[bp] = sh;
  return sh;
end

-- ---------------------------------------------------------------- the plan
local Plan = {};
Plan.__index = Plan;
Floorplan.Plan = Plan;

local function kind_of(bp)
  local takes, sends = Floorplan.items(bp.takes), Floorplan.items(bp.sends);
  if(bp.shared) then return nil; end
  if(bp.power) then return "power"; end
  if(bp.resource and bp.partial) then return "column"; end
  if(bp.resource) then return "burner"; end
  if(#takes > 0 or #sends > 0) then return "net"; end
  return nil;   -- (labs: where the bot would put them, when they are built)
end
Floorplan.kind_of = kind_of;

--[[
  A plan to lay out: o.map (a SiteMap), o.stages (MilestoneGoalTask.stages:
  {key=, build=, fill=, fill_max=, remove=, needs=}), o.library(name) the
  parsed blueprint or nil, o.variants(name) its layouts (BlueprintLibrary.variants),
  o.seed, o.turns (the base's orientation), o.landing ({x, y}, the bot's start).
]]
function Floorplan.new(o)
  local P = setmetatable({map=o.map, stages=o.stages, cells={}, cell={}, nets={}, fills={},
    turns=(o.turns or 0) % 4, landing=o.landing or {0, 0}, ore_tiles=nil, patches=nil, replacing=o.replace ~= false}, Plan);
  P.rng = (o.seed or 1) % 2147483647;
  if(P.rng == 0) then P.rng = 1; end
  -- the last stage closed to the far ore (none: no milestone of that name among the stages)
  P.far_upto = 0;
  local far_until = o.far_until;
  if(far_until == nil) then far_until = C.FAR_UNTIL; end
  for i, st in ipairs(o.stages) do
    if(far_until and st.milestone == far_until) then P.far_upto = i; end
  end
  P.ug_from = INF;
  for i, st in ipairs(o.stages) do
    for j, id in ipairs(st.needs and st.needs.stages or EMPTY) do
      if(id == "R22") then P.ug_from = min(P.ug_from, i); end
    end
  end
  local function add(st, i, id, name, pair)
    local bp = o.library(name);
    if(not bp) then return; end
    local till = INF;
    for j = i + 1, #o.stages do
      for k, removed in ipairs(o.stages[j].remove or EMPTY) do
        if(removed == name and till == INF) then till = j; end
      end
    end
    local c = {id=id, name=name, bp=bp, shape=Floorplan.shape(bp), key=st.key, from=i, till=till, pair=pair,
      kind=kind_of(bp), n=#P.cells + 1};
    if(bp.shared) then
      local layouts = o.variants and o.variants(name) or {};
      c.kind, c.layouts = "attached", #layouts > 0 and layouts or {bp};
    end
    P.cells[#P.cells + 1] = c;
    P.cell[id] = c;
  end
  for i, st in ipairs(o.stages) do
    for k, name in ipairs(st.build or EMPTY) do add(st, i, st.key .. "#" .. k, name); end
    if(st.fill and #st.fill > 0) then
      P.fills[st.key] = st.fill_max or C.FILL_MAX;
      for p = 1, P.fills[st.key] do
        for k, name in ipairs(st.fill) do add(st, i, st.key .. "#f" .. p .. "." .. k, name, p); end
      end
    end
  end
  return P;
end

function Plan:random()
  self.rng = self.rng * 16807 % 2147483647;
  return self.rng / 2147483647;
end

function Plan:across(x, y) local v = LINE[self.turns]; return x * v[2] - y * v[1]; end

local function centre(c) return c.at.x + c.shape.w / 2, c.at.y + c.shape.h / 2; end

-- The ore tiles by resource, and the patches ({ore=, x0=, y0=, x1=, y1=, cx=, cy=}):
-- tiles of one ore within two of each other.
function Plan:ores()
  if(self.ore_tiles) then return self.ore_tiles, self.patches; end
  local tiles, patches, seen = {}, {}, {};
  local keys = {};
  for k in pairs(self.map.ore) do keys[#keys + 1] = k; end
  table.sort(keys);
  for i, k in ipairs(keys) do
    local name = self.map.ore[k];
    local x, y = SiteMap.unkey(k);
    tiles[name] = tiles[name] or {};
    table.insert(tiles[name], {x, y});
    if(not seen[k]) then
      local p = {ore=name, x0=x, y0=y, x1=x, y1=y, sx=0, sy=0, n=0};
      local stack = {k};
      seen[k] = true;
      while(#stack > 0) do
        local j = table.remove(stack);
        local tx, ty = SiteMap.unkey(j);
        p.x0, p.y0, p.x1, p.y1 = min(p.x0, tx), min(p.y0, ty), max(p.x1, tx), max(p.y1, ty);
        p.sx, p.sy, p.n = p.sx + tx, p.sy + ty, p.n + 1;
        for dx = -2, 2 do
          for dy = -2, 2 do
            local m = key(tx + dx, ty + dy);
            if(not seen[m] and self.map.ore[m] == name) then seen[m] = true; stack[#stack + 1] = m; end
          end
        end
      end
      p.cx, p.cy = p.sx / p.n, p.sy / p.n;
      patches[#patches + 1] = p;
    end
  end
  self.ore_tiles, self.patches = tiles, patches;
  return tiles, patches;
end

-- The patches of each ore from the nearest to the landing, as {ore=, x0=, y0=, x1=, y1=, ...}: the far ones
-- (all but the first C.FAR_KEEP of an ore) as boxes widened by C.FAR_MARGIN.
function Plan:far_rects()
  local by_ore = {};
  for i, p in ipairs(select(2, self:ores())) do
    by_ore[p.ore] = by_ore[p.ore] or {};
    table.insert(by_ore[p.ore], p);
  end
  local names = {};
  for ore in pairs(by_ore) do names[#names + 1] = ore; end
  table.sort(names);
  local rects = {};
  for i, ore in ipairs(names) do
    local list = by_ore[ore];
    local function dist(p) return sqrt((p.cx - self.landing[1]) ^ 2 + (p.cy - self.landing[2]) ^ 2); end
    table.sort(list, function(a, b)
      if(dist(a) ~= dist(b)) then return dist(a) < dist(b); end
      return a.x0 * 100000 + a.y0 < b.x0 * 100000 + b.y0;
    end);
    for k = C.FAR_KEEP + 1, #list do
      local p = list[k];
      rects[#rects + 1] = {ore=ore, x0=p.x0 - C.FAR_MARGIN, y0=p.y0 - C.FAR_MARGIN,
        x1=p.x1 + C.FAR_MARGIN, y1=p.y1 + C.FAR_MARGIN};
    end
  end
  return rects;
end

-- The tiles of the far ore as a set of keys (nil: nothing is closed).
function Plan:far_set()
  if(self.far_tiles ~= nil) then return self.far_tiles or nil; end
  self.far_tiles = false;
  if(self.far_upto > 0) then
    local set, any = {}, false;
    for i, r in ipairs(self:far_rects()) do
      for x = r.x0, r.x1 do
        for y = r.y0, r.y1 do set[key(x, y)] = true; any = true; end
      end
    end
    if(any) then self.far_tiles = set; end
  end
  return self.far_tiles or nil;
end

-- The water tiles with land within two (where a pump's water can be).
function Plan:shore()
  if(self.shore_tiles) then return self.shore_tiles; end
  local list, map = {}, self.map;
  local keys = {};
  for k in pairs(map.water) do keys[#keys + 1] = k; end
  table.sort(keys);
  for i, k in ipairs(keys) do
    local x, y = SiteMap.unkey(k);
    local land = false;
    for dx = -2, 2 do
      for dy = -2, 2 do
        land = land or (map:inside(x + dx, y + dy) and not map.water[key(x + dx, y + dy)]);
      end
    end
    if(land) then list[#list + 1] = {x, y}; end
  end
  self.shore_tiles = list;
  return list;
end

local spiral_cache;
local function spiral()
  if(spiral_cache) then return spiral_cache; end
  local out, R = {}, C.SPIRAL;
  for dx = -R, R do
    for dy = -R, R do
      if(dx * dx + dy * dy <= R * R) then out[#out + 1] = {dx, dy, dx * dx + dy * dy}; end
    end
  end
  table.sort(out, function(a, b)
    if(a[3] ~= b[3]) then return a[3] < b[3]; end
    if(a[2] ~= b[2]) then return a[2] < b[2]; end
    return a[1] < b[1];
  end);
  spiral_cache = out;
  return out;
end

-- ---------------------------------------------------------------- what stands where
--[[
  Cell c at corner X, Y (`in_line`: the item of a head straight at a sender's
  end): {ok=, skip={index=true}, placed=, blocked=}. As
  BuildBlueprintTask:canBuildAtPosition: dry land (water under a pump's
  front), nothing of another cell standing with it nor a belt, not the tile
  ahead of another's end or behind its head, off ore unless it mines; a
  drill's whole mining area on its ore; the tile ahead of each of its ends
  and behind each head free. A drill column's drills that don't fit are left
  out (`blocked`: one for something standing there), at least min_drills stay.
]]
function Plan:check(c, X, Y, in_line)
  local map, sh, bp = self.map, c.shape, c.bp;
  local partial = bp.partial;
  local skip, placed, blocked, ok = {}, 0, false, true;
  local far = c.from and c.from <= self.far_upto and self:far_set() or nil;
  local function taken(k)
    if(map.blocked[k]) then return true; end
    for i, o in ipairs(map.bld[k] or EMPTY) do
      if(o ~= c and overlaps(o, c)) then return true; end
    end
    for i, n in ipairs(map.use[k] or EMPTY) do
      if(overlaps(n, c)) then return true; end
    end
    return false;
  end
  local function port_at(k)
    for i, p in ipairs(map.prt[k] or EMPTY) do
      if(p.cell ~= c and overlaps(p.cell, c) and not (in_line and p.out and p.item == in_line)) then return true; end
    end
    return false;
  end
  for i, p in ipairs(sh.parts) do
    local bad, why = false, false;
    for x = X + p.x0, X + p.x1 do
      for y = Y + p.y0, Y + p.y1 do
        if(not map:inside(x, y)) then
          bad = true;
        else
          local k = key(x, y);
          if(far and far[k]) then bad = true; end   -- (the far ore is not gone to yet)
          if(map.water[k]) then bad = true; end   -- (a pump too stands on land, its front over water)
          if(taken(k) or port_at(k)) then bad = true; why = true; end
          if(not bp.resource and not bp.shared and map.ore[k]) then bad = true; end
        end
      end
    end
    for j, w in ipairs(p.water or EMPTY) do
      if(not map:water_at(X + w.x, Y + w.y)) then bad = true; end
    end
    if(p.mines) then
      for x = X + p.mines.x0, X + p.mines.x1 do
        for y = Y + p.mines.y0, Y + p.mines.y1 do
          if(map.ore[key(x, y)] ~= bp.resource) then bad = true; end
        end
      end
    end
    if(bad and p.drill and partial) then
      skip[p.index] = true;
      blocked = blocked or why;
    else
      if(p.drill) then placed = placed + 1; end
      if(bad) then
        ok = false;
        if(not partial) then return {ok=false, skip=skip, placed=placed}; end
      end
    end
  end
  for kind, ahead in pairs({out=1, ["in"]=-1}) do
    for item, p in pairs(sh.ports[kind]) do
      if(not (kind == "in" and item == in_line)) then
        local x, y = X + p.x + DXY[p.d][1] * ahead, Y + p.y + DXY[p.d][2] * ahead;
        if(not map:inside(x, y) or map.water[key(x, y)] or taken(key(x, y))) then ok = false; end
      end
    end
  end
  if(partial and placed < max(partial.min_drills or 1, 1)) then ok = false; end
  return {ok=ok, skip=skip, placed=placed, blocked=blocked};
end

-- Cell c at c.at into the map: its buildings (but drills left out) and port tiles.
function Plan:put(c)
  local map, sh = self.map, c.shape;
  c.res = self:check(c, c.at.x, c.at.y, c.at.after);
  c.own, c.bld_keys, c.prt_keys = {}, {}, {};
  for i, p in ipairs(sh.parts) do
    if(not c.res.skip[p.index]) then
      for x = c.at.x + p.x0, c.at.x + p.x1 do
        for y = c.at.y + p.y0, c.at.y + p.y1 do
          local k = key(x, y);
          SiteMap.add(map.bld, k, c);
          c.own[#c.own + 1] = k;
          c.bld_keys[#c.bld_keys + 1] = k;
        end
      end
    end
  end
  for kind, ahead in pairs({out=1, ["in"]=-1}) do
    for item, p in pairs(sh.ports[kind]) do
      local k = key(c.at.x + p.x + DXY[p.d][1] * ahead, c.at.y + p.y + DXY[p.d][2] * ahead);
      SiteMap.add(map.prt, k, {cell=c, item=item, out=kind == "out"});
      c.own[#c.own + 1] = k;
      -- (behind a head in line is its sender's end: the sender's ground)
      if(not (kind == "in" and item == c.at.after)) then c.prt_keys[#c.prt_keys + 1] = k; end
    end
  end
end
function Plan:take(c)
  local map = self.map;
  for i, k in ipairs(c.own or EMPTY) do
    SiteMap.remove(map.bld, k, function(e) return e == c; end);
    SiteMap.remove(map.prt, k, function(e) return e.cell == c; end);
  end
  c.own = {};
end

-- ---------------------------------------------------------------- nets
function Plan:net(o, t, item, w)
  local n = {id=o.id .. ">" .. t.id .. "|" .. item, o=o, t=t, item=item, w=w,
    gap=is_ore(item) and o.bp.partial ~= nil, from=max(o.from, t.from), till=min(o.till, t.till)};
  n.ug = n.from >= self.ug_from;
  return n;
end

-- Net n's ends where its cells stand: s the tile ahead of the end (the belt
-- leaving it way sd), g the tile behind the head (entered way gd); direct when
-- the end runs straight into the head.
function Floorplan.ends(n)
  local o, t = n.o, n.t;
  local e, hd = o.shape.ports.out[n.item], t.shape.ports["in"][n.item];
  if(not (e and hd and o.at and t.at)) then return nil; end
  local sv, gv = DXY[e.d], DXY[hd.d];
  local sx, sy = o.at.x + e.x + sv[1], o.at.y + e.y + sv[2];
  local hx, hy = t.at.x + hd.x, t.at.y + hd.y;
  return {s={sx, sy}, sd=e.d, g={hx - gv[1], hy - gv[2]}, gd=hd.d, direct=sx == hx and sy == hy};
end
local ends = Floorplan.ends;

function Plan:estimate(n)
  local e = ends(n);
  if(not e) then return 0; end
  if(e.direct) then return n.gap and n.w * C.GAP_FAULT or 0; end
  local len = abs(e.g[1] - e.s[1]) + abs(e.g[2] - e.s[2]) + 1 + (e.sd ~= e.gd and Router.TURN or 0);
  return n.w * (len + ((n.gap and len < C.ORE_GAP) and C.GAP_FAULT or 0));
end
local function routed(n)
  if(n.path) then return n.w * (#n.path.tiles + Router.UG_PEN * n.path.ug); end
  return n.w * C.FAIL;
end
Floorplan.routed = routed;

-- What cell o sends of `item` a second along the nets so far (the planner's
-- flowModel): drill columns put ore on (a belt carries at most belt), furnace
-- blocks smelt what reaches them and put the plates of their furnaces with an
-- inserter onto their belt on it, the rest of the ore runs on; assemblers take
-- what they want at full work, the rest runs on.
function Plan:sends(o, item)
  local R = rate();
  local fed, memo, smelted = {}, {}, {};
  for i, n in ipairs(self.nets) do fed[n.t.id .. "|" .. n.item] = n.o; end
  local out;
  local function inflow(c, it, d)
    local from = fed[c.id .. "|" .. it];
    return from and out(from, it, d + 1) or 0;
  end
  local function smelt(c, ore, d)
    local k = c.id;
    if(smelted[k]) then return smelted[k]; end
    smelted[k] = {smelt=0, belt=0};
    local sh = c.shape;
    local s = min(min(inflow(c, ore, d), R.belt), sh.furnaces * R.furnace);
    smelted[k] = {smelt=s, belt=sh.furnaces > 0 and s * sh.on_belt / sh.furnaces or 0};
    return smelted[k];
  end
  out = function(c, it, d)
    local k = c.id .. "|" .. it;
    if(memo[k]) then return memo[k]; end
    if(d > 60) then return 0; end
    memo[k] = 0;   -- (a loop of belts gives nothing)
    local takes, sends = {}, {};
    for i, x in ipairs(c.shape.takes) do takes[x] = true; end
    for i, x in ipairs(c.shape.sends) do sends[x] = true; end
    local ore;
    for i, x in ipairs(c.shape.takes) do if(not ore and is_ore(x)) then ore = x; end end
    local f = 0;
    if(is_ore(it)) then
      f = inflow(c, it, d);
      if(c.bp.partial and sends[it]) then f = f + R.ed * (c.res and c.res.placed or c.shape.electric); end
      f = min(f, R.belt);
      if(takes[it]) then f = f - smelt(c, it, d).smelt; end
    else
      f = inflow(c, it, d);
      if(ore and sends[it]) then f = f + smelt(c, ore, d).belt; end
      if(takes[it]) then f = f - min(f, c.shape.wants[it] or 0); end
    end
    if(not sends[it]) then f = 0; end
    memo[k] = f;
    return f;
  end
  return out(o, item, 0);
end

local function has(list, x)
  for i, v in ipairs(list or EMPTY) do if(v == x) then return true; end end
  return false;
end

-- The sender for cell s's head of `item`: a placed cell standing with s (one
-- built by s's stage first) with an open end of it no net takes yet, one that
-- passes the item on only once its own head is fed; the most flow left, ore at
-- least CHAIN_MIN. {o=, f=} or nil.
function Plan:pick_sender(s, item)
  local best;
  for i, o in ipairs(self.cells) do
    if(o ~= s and o.at and overlaps(o, s) and o.shape.ports.out[item]
        and (not s.bp.fed_by or o.name == s.bp.fed_by)) then
      local free = true;
      for j, n in ipairs(self.nets) do
        if(n.o == o and n.item == item) then free = false; end
      end
      if(free and has(o.shape.takes, item)) then
        free = false;
        for j, n in ipairs(self.nets) do
          if(n.t == o and n.item == item) then free = true; end
        end
      end
      if(free) then
        local f = self:sends(o, item);
        if(not (is_ore(item) and f < C.CHAIN_MIN)) then
          local late = o.from > s.from and 1 or 0;
          if(not best or late < best.late or (late == best.late and (f > best.f or (f == best.f and o.from < best.o.from)))) then
            best = {o=o, f=f, late=late};
          end
        end
      end
    end
  end
  return best;
end

-- ---------------------------------------------------------------- placing
-- Where the bot would look from: beside our last cell on the same ore, a taker
-- beside the end of the sender of what it takes, else the power, else the base.
function Plan:origin(s)
  local bp = s.bp;
  local before = {};
  for i, o in ipairs(self.cells) do
    if(o ~= s and o.at and o.from <= s.from and s.from < o.till) then before[#before + 1] = o; end
  end
  local function last(test)
    for i = #before, 1, -1 do
      if(test(before[i])) then return {centre(before[i])}; end
    end
    return nil;
  end
  if(bp.resource and not bp.power) then
    return last(function(o) return o.bp.resource == bp.resource; end) or {self.landing[1], self.landing[2]};
  end
  if(#s.shape.takes > 0) then
    for i = #before, 1, -1 do
      local o = before[i];
      for j, item in ipairs(o.shape.sends) do
        if(has(s.shape.takes, item)) then
          for k, sent in ipairs(o.shape.sends) do
            local e = o.shape.ports.out[sent];
            if(e) then return {o.at.x + e.x, o.at.y + e.y}; end
          end
          return {centre(o)};
        end
      end
    end
  end
  return last(function(o) return o.bp.power; end) or last(function() return true; end) or {self.landing[1], self.landing[2]};
end

local function by_distance(list, ox, oy, ax, ay)
  local out = {};
  for i, t in ipairs(list) do
    out[i] = {t[1] - ax, t[2] - ay, (t[1] - ox) ^ 2 + (t[2] - oy) ^ 2};
  end
  return out;
end
local function nearest_first(a, b)
  if(a[3] ~= b[3]) then return a[3] < b[3]; end
  if(a[2] ~= b[2]) then return a[2] < b[2]; end
  return a[1] < b[1];
end
local function anchors_of(sh)
  local list = {};
  for i, p in ipairs(sh.parts) do
    if(p.mines) then list[#list + 1] = {p.mines.x0, p.mines.y0}; end
  end
  table.sort(list, function(a, b) if(a[2] ~= b[2]) then return a[2] < b[2]; end return a[1] < b[1]; end);
  return list;
end

-- Where the bot's search would put cell s: on the shore, its ore or about its
-- origin, the nearest that fits (a drill column: the one taking most drills).
function Plan:autoplace(s)
  local bp, sh = s.bp, s.shape;
  local o = self:origin(s);
  local ox, oy = round(o[1]), round(o[2]);
  local cands;
  if(bp.power) then
    local pump;
    for i, p in ipairs(sh.parts) do if(p.water) then pump = p; end end
    local w = pump.water[#pump.water];
    cands = by_distance(self:shore(), ox, oy, w.x, w.y);
    table.sort(cands, nearest_first);
  elseif(bp.resource) then
    local tiles = self:ores()[bp.resource] or EMPTY;
    local anchors = anchors_of(sh);
    cands = {};
    for i, an in ipairs(bp.partial and anchors or {anchors[1]}) do
      for j, c in ipairs(by_distance(tiles, ox, oy, an[1], an[2])) do cands[#cands + 1] = c; end
    end
    table.sort(cands, nearest_first);
  else
    cands = {};
    for i, d in ipairs(spiral()) do
      cands[i] = {ox + d[1] - floor(sh.w / 2), oy + d[2] - floor(sh.h / 2)};
    end
  end
  if(bp.partial) then
    local best, tried, seen, count = nil, 0, {}, 0;
    for i, c in ipairs(cands) do
      local k = key(c[1], c[2]);
      if(not seen[k]) then
        seen[k] = true;
        count = count + 1;
        local r = self:check(s, c[1], c[2]);
        if(r.ok and (not best or r.placed > best.placed)) then best = {x=c[1], y=c[2], placed=r.placed}; end
        if(r.ok) then tried = tried + 1; if(tried > 400) then break; end end
        if(count > 6000) then break; end
      end
    end
    if(best) then s.at = {x=best.x, y=best.y}; return true; end
    return false;
  end
  for i, c in ipairs(cands) do
    if(i > 20000) then break; end
    if(self:check(s, c[1], c[2]).ok) then s.at = {x=c[1], y=c[2]}; return true; end
  end
  return false;
end

-- Burner buildings on ore: on the patch nearest the origin, as near the landing
-- as fits, next to the others of their ore. (Not at the edge away from the
-- base, as build_in_lines had them: on seed 950356627 that put iron, coal and
-- stone 15-20 tiles further off and steel-processing came at 54.2 min against
-- 38.5, the opening short of coal.)
function Plan:place_burner(s)
  local bp, sh = s.bp, s.shape;
  local o = self:origin(s);
  local mates = {};
  for i, m in ipairs(self.cells) do
    if(m ~= s and m.at and m.bp.resource == bp.resource and not m.bp.partial and overlaps(m, s)) then
      mates[#mates + 1] = {centre(m)};
    end
  end
  local list = {};
  for i, p in ipairs(select(2, self:ores())) do
    if(p.ore == bp.resource) then list[#list + 1] = p; end
  end
  local function dist(p) return sqrt((p.cx - o[1]) ^ 2 + (p.cy - o[2]) ^ 2); end
  table.sort(list, function(a, b)
    if(dist(a) ~= dist(b)) then return dist(a) < dist(b); end
    return a.x0 * 100000 + a.y0 < b.x0 * 100000 + b.y0;
  end);
  for i, p in ipairs(list) do
    local best;
    for X = p.x0 - sh.w, p.x1 do
      for Y = p.y0 - sh.h, p.y1 do
        local cx, cy = X + sh.w / 2, Y + sh.h / 2;
        local near;
        if(#mates > 0) then
          near = INF;
          for j, m in ipairs(mates) do near = min(near, sqrt((cx - m[1]) ^ 2 + (cy - m[2]) ^ 2)); end
        else
          near = abs(self:across(cx, cy) - self:across(p.cx, p.cy));
        end
        local score = sqrt((cx - self.landing[1]) ^ 2 + (cy - self.landing[2]) ^ 2) + 0.5 * near;
        if(not (best and score >= best.score) and self:check(s, X, Y).ok) then best = {x=X, y=Y, score=score}; end
      end
    end
    if(best) then s.at = {x=best.x, y=best.y}; return true; end
  end
  return false;
end

-- ---------------------------------------------------------------- taking burners down
-- The cells drill column s may have taken down: the burner buildings of its ore built before it, and what
-- stands against them.
function Plan:replaceable(s)
  local list = {};
  for i, c in ipairs(self.cells) do
    if(c.at and c.from < s.from and overlaps(c, s)
        and ((c.kind == "burner" and c.bp.resource == s.bp.resource) or (c.kind == "attached" and c.bp.shared == s.bp.resource))) then
      list[#list + 1] = c;
    end
  end
  return list;
end

-- `cells` stand until stage `from` at the latest; what their `till` was.
local function cut(cells, from)
  local was = {};
  for i, c in ipairs(cells) do was[i], c.till = c.till, min(c.till, from); end
  return was;
end
local function restore(cells, was)
  for i, c in ipairs(cells) do c.till = was[i]; end
end

-- `cells` taken down for column s (s.over), and back (Plan:unreplace).
function Plan:replace(s, cells)
  s.over, s.over_was = cells, cut(cells, s.from);
end
function Plan:unreplace(s)
  if(not s.over) then return; end
  restore(s.over, s.over_was);
  s.over, s.over_was = nil, nil;
end

-- Of the cells of `set` those under column s at X, Y (its drills of `skip` left out) or on the tile beside its
-- end; and their burner drills. A burner column and what stands against it go together: the latter never alone.
function Plan:under(s, X, Y, skip, set)
  local hit, seen, burners = {}, {}, 0;
  local function add(c)
    if(set[c] and not seen[c]) then
      seen[c] = true;
      hit[#hit + 1] = c;
      burners = burners + c.shape.burners;
      if(c.host) then add(c.host); end
    end
  end
  local function at(x, y)
    for i, c in ipairs(self.map.bld[key(x, y)] or EMPTY) do add(c); end
  end
  for i, p in ipairs(s.shape.parts) do
    if(not skip[p.index]) then
      for x = X + p.x0, X + p.x1 do
        for y = Y + p.y0, Y + p.y1 do at(x, y); end
      end
    end
  end
  for kind, ahead in pairs({out=1, ["in"]=-1}) do
    for item, p in pairs(s.shape.ports[kind]) do at(X + p.x + DXY[p.d][1] * ahead, Y + p.y + DXY[p.d][2] * ahead); end
  end
  for i, c in ipairs(self.cells) do
    if(c.host and seen[c.host]) then add(c); end
  end
  return hit, burners;
end

-- Legal spots for cell s ({x=, y=, after=, est=, score=, placed=, over=}), best first:
-- a drill column on its ore (most drills, near the landing), anything else
-- about where its in-nets want its head. With `may_replace`, a column short of room (Floorplan.tight) gets
-- the spots where taking burners down is worth it, if any (`over`: the cells to take down).
function Plan:candidates(s, ins, may_replace, replacing)
  local bp, sh = s.bp, s.shape;
  local out, seen = {}, {};
  local was = s.at;
  local function take(x, y, in_line)
    local k = key(x, y);
    if(seen[k]) then return; end
    seen[k] = true;
    s.at = {x=x, y=y};
    local r = self:check(s, x, y, in_line);
    if(not r.ok) then return; end
    -- (a drill column: none of its drills left out for something standing
    -- there. The plan is not placed in the order of building, and a drill
    -- left out by an earlier column would stand once that one is built first)
    if(bp.partial and r.blocked) then return; end
    local over, burners = nil, 0;
    if(replacing) then
      over, burners = self:under(s, x, y, r.skip, replacing.set);
      if(not Floorplan.worth(r.placed, replacing.free, burners)) then return; end
    end
    local cx, cy = centre(s);
    local est = 0;
    for i, n in ipairs(ins) do est = est + self:estimate(n); end
    local score = est + C.PULL * sqrt((cx - self.landing[1]) ^ 2 + (cy - self.landing[2]) ^ 2) + (bp.partial and -3 * r.placed or 0)
      + 1.5 * burners;
    out[#out + 1] = {x=x, y=y, after=in_line, est=est, score=score, placed=r.placed, over=over, n=#out + 1};
  end
  if(bp.resource and not bp.power) then
    local o = self:origin(s);
    local ox, oy = round(o[1]), round(o[2]);
    local tiles = by_distance(self:ores()[bp.resource] or EMPTY, ox, oy, 0, 0);
    table.sort(tiles, nearest_first);
    local anchors = anchors_of(sh);
    -- (every ore tile as the first drill's, then as the others', nearest first)
    local tried = 0;
    for i, an in ipairs(bp.partial and anchors or {anchors[1]}) do
      for j, t in ipairs(tiles) do
        take(t[1] - an[1], t[2] - an[2], nil);
        tried = tried + 1;
        if(#out >= C.CANDS * 3 or tried > C.COLUMN_TRIES) then break; end
      end
      if(#out >= C.CANDS * 3 or tried > C.COLUMN_TRIES) then break; end
    end
  else
    -- the head's goal tile about the ideal point: each in-net's start (ten
    -- tiles on after a drill column)
    local wx, wy, ws = 0, 0, 0;
    s.at = {x=0, y=0};
    for i, n in ipairs(ins) do
      local e = ends(n);
      if(e) then
        local gap = n.gap and C.ORE_GAP or 1;
        wx = wx + n.w * (e.s[1] + DXY[e.sd][1] * gap);
        wy = wy + n.w * (e.s[2] + DXY[e.sd][2] * gap);
        ws = ws + n.w;
      end
    end
    local hd = ins[1] and sh.ports["in"][ins[1].item];
    local hx, hy;
    if(hd) then hx, hy = hd.x - DXY[hd.d][1], hd.y - DXY[hd.d][2];
    else hx, hy = floor(sh.w / 2), floor(sh.h / 2); end
    local cx, cy;
    if(ws > 0) then cx, cy = round(wx / ws), round(wy / ws);
    else local o = self:origin(s); cx, cy = round(o[1]), round(o[2]); end
    local tried = 0;
    for i, d in ipairs(spiral()) do
      local X, Y = cx + d[1] - hx, cy + d[2] - hy;
      local in_line, early = nil, false;
      s.at = {x=X, y=Y};
      for j, n in ipairs(ins) do
        local e = ends(n);
        if(e and e.direct) then in_line = n.item; early = early or n.o.from > s.from; end
      end
      -- (no head right at the end of a sender built after it: that end would have no room then)
      if(not early) then take(X, Y, in_line); end
      tried = tried + 1;
      if(#out >= C.CANDS or tried > C.SPOT_TRIES) then break; end
    end
  end
  s.at = was;
  table.sort(out, function(a, b) if(a.score ~= b.score) then return a.score < b.score; end return a.n < b.n; end);
  if(may_replace and self.replacing and bp.partial) then
    local free = 0;
    for i, c in ipairs(out) do free = max(free, c.placed); end
    local old = Floorplan.tight(s.shape.electric, free) and self:replaceable(s) or EMPTY;
    if(#old > 0) then
      local set = {};
      for i, c in ipairs(old) do set[c] = true; end
      local till = cut(old, s.from);   -- (as if they were gone)
      local over = self:candidates(s, ins, false, {set=set, free=free});
      restore(old, till);
      if(#over > 0) then return over; end
    end
  end
  return out;
end

-- The routed cost of cell s's nets with s at spot c (others closed to them), s left out again.
function Plan:try_at(s, c, nets)
  s.at = {x=c.x, y=c.y, after=c.after};
  if(c.over) then self:replace(s, c.over); end
  self:put(s);
  local sum = 0;
  for i, n in ipairs(nets) do
    n.path = Router.route(self.map, n, ends(n), INF);
    Router.put(self.map, n);
    sum = sum + routed(n);
  end
  for i, n in ipairs(nets) do Router.take(self.map, n); n.path = nil; end
  self:take(s);
  if(c.over) then self:unreplace(s); end
  s.at = nil;
  return sum;
end

function Plan:settle(s, c, nets)
  s.at = {x=c.x, y=c.y, after=c.after};
  if(c.over) then self:replace(s, c.over); end
  self:put(s);
  for i, n in ipairs(nets) do
    n.path = Router.route(self.map, n, ends(n), INF);
    Router.put(self.map, n);
  end
end

-- The next cell of s's stage, not placed, taking what s sends.
function Plan:next_taker(s)
  for i = s.n + 1, #self.cells do
    local t = self.cells[i];
    if(t.key == s.key and not t.at) then
      for j, item in ipairs(t.shape.takes) do
        if(has(s.shape.sends, item)) then return t, item; end
      end
    end
  end
  return nil;
end

-- Cell s placed with the nets to its heads.
function Plan:place(s)
  local bp = s.bp;
  if((#s.shape.takes == 0 and #s.shape.sends == 0) or bp.power) then
    -- burner buildings near the landing, power where the bot would put it
    if(not ((s.kind == "burner" and self:place_burner(s)) or self:autoplace(s))) then return false; end
    self:put(s);
    return true;
  end
  local R = rate();
  local ins = {};
  for i, item in ipairs(s.shape.takes) do
    local p = self:pick_sender(s, item);
    if(p) then ins[#ins + 1] = self:net(p.o, s, item, max(0.5, min(R.belt, p.f))); end
  end
  -- (one fed by a blueprint of its own has no use without it: not placed, and the bot would not build it)
  if(bp.fed_by and #ins == 0) then return false; end
  local cands = self:candidates(s, ins, true);
  if(#cands == 0) then
    -- nowhere about its senders: where the bot would put it, its nets kept
    if(not self:autoplace(s)) then return false; end
    cands = {{x=s.at.x, y=s.at.y, score=0, est=0, placed=0}};
    s.at = nil;
  end
  local top = {};
  for i = 1, min(#cands, max(C.TOP, C.LOOK)) do top[i] = cands[i]; end
  local t, item = nil, nil;
  if(bp.partial) then t, item = self:next_taker(s); end
  if(t) then
    -- a drill column with its taker after it: the taker's best spot counts too
    local looked = {};
    for i = 1, min(#top, C.LOOK) do
      local c = top[i];
      s.at = {x=c.x, y=c.y};
      if(c.over) then self:replace(s, c.over); end
      self:put(s);
      local n = self:net(s, t, item, min(R.belt, R.ed * c.placed));
      local tc = self:candidates(t, {n});
      self:take(s);
      if(c.over) then self:unreplace(s); end
      s.at = nil;
      looked[i] = {x=c.x, y=c.y, after=c.after, est=c.est, placed=c.placed, over=c.over, n=i,
        score=c.score + (tc[1] and tc[1].score or C.FAIL * 10)};
    end
    table.sort(looked, function(a, b) if(a.score ~= b.score) then return a.score < b.score; end return a.n < b.n; end);
    top = looked;
  end
  while(#top > C.TOP) do table.remove(top); end
  local best = top[1];
  if(#ins > 0 and #top > 1) then
    local bc = INF;
    for i, c in ipairs(top) do
      local v = self:try_at(s, c, ins) + c.score - c.est;
      if(v < bc) then bc, best = v, c; end
    end
  end
  self:settle(s, best, ins);
  for i, n in ipairs(ins) do self.nets[#self.nets + 1] = n; end
  return true;
end

function Plan:total()
  local sum = 0;
  for i, n in ipairs(self.nets) do sum = sum + routed(n); end
  return sum;
end

local function snapshot(cells)
  local at = {};
  for i, c in ipairs(cells) do
    if(c.at) then at[c.id] = {x=c.at.x, y=c.at.y, after=c.at.after}; end
  end
  return at;
end

-- The cells whose belts run furthest over their estimate are moved to their
-- best spots in turn; a worse move is taken with the chance of simulated
-- annealing; the best plan seen is kept.
function Plan:improve()
  local best_cost, best_at, moves = self:total(), snapshot(self.cells), 0;
  for r = 0, C.ROUNDS - 1 do
    local T = C.T0 * (1 - r / C.ROUNDS);
    local cost, list = {}, {};
    for i, n in ipairs(self.nets) do
      local d = routed(n) - self:estimate(n);
      for j, c in ipairs({n.o, n.t}) do
        if(not cost[c]) then cost[c] = 0; list[#list + 1] = c; end
        cost[c] = cost[c] + d;
      end
    end
    local worst = {};
    for i, c in ipairs(list) do
      -- (a column that had burners taken down stays: its ground is what they stood on)
      if(cost[c] > 1 and c.at and not c.over) then worst[#worst + 1] = c; end
    end
    table.sort(worst, function(a, b) if(cost[a] ~= cost[b]) then return cost[a] > cost[b]; end return a.n < b.n; end);
    for i = 1, min(#worst, C.WORST) do
      local s = worst[i];
      local mine, now = {}, 0;
      for j, n in ipairs(self.nets) do
        if(n.o == s or n.t == s) then mine[#mine + 1] = n; now = now + routed(n); end
      end
      local here = {x=s.at.x, y=s.at.y, after=s.at.after};
      for j, n in ipairs(mine) do Router.take(self.map, n); end
      self:take(s);
      s.at = nil;
      local cands = self:candidates(s, mine);
      local best, bc = here, INF;
      for j = 1, min(#cands, C.TOP) do
        local v = self:try_at(s, cands[j], mine);
        if(v < bc) then bc, best = v, cands[j]; end
      end
      if(not (bc < now or (bc < INF and self:random() < exp(-(bc - now) / max(T, 1e-6))))) then
        best = here;
      elseif(best ~= here) then
        moves = moves + 1;
      end
      self:settle(s, best, mine);
    end
    self:route_all();
    local t = self:total();
    if(t < best_cost) then best_cost, best_at = t, snapshot(self.cells); end
  end
  return {moves=moves, best_at=best_at, best_cost=best_cost};
end

function Plan:route_all()
  return Router.route_all(self.map, self.nets, ends);
end

-- The placements into the map again, every net laid anew.
function Plan:relay()
  self.map.bld, self.map.prt, self.map.use, self.map.hist = {}, {}, {}, {};
  for i, c in ipairs(self.cells) do
    c.own = nil;
    if(c.at) then self:put(c); end
  end
  for i, n in ipairs(self.nets) do n.path = nil; end
  return self:route_all();
end

-- Cell s taken out with its nets.
function Plan:unplace(s)
  local kept = {};
  for i, n in ipairs(self.nets) do
    if(n.o == s or n.t == s) then Router.take(self.map, n); else kept[#kept + 1] = n; end
  end
  self.nets = kept;
  self:take(s);
  self:unreplace(s);
  s.at = nil;
end

-- Everything placed and routed; the plan's stats.
--[[
  Cell c that stands against host's burner buildings (bp.shared: the red
  science at a burner iron column) put beside them, in the first of its
  layouts (west, east) whose shared buildings are host's and whose own fit:
  as BuildBlueprintTask:findAtColumn finds it. Whether it was.
]]
function Plan:attach(c, host)
  if(not (host.at and host.bp.resource == c.bp.shared and overlaps(host, c))) then return false; end
  local function host_has(type, x, y)
    for i, b in ipairs(host.bp.buildings) do
      if(b.type == type and abs(host.at.x + b.position.x - x) < 0.1 and abs(host.at.y + b.position.y - y) < 0.1) then return true; end
    end
    return false;
  end
  local bp, shape = c.bp, c.shape;
  for k, layout in ipairs(c.layouts) do
    local anchor = layout.shared_buildings and layout.shared_buildings[1];
    for i, b in ipairs(anchor and host.bp.buildings or EMPTY) do
      if(b.type == anchor.type) then
        local X = floor(host.at.x + b.position.x - anchor.position.x + 0.5);
        local Y = floor(host.at.y + b.position.y - anchor.position.y + 0.5);
        local all = true;
        for j, sb in ipairs(layout.shared_buildings) do
          all = all and host_has(sb.type, X + sb.position.x, Y + sb.position.y);
        end
        if(all) then
          c.bp, c.shape, c.at = layout, Floorplan.shape(layout), {x=X, y=Y};
          if(self:check(c, X, Y).ok) then
            c.layout, c.host = k, host;
            self:put(c);
            return true;
          end
          c.at = nil;
        end
      end
    end
  end
  c.bp, c.shape = bp, shape;
  return false;
end

function Plan:place_all()
  local groups = {burner={}, column={}, power={}, net={}, attached={}};
  for i, c in ipairs(self.cells) do
    if(c.kind) then table.insert(groups[c.kind], c); end
  end
  -- (one cell standing against burner buildings put beside each host as it is
  -- placed, so the next host leaves it room)
  local function attach_to(host)
    for i, c in ipairs(groups.attached) do
      if(not c.at and self:attach(c, host)) then return; end
    end
  end
  local later = {};
  for g, kind in ipairs({"burner", "column", "power", "net"}) do
    for i, s in ipairs(groups[kind]) do
      local wait = #(s.shape.takes) > 0;
      for j, item in ipairs(s.shape.takes) do
        if(self:pick_sender(s, item)) then wait = false; end
      end
      -- (a taker with nothing placed yet to feed it waits for the rest: its sender comes in a later stage)
      if(s.at) then
      elseif(wait) then later[#later + 1] = s; else self:place(s); end
      if(kind == "burner" and s.at) then attach_to(s); end
      -- (what a column alone feeds, fed_by, is placed with it: the ground after
      -- its end is not left to the columns and power rows placed next)
      if(kind == "column" and s.at) then
        local t = self:next_taker(s);
        if(t and t.bp.fed_by == s.name) then self:place(t); end
      end
    end
  end
  for i, s in ipairs(later) do if(not s.at) then self:place(s); end end
  -- a fill stage keeps the pairs that found a place, up to the first that did not
  for i, st in ipairs(self.stages) do
    if(self.fills[st.key]) then
      local pairs_kept = 0;
      for p = 1, self.fills[st.key] do
        local all = true;
        local pair = {};
        for j, c in ipairs(self.cells) do
          if(c.key == st.key and c.pair == p) then pair[#pair + 1] = c; all = all and c.at ~= nil; end
        end
        if(pairs_kept == p - 1 and all) then
          pairs_kept = p;
        else
          for j, c in ipairs(pair) do if(c.at) then self:unplace(c); end end
        end
      end
      self.fills[st.key] = pairs_kept;
    end
  end
  local rounds = self:route_all();
  local imp = self:improve();
  if(self:total() > imp.best_cost) then
    for i, c in ipairs(self.cells) do c.at = imp.best_at[c.id]; end
    self:relay();
  end
  local placed, failed = 0, 0;
  for i, n in ipairs(self.nets) do if(not n.path) then failed = failed + 1; end end
  for i, c in ipairs(self.cells) do if(c.at) then placed = placed + 1; end end
  return {rounds=rounds, moves=imp.moves, nets=#self.nets, no_way=failed, placed=placed, cells=#self.cells, cost=self:total()};
end

return Floorplan;
