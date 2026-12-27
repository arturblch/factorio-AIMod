require 'util/site_map'
require 'util/router'
require 'util/ratios'
require 'util/capacity'
require 'util/blueprint_string'
require 'util/orientation'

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
  Furnace blocks on ore stand level and against one another, one wall: a first placing (Plan:scout) finds its
  height. Copies a stage builds one after another are one block while the plan is made (Plan:unstack). The coal is
  one bus (Plan:lay_bus), its branches split off it or taken from a block's free end.
  A power row that later rows carry on (`carried`) takes the spot and the
  turn where the whole line fits and leads away from the base (Plan:place_line);
  a later one is its tail on that line (Plan:append).
  The red science that stands against a burner column goes beside it as that
  column is placed (Plan:attach); other cells with no belt and no ore or water
  (labs) are left to the bot's search when they are built.
  The blocks of a stage `on_top` are placed last, when the rest is finished, and move nothing of it (Plan:place_on_top).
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
  FAIL_W=7.5,     -- times its flow, counted as at least this (a full belt)
  NO_WAY=1e6,     -- Plan:total: more than all the belts of a base, so plans compare by the nets with no way, then by belts
  ORE_GAP=10,     -- belt tiles between a drill column and its furnaces (also BuildBlueprintTask:findAtSource)
  CHAIN_MIN=1.0,  -- ore a second left on a line for another block
  COAL_W=0.5,     -- the weight of a coal line to furnaces
  ROW=true,       -- the furnace blocks that smelt ore stand in one row
  BUS=true,       -- the coal is one bus with branches
  ROW_REACH=64,   -- how far along the furnace row a block is offered a spot, from what feeds it
  BUS_TRIES=12,   -- places on the coal bus routed to before the shortest is taken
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
  -- boilers of one row on one pump (a full coal belt burns in 33; with 16 the oil stages' rows stood apart, their
  -- coal line found no way on seeds 4 and 950356627, and the bot fuelled them; 2026-12-16)
  ROW_BOILERS=24,
  STACK=true,     -- copies of a blueprint built one after another in a stage stand as one block (Plan:unstack)
  -- The furnace row is one wall, as a speedrunner has it: a block stands against one that stands there
  -- (WALL_GAP to WALL_GAPS tiles between), its ore coming up to WALL_MORE tiles further for it than to the spot
  -- it would have alone (a pair far off has a wall of its own).
  WALL=true, WALL_GAP=1, WALL_GAPS=4, WALL_MORE=150,
  -- The ground the wall may grow into is held from the start (Plan:wall_rect): the speedrun's furnace wall is 96 x 52
  -- tiles by minute 36 and grows at its ends, while ours stood hemmed in by the mall and the stations (no room for
  -- one more line on three maps of four, 2026-12-17). A free rectangle of HOLD_LINES lines of HOLD_LINE_W tiles wide (down
  -- to HOLD_MIN where the map has no room), the blocks' tallest height deep, is found first and held for furnace blocks
  -- and the belts that join them; the wall stands in it.
  HOLD=true, HOLD_LINES=11, HOLD_MIN=6, HOLD_LINE_W=12, HOLD_ORE=10, HOLD_WATER=8,
  -- The furnace blocks stand in the held ground in one order, laid out before the first is placed (Plan:wall_slots; user,
  -- 2026-12-18, "St Cu Cu Fe Fe Fe" from the planner's tools/planner/slots.js): a block takes the free slot of its kind whose
  -- head is nearest the end of its drill pair. SLOT_GAP tiles between two blocks, SLOT_GAP_STEEL beside the steel smelter (its
  -- coal goes round the head row: one tile failed the plan's check). SLOTS false: every spot of the row, as before.
  SLOTS=true, SLOT_ORDER={"steel", "copper", "copper", "iron", "iron", "iron"}, SLOT_GAP=2, SLOT_GAP_STEEL=4,
  -- A plate head within LINE_TOL tiles across of the output of the furnace column its plates come from is worth LINE_BONUS
  -- tiles of belt a unit of flow (0: off). A consumer of both plates takes its iron from the column PAIR_GAP (+- PAIR_TOL)
  -- tiles before the copper one (PAIR_PICK), and a furnace block that makes such a pair with one that stands is worth
  -- PAIR_BONUS (0: off). tools/planner/align.js, 2026-12-17.
  LINE_BONUS=40, LINE_TOL=2, PAIR_PICK=true, PAIR_GAP=6, PAIR_TOL=1, PAIR_BONUS=0,
  -- Labs (a library entry with `lab`) are cells of the plan, placed beside the buildings that hold labs; those of a stage
  -- stand as a field, in columns of LAB_COLUMN rows (Plan:place_lab). A stage's `reserve` names cells kept for later: the stages named in its `serves` take them (Floorplan.new, `claim`), else they are never built.
  LAB=true, LAB_COLUMN=7,
  -- A spot where a head stands straight on its sender's end (no belt between) is offered whatever the spiral about the
  -- ideal point finds (Plan:candidates), and is worth DIRECT_BONUS tiles of belt a head so joined (2026-12-17: the science
  -- column, one block on the end of the other).
  DIRECT_BONUS=10,
  -- The first of blocks a stage builds one on the end of the other (a head, its segments, the ground kept after them) is
  -- worth CHAIN_BONUS tiles of belt for each of those that fits straight on the one before at a spot (Plan:chain_links).
  CHAIN_BONUS=100,
};
local C = Floorplan.C;

local key, overlaps = SiteMap.key, SiteMap.overlaps;
local DXY = Router.DXY;
local INF = math.huge;
local floor, abs, min, max, sqrt, exp = math.floor, math.abs, math.min, math.max, math.sqrt, math.exp;
local EMPTY = {};
local DIR4 = {[0]=0, [4]=1, [8]=2, [12]=3};
local LINE = {[0]={0, 1}, [1]={-1, 0}, [2]={0, -1}, [3]={1, 0}};   -- the way the lines run (Orientation)

-- The `after` of a cell is the item of its head in line, or ALL of them (a copy of a stack after the first). Its
-- `before`: the items of its ends a taker's heads stand straight on, "a|b".
Floorplan.ALL = "*";
local function in_line_with(after, item)
  return after ~= nil and (after == Floorplan.ALL or after == item or ("|" .. after .. "|"):find("|" .. item .. "|", 1, true) ~= nil);
end

-- Whether a column of `electric` drills getting `free` on free ground has too little room.
function Floorplan.tight(electric, free)
  return electric > 0 and free < math.ceil(Floorplan.C.TIGHT * electric);
end
-- Whether `placed` drills against `free` are worth taking `burners` burner drills down for.
function Floorplan.worth(placed, free, burners)
  return placed - free >= Floorplan.C.GAIN_MIN and (placed - free) * 2 > burners;
end

local function is_ore(item) return item:sub(-4) == "-ore"; end
-- A furnace block on ore: those stand level, their heads on the line the coal comes along.
local function smelts(c)
  if(c.kind ~= "net" or c.shape.furnaces == 0) then return false; end
  for i, item in ipairs(c.shape.takes) do if(is_ore(item)) then return true; end end
  return false;
end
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
      sh.wants.coal = (sh.wants.coal or 0) + Ratios.burns(b.type, "coal");
    elseif(proto.type == "boiler") then
      sh.wants.coal = (sh.wants.coal or 0) + Ratios.burns(b.type, "coal");
    elseif(proto.type == "assembling-machine" and b.recipe) then
      for j, ingredient in pairs(prototypes.recipe[b.recipe].ingredients) do
        sh.wants[ingredient.name] = (sh.wants[ingredient.name] or 0) + Ratios.uses(b.type, b.recipe, ingredient.name);
      end
    end
    for x = t.x0, t.x1 do for y = t.y0, t.y1 do owner[key(x, y)] = p; end end
    sh.parts[i] = p;
  end
  -- (ground kept for a bay: its buildings are not ours to build, but nothing else is put there)
  for i, b in ipairs(bp.reserved or EMPTY) do
    local proto = prototypes.entity[b.type];
    local t = BlueprintString.footprint(proto, b.position, b.direction or defines.direction.north);
    sh.parts[#sh.parts + 1] = {index=#bp.buildings + i, name=b.type, kind=proto.type, x0=t.x0, y0=t.y0, x1=t.x1, y1=t.y1, kept=true};
  end
  -- (a power tail's first belt closes the gap to the row's, on the tile the row keeps: `carries_on`)
  for i, p in ipairs(bp.anchors and sh.parts or EMPTY) do
    if(p.kind == "transport-belt") then p.joint = true; break; end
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
    if((port.carrier or "belt") == "belt" and not sh.ports[port.kind][port.item]) then
      sh.ports[port.kind][port.item] = {x=floor(b.position.x), y=floor(b.position.y), d=DIR4[b.direction or 0] or 0};
    end
  end
  shapes[bp] = sh;
  return sh;
end

-- Copies of one blueprint built one after another in a stage stand as one block: each on the end of the one
-- before, all its heads straight at that one's ends. The step ({x, y}) from a copy to the next, or nil when the
-- ends do not meet the heads. (Coal goes by its bus: nothing that takes it is stacked.)
function Floorplan.stack_step(sh)
  local step;
  for i, item in ipairs(sh.takes) do
    local head, tail = sh.ports["in"][item], sh.ports.out[item];
    if(not (head and tail) or head.d ~= tail.d or item == "coal") then return nil; end
    local x, y = tail.x + DXY[tail.d][1] - head.x, tail.y + DXY[tail.d][2] - head.y;
    if(step and (step[1] ~= x or step[2] ~= y)) then return nil; end
    step = {x, y};
  end
  return step and (abs(step[1]) >= sh.w or abs(step[2]) >= sh.h) and step or nil;
end
-- The shape of `n` copies of `sh`, `step` apart: the heads of the first, the ends of the last. Its corner is the
-- first copy's, so with the lines running north or west the others lie at negative tiles.
function Floorplan.stack_shape(sh, step, n)
  local out = {parts={}, ports={["in"]=sh.ports["in"], out={}}, wants={}, takes=sh.takes, sends=sh.sends,
    w=sh.w + abs(step[1]) * (n - 1), h=sh.h + abs(step[2]) * (n - 1),
    furnaces=sh.furnaces * n, on_belt=sh.on_belt * n, electric=sh.electric * n, burners=sh.burners * n};
  for k = 0, n - 1 do
    for i, p in ipairs(sh.parts) do
      out.parts[#out.parts + 1] = {index=#out.parts + 1, name=p.name, kind=p.kind,
        x0=p.x0 + step[1] * k, y0=p.y0 + step[2] * k, x1=p.x1 + step[1] * k, y1=p.y1 + step[2] * k};
    end
  end
  for item, p in pairs(sh.ports.out) do out.ports.out[item] = {x=p.x + step[1] * (n - 1), y=p.y + step[2] * (n - 1), d=p.d}; end
  for item, v in pairs(sh.wants) do out.wants[item] = v * n; end
  return out;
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
  if(bp.lab and C.LAB) then return "lab"; end
  if(#takes > 0 or #sends > 0) then return "net"; end
  return nil;   -- (what has no belt, ore or water and is no lab: where the bot would put it, when it is built)
end
Floorplan.kind_of = kind_of;

-- The cells a stage's `reserve` keeps, in order: {name=, serves=<the stage it is kept for, or nil>}. An entry is a bare
-- name (kept for nobody, never built) or {name=, serves={[stage key]=rows}}: that many cells for each stage, in the order of
-- `stages` (a stage that is not in the order yet: by its number, after those that are).
function Floorplan.reserve_cells(st, stages)
  local out, index = {}, {};
  for i, s in ipairs(stages) do index[s.key] = i; end
  local function before(a, b)
    local ia, ib = index[a] or INF, index[b] or INF;
    if(ia ~= ib) then return ia < ib; end
    local na, nb = tonumber(a:match("%d+")) or 0, tonumber(b:match("%d+")) or 0;
    if(na ~= nb) then return na < nb; end
    return a < b;
  end
  for i, r in ipairs(st.reserve or EMPTY) do
    if(type(r) == "string") then
      out[#out + 1] = {name=r};
    else
      local keys = {};
      for key in pairs(r.serves or EMPTY) do keys[#keys + 1] = key; end
      table.sort(keys, before);
      for j, key in ipairs(keys) do
        for n = 1, r.serves[key] do out[#out + 1] = {name=r.name, serves=key}; end
      end
    end
  end
  return out;
end

--[[
  A plan to lay out: o.map (a SiteMap), o.stages (MilestoneGoalTask.stages:
  {key=, build=, fill=, fill_max=, remove=, needs=, on_top=}), o.library(name) the
  parsed blueprint or nil, o.variants(name) its layouts (BlueprintLibrary.variants),
  o.seed, o.turns (the base's orientation), o.landing ({x, y}, the bot's start), o.row_y (the height of the
  furnace row of a plan made before), o.sections (the copies of a stack as cells of their own, for a plan
  taken up again: Floorplan.replan).
]]
function Floorplan.new(o)
  local P = setmetatable({map=o.map, stages=o.stages, cells={}, cell={}, nets={}, fills={},
    turns=(o.turns or 0) % 4, landing=o.landing or {0, 0}, library=o.library, ore_tiles=nil, patches=nil, replacing=o.replace ~= false,
    o=o, row_y=o.row_y}, Plan);
  P.rng = (o.seed or 1) % 2147483647;
  if(P.rng == 0) then P.rng = 1; end
  -- the last stage closed to the far ore (none: no milestone of that name among the stages)
  P.far_upto = 0;
  local far_until = o.far_until;
  if(far_until == nil) then far_until = C.FAR_UNTIL; end
  for i, st in ipairs(o.stages) do
    if(far_until and st.milestone == far_until) then P.far_upto = i; end
  end
  -- (underground belts from the first stage that waits for logistics: connect_belts lays them once it is researched)
  P.ug_from = INF;
  for i, st in ipairs(o.stages) do
    for j, tech in ipairs(st.needs and st.needs.researched or EMPTY) do
      if(tech == "logistics") then P.ug_from = min(P.ug_from, i); end
    end
  end
  local function add(st, i, id, name, pair, kept)
    local bp = o.library(name);
    if(not bp) then return nil; end
    local till = INF;
    for j = i + 1, #o.stages do
      for k, removed in ipairs(o.stages[j].remove or EMPTY) do
        if(removed == name and till == INF) then till = j; end
      end
    end
    -- (the next copy of a stack: no cell of its own until the plan is made, Plan:unstack)
    local prev = P.cells[#P.cells];
    -- (ground kept and ground built on do not make one stack)
    if(C.STACK and not o.sections and not pair and prev and prev.key == st.key and prev.name == name and prev.kind == "net"
        and prev.kept == kept and Floorplan.stack_step(prev.shape)) then
      prev.ids = prev.ids or {prev.id};
      prev.ids[#prev.ids + 1] = id;
      return prev, #prev.ids;
    end
    local c = {id=id, name=name, bp=bp, shape=Floorplan.shape(bp), key=st.key, from=i, till=till, pair=pair,
      kind=kind_of(bp), n=#P.cells + 1, kept=kept};
    if(bp.shared) then
      local layouts = o.variants and o.variants(name) or {};
      c.kind, c.layouts = "attached", #layouts > 0 and layouts or {bp};
    end
    if(bp.tail) then c.tail_name, P.tail_name = bp.tail, bp.tail; end
    P.cells[#P.cells + 1] = c;
    P.cell[id] = c;
    return c, 1;
  end
  -- Ground kept for what is built later (a stage's `reserve`): [stage key][name] -> the cells kept for that stage, in
  -- order. The stage that builds that name takes them, as many as `serves` says: the cell goes on standing where it
  -- was planned, held from the stage that kept it, and is now that stage's own slot (built there, released with it
  -- if left unbuilt). A cell kept for no stage (a bare name in `reserve`) is nobody's. Copies kept one after another
  -- stand as a stack (one block, as those a stage builds): the stage takes them copy by copy (`claimed`, Plan:unstack).
  local spare = {};
  local function claim(id, stage_key, name)
    local list = (spare[stage_key] or EMPTY)[name];
    if(not list or #list == 0) then return false; end
    local e = table.remove(list, 1);
    local c = e.cell;
    if(c.ids) then
      c.claimed = c.claimed or {};
      c.claimed[e.copy] = id;
      return true;
    end
    P.cell[c.id] = nil;
    c.id, c.reserve = id, nil;
    P.cell[id] = c;
    return true;
  end
  for i, st in ipairs(o.stages) do
    for k, name in ipairs(st.build or EMPTY) do
      if(not claim(st.key .. "#" .. k, st.key, name)) then add(st, i, st.key .. "#" .. k, name); end
    end
    -- (ground kept in the plan for blueprints not built yet)
    for k, kept in ipairs(Floorplan.reserve_cells(st, o.stages)) do
      local c, copy = add(st, i, st.key .. "#r" .. k, kept.name, nil, true);
      if(c) then
        c.reserve, c.serves = true, kept.serves;
        if(kept.serves) then
          spare[kept.serves] = spare[kept.serves] or {};
          spare[kept.serves][kept.name] = spare[kept.serves][kept.name] or {};
          table.insert(spare[kept.serves][kept.name], {cell=c, copy=copy});
        end
      end
    end
    if(st.fill and #st.fill > 0) then
      P.fills[st.key] = st.fill_max or C.FILL_MAX;
      for p = 1, P.fills[st.key] do
        for k, name in ipairs(st.fill) do add(st, i, st.key .. "#f" .. p .. "." .. k, name, p); end
      end
    end
  end
  for i, c in ipairs(P.cells) do
    if(c.ids) then
      c.single, c.step = c.shape, Floorplan.stack_step(c.shape);
      c.shape = Floorplan.stack_shape(c.single, c.step, #c.ids);
    end
  end
  return P;
end

-- The stacks (or cell `only`) as single cells again: the copies on their spots (or on none), joined end to head.
function Plan:unstack(only)
  local cells = {};
  for i, c in ipairs(self.cells) do
    if(not c.ids or (only and c ~= only)) then
      cells[#cells + 1] = c;
    else
      if(c.at) then self:take(c); end
      local parts = {};
      for k, id in ipairs(c.ids) do
        local p = {};
        for field, v in pairs(c) do p[field] = v; end
        p.ids, p.single, p.step, p.own, p.res, p.bld_keys, p.prt_keys, p.claimed, p.parts = nil, nil, nil, nil, nil, nil, nil, nil, nil;
        p.id, p.shape = (c.claimed or EMPTY)[k] or id, c.single;
        p.reserve = c.reserve and not (c.claimed or EMPTY)[k] or nil;
        p.at = c.at and {x=c.at.x + c.step[1] * (k - 1), y=c.at.y + c.step[2] * (k - 1),
          after=k > 1 and Floorplan.ALL or c.at.after} or nil;
        parts[k] = p;
        cells[#cells + 1] = p;
      end
      c.parts = parts;
      for k, p in ipairs(parts) do if(p.at) then self:put(p); end end
      for j, n in ipairs(self.nets) do
        if(n.t == c) then n.t = parts[1]; end
        if(n.o == c) then n.o = parts[#parts]; end
        n.id = n.o.id .. ">" .. n.t.id .. "|" .. n.item;
      end
      for k = 2, c.at and #parts or 0 do
        local joined = {};
        for j, item in ipairs(c.single.takes) do
          local twin = false;   -- (the other lane of a line already joined)
          for m, other in ipairs(joined) do
            twin = twin or (Floorplan.same_port(c.single, "out", other, item) and Floorplan.same_port(c.single, "in", other, item));
          end
          if(not twin) then
            joined[#joined + 1] = item;
            local n = self:net(parts[k - 1], parts[k], item, max(0.5, min(rate().belt, c.single.wants[item] or 0)));
            n.path = Router.route(self.map, n, Floorplan.ends(n), INF);
            Router.put(self.map, n);
            self.nets[#self.nets + 1] = n;
          end
        end
      end
    end
  end
  self.cells = cells;
  for i, c in ipairs(cells) do c.n = i; self.cell[c.id] = c; end
end

function Plan:random()
  self.rng = self.rng * 16807 % 2147483647;
  return self.rng / 2147483647;
end

function Plan:across(x, y) local v = LINE[self.turns]; return x * v[2] - y * v[1]; end

local function centre(c) return c.at.x + c.shape.w / 2, c.at.y + c.shape.h / 2; end

-- The ore tiles by resource, and the patches ({ore=, x0=, y0=, x1=, y1=, cx=, cy=, own=<set of tile keys>}):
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
      local p = {ore=name, x0=x, y0=y, x1=x, y1=y, sx=0, sy=0, n=0, own={[k]=true}};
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
            if(not seen[m] and self.map.ore[m] == name) then seen[m] = true; p.own[m] = true; stack[#stack + 1] = m; end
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

-- What the ground can be made to mine (util/capacity.lua): every patch with its drills and ore a second, nearest the
-- landing first; made once. The plan does not use it yet: it is logged (controllers/floorplan.lua) and read by the
-- stages that will be cut from it.
function Plan:capacity()
  if(not self.cap) then
    local ore = self.map.ore;
    self.cap = Capacity.of_patches(select(2, self:ores()), function(x, y) return ore[key(x, y)]; end, self.landing);
  end
  return self.cap;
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
-- Whether some entry of a layer's `list` stands at the same time as c.
local function any_with(list, c)
  for i, e in ipairs(list or EMPTY) do if(overlaps(e.cell or e, c)) then return true; end end
  return false;
end

-- Whether tail c with its corner at X, Y carries on the power row of cell o, and tile x, y is the one that row keeps
-- past its coal belt (`reserve`): there the tail's first belt goes, and nothing else.
local function carries_on(c, X, Y, o, x, y)
  if(not (o.at and o.bp and o.bp.power and o.bp.reserved)) then return false; end
  local kept = false;
  for i, p in ipairs(o.shape.parts) do
    kept = kept or (p.kept and x == o.at.x + p.x0 and y == o.at.y + p.y0);
  end
  local a = c.bp.anchors[1];
  for i, b in ipairs(kept and o.bp.buildings or EMPTY) do
    if(b.type == a.type and o.at.x + b.position.x == X + a.position.x and o.at.y + b.position.y == Y + a.position.y) then return true; end
  end
  return false;
end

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
function Plan:check(c, X, Y, in_line, before)
  -- (a bay stands on the ground its host keeps)
  if(c.bp.bay_of) then return {ok=true, skip={}, placed=0}; end
  local map, sh, bp = self.map, c.shape, c.bp;
  local partial = bp.partial;
  local skip, placed, blocked, ok = {}, 0, false, true;
  local water, ore, closed, bld, use, prt = map.water, map.ore, map.blocked, map.bld, map.use, map.prt;
  local hold = smelts(c) and EMPTY or map.hold;
  local far = c.from and c.from <= self.far_upto and self:far_set() or EMPTY; -- (the far ore is not gone to yet)
  local off = (bp.power or not bp.resource) and not bp.shared and ore or EMPTY; -- (the ore it is to stand off)
  local function taken(k, x, y) -- (x, y: given for a tail's first belt)
    if(closed[k] or hold[k] or any_with(use[k], c)) then return true; end
    for i, o in ipairs(bld[k] or EMPTY) do
      if(o ~= c and overlaps(o, c) and not (x and carries_on(c, X, Y, o, x, y))) then return true; end
    end
    return false;
  end
  local function port_at(k)
    for i, p in ipairs(prt[k] or EMPTY) do
      if(p.cell ~= c and overlaps(p.cell, c) and not (p.out and in_line_with(in_line, p.item))
          and not (not p.out and in_line_with(before, p.item))) then return true; end
    end
    return false;
  end
  for i, p in ipairs(sh.parts) do
    local x0, x1, y0, y1 = X + p.x0, X + p.x1, Y + p.y0, Y + p.y1;
    local bad, why = not (map:inside(x0, y0) and map:inside(x1, y1)), false;
    for x = max(x0, map.x0), min(x1, map.x1) do
      for y = max(y0, map.y0), min(y1, map.y1) do
        local k = key(x, y);
        if((closed[k] or hold[k] or use[k] or bld[k]) and taken(k, p.joint and x, y) or prt[k] and port_at(k)) then
          bad, why = true, true;
        elseif(water[k] or far[k] or off[k]) then -- (a pump too stands on land, its front over water)
          bad = true;
        end
        if(bad and not partial) then return {ok=false, skip=skip, placed=placed}; end
      end
    end
    for j, w in ipairs(p.water or EMPTY) do
      if(not map:water_at(X + w.x, Y + w.y)) then bad = true; end
    end
    if(p.mines and not bad) then
      for x = X + p.mines.x0, X + p.mines.x1 do
        for y = Y + p.mines.y0, Y + p.mines.y1 do
          if(ore[key(x, y)] ~= bp.resource) then bad = true; break; end
        end
        if(bad) then break; end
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
      if(not (kind == "in" and in_line_with(in_line, item)) and not (kind == "out" and in_line_with(before, item))) then
        local x, y = X + p.x + DXY[p.d][1] * ahead, Y + p.y + DXY[p.d][2] * ahead;
        if(not map:inside(x, y) or map.water[key(x, y)] or taken(key(x, y))) then ok = false; end
        -- another cell's port tile here serves another item, or is of the same kind: two lines would meet
        for i, q in ipairs(map:inside(x, y) and map.prt[key(x, y)] or EMPTY) do
          if(q.cell ~= c and not (q.item == item and q.out ~= (kind == "out"))) then ok = false; end
        end
      end
    end
  end
  if(partial and placed < max(partial.min_drills or 1, 1)) then ok = false; end
  return {ok=ok, skip=skip, placed=placed, blocked=blocked};
end

-- Cell c at c.at into the map: its buildings (but drills left out) and port tiles.
function Plan:put(c)
  local map, sh = self.map, c.shape;
  -- (a bay stands on the ground its host keeps: nothing of its own to hold, and it goes where the host goes)
  if(c.bp.bay_of) then
    c.res, c.own, c.bld_keys, c.prt_keys = {ok=true, skip={}, placed=0}, {}, {}, {};
    return;
  end
  c.res = self:check(c, c.at.x, c.at.y, c.at.after, c.at.before);
  c.own, c.bld_keys, c.prt_keys, c.kept_keys = {}, {}, {}, {};
  for i, p in ipairs(sh.parts) do
    if(not c.res.skip[p.index]) then
      for x = c.at.x + p.x0, c.at.x + p.x1 do
        for y = c.at.y + p.y0, c.at.y + p.y1 do
          local k = key(x, y);
          SiteMap.add(map.bld, k, c);
          c.own[#c.own + 1] = k;
          -- (a tail's first belt stands on the ground of the row, which keeps it)
          if(not p.joint) then c.bld_keys[#c.bld_keys + 1] = k; end
          if(p.kept) then c.kept_keys[#c.kept_keys + 1] = k; end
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
      -- (ahead of an end in line is its taker's head: the taker's ground)
      if(not (kind == "in" and in_line_with(c.at.after, item)) and not (kind == "out" and in_line_with(c.at.before, item))) then
        c.prt_keys[#c.prt_keys + 1] = k;
      end
    end
  end
  local bay = self:bay_of(c);
  if(bay) then bay.at, bay.host = {x=c.at.x, y=c.at.y}, c; end
end
-- The cell of the bay that stands beside host c (the n-th such host's is the n-th bay), or nil.
function Plan:bay_of(c)
  if(not c.bp.reserved) then return nil; end
  local rank = 0;
  for i, o in ipairs(self.cells) do
    if(o.name == c.name) then
      rank = rank + 1;
      if(o == c) then break; end
    end
  end
  local n = 0;
  for i, o in ipairs(self.cells) do
    if(o.bp.bay_of == c.name) then
      n = n + 1;
      if(n == rank) then return o; end
    end
  end
  return nil;
end
function Plan:take(c)
  local map = self.map;
  local bay = self:bay_of(c);
  if(bay) then bay.at, bay.host = nil, nil; end
  for i, k in ipairs(c.own or EMPTY) do
    SiteMap.remove(map.bld, k, function(e) return e == c; end);
    SiteMap.remove(map.prt, k, function(e) return e.cell == c; end);
  end
  c.own = {};
end

-- ---------------------------------------------------------------- nets
function Plan:net(o, t, item, w)
  local n = {id=o.id .. ">" .. t.id .. "|" .. item, o=o, t=t, item=item, w=w,
    gap=is_ore(item) and o.bp.partial ~= nil, from=max(o.from, t.from), till=min(o.till, t.till),
    wall=smelts(o) or smelts(t)};
  n.ug = n.from >= self.ug_from;
  return n;
end

-- Net n's ends where its cells stand: s the tile ahead of the end (the belt
-- leaving it way sd), g the tile behind the head (entered way gd); direct when
-- the end runs straight into the head. A net off the coal bus starts at the
-- other half of its splitter (n.tap), one that comes into the bus ends in the
-- side of its tile (n.join).
function Floorplan.ends(n)
  local o, t, tap, join = n.o, n.t, n.tap, n.join;
  local e, hd = tap or o.shape.ports.out[n.item], join or t.shape.ports["in"][n.item];
  if(not (e and hd and o.at and t.at)) then return nil; end
  local sv, gv = DXY[e.d], DXY[hd.d];
  local sx, sy = (tap and tap.sx or o.at.x + e.x) + sv[1], (tap and tap.sy or o.at.y + e.y) + sv[2];
  local hx, hy;
  if(join) then hx, hy = join.x, join.y; else hx, hy = t.at.x + hd.x, t.at.y + hd.y; end
  return {s={sx, sy}, sd=e.d, g={hx - gv[1], hy - gv[2]}, gd=hd.d, direct=not join and sx == hx and sy == hy};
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
  -- (however little the flow model leaves for it: it counts assemblers at full work, in the game one with its
  -- output full stops taking and the plates run on, so a net with no way starves what it was to feed)
  return max(n.w, C.FAIL_W) * C.FAIL;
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
    if(is_ore(it) or it == "coal") then
      f = inflow(c, it, d);
      if(c.bp.partial and sends[it]) then f = f + R.ed * (c.res and c.res.placed or c.shape.electric); end
      f = min(f, R.belt);
      if(takes[it]) then
        if(it == "coal") then f = f - min(f, c.shape.wants.coal or 0); else f = f - smelt(c, it, d).smelt; end
      end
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
-- Whether two items of a cell's shape leave (kind "out") or enter ("in") by the one belt end: the two lanes of
-- one belt (a blueprint's `lanes`). One line serves both.
local function same_port(shape, kind, a, b)
  local p, q = shape.ports[kind][a], shape.ports[kind][b];
  return p ~= nil and q ~= nil and p.x == q.x and p.y == q.y and p.d == q.d;
end
Floorplan.same_port = same_port;

-- Whether a sender of shape `o_sh` sends, from its one end of `item`, every other item that rides a lane of the head
-- of `item` of shape `t_sh` (a head two items share takes both from one sender: from two, a line would come for each
-- and the second find its head taken; LabColumn's packs, 2026-12-20).
local function fills_head(o_sh, t_sh, item)
  for i, other in ipairs(t_sh.takes or EMPTY) do
    if(other ~= item and same_port(t_sh, "in", item, other) and not same_port(o_sh, "out", item, other)) then return false; end
  end
  return true;
end
Floorplan.fills_head = fills_head;

-- (want: the across position of the column a plate line should come from, to make a pair with the other plate's; but: the cells
-- passed over, {[cell]=true}, Plan:other_senders)
function Plan:pick_sender(s, item, want, but)
  local best;
  for i, o in ipairs(self.cells) do
    if(o ~= s and o.at and not (but and but[o]) and overlaps(o, s) and o.shape.ports.out[item] and fills_head(o.shape, s.shape, item)
        and (not s.bp.fed_by or o.name == s.bp.fed_by)
        and o.name == ((s.bp.takes_from or EMPTY)[item] or o.name) and (o.name == s.name or not has(o.bp.keeps, item))) then
      local free = true;
      for j, n in ipairs(self.nets) do
        if(n.o == o and (n.item == item or same_port(o.shape, "out", n.item, item))) then free = false; end
      end
      if(free and has(o.shape.takes, item)) then
        free = false;
        for j, n in ipairs(self.nets) do
          if(n.t == o and (n.item == item or same_port(o.shape, "in", n.item, item))) then free = true; end
        end
      end
      if(free) then
        local f = self:sends(o, item);
        if(not (is_ore(item) and f < C.CHAIN_MIN)) then
          -- (Plan:reseat only: the maker before one that passes the item on, both may show no flow, sends counts no
          -- assembler's product)
          local made = self.reseating and not has(o.shape.takes, item) and 1 or 0;
          local late = o.from > s.from and 1 or 0;
          local off = 0;
          if(want ~= nil) then
            local r = self:root_across(o, item);
            off = (r ~= nil and abs(r - want) <= C.PAIR_TOL) and 0 or 1;
          end
          if(not best or late < best.late or (late == best.late and (off < best.off
              or (off == best.off and (f > best.f or (f == best.f and (made > best.made
              or (made == best.made and o.from < best.o.from)))))))) then
            best = {o=o, f=f, late=late, off=off, made=made};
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
  -- (a column that sends to a head standing, the coal of a power row: the nearest ore to that head)
  if(bp.resource and not bp.power) then
    for i, item in ipairs(s.shape.sends) do
      local t = self:head_waiting(s, item);
      if(t) then
        local head = t.shape.ports["in"][item];
        return {t.at.x + head.x, t.at.y + head.y};
      end
    end
  end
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
  -- (labs: among the buildings that hold some of the latest stage that has any, where the packs are; the next row of a
  -- stage's own labs is put by place_lab, beside the one before)
  if(s.kind == "lab") then
    local latest, holders = -1, {};
    for i, o in ipairs(before) do
      if(o.kind ~= "lab") then
        for j, p in ipairs(o.shape.parts) do
          if(p.name == "lab") then holders[#holders + 1] = o; latest = max(latest, o.from); break; end
        end
      end
    end
    local sx, sy, n = 0, 0, 0;
    for i, o in ipairs(holders) do
      if(o.from == latest) then local cx, cy = centre(o); sx, sy, n = sx + cx, sy + cy, n + 1; end
    end
    if(n > 0) then return {sx / n, sy / n}; end
    local near = last(function(o) return o.kind == "lab"; end);
    if(near) then return near; end
  end
  -- (a power row takes its coal by a line: it stands where its water is, not by its sender)
  if(#s.shape.takes > 0 and not bp.power) then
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
  return last(function(o) return o.bp.power and o.bp.generates ~= false; end) or last(function() return true; end) or {self.landing[1], self.landing[2]};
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

-- The rows of labs of one stage, as a field: a column of LAB_COLUMN rows one after another along the lines, then the
-- next column across, beside the first row of the one before.
function Plan:place_lab(s)
  local sh, v = s.shape, LINE[self.turns];
  local mine = {};
  for i, o in ipairs(self.cells) do
    if(o ~= s and o.kind == "lab" and o.at and o.key == s.key and overlaps(o, s)) then mine[#mine + 1] = o; end
  end
  if(#mine == 0) then return false; end
  local function along(o) return o.at.x * v[1] + o.at.y * v[2]; end
  local prev = mine[#mine];
  local step_v = {v[1] * (sh.w + 1), v[2] * (sh.h + 1)};
  local step_u = {abs(v[2]) * (sh.w + 1), abs(v[1]) * (sh.h + 1)};
  local pa = self:across(prev.at.x, prev.at.y);
  local col = {};
  for i, o in ipairs(mine) do if(self:across(o.at.x, o.at.y) == pa) then col[#col + 1] = o; end end
  local first, final = col[1], col[1];
  for i = 2, #col do
    if(along(col[i]) < along(first)) then first = col[i]; end
    if(along(col[i]) > along(final)) then final = col[i]; end
  end
  local spots = {};
  if(#col < C.LAB_COLUMN) then spots[#spots + 1] = {final.at.x + step_v[1], final.at.y + step_v[2]}; end
  spots[#spots + 1] = {first.at.x + step_u[1], first.at.y + step_u[2]};
  spots[#spots + 1] = {first.at.x - step_u[1], first.at.y - step_u[2]};
  if(#col >= C.LAB_COLUMN) then spots[#spots + 1] = {final.at.x + step_v[1], final.at.y + step_v[2]}; end
  for i, p in ipairs(spots) do
    if(self:check(s, p[1], p[2]).ok) then s.at = {x=p[1], y=p[2]}; return true; end
  end
  return false;
end

-- Where the bot's search would put cell s: on the shore, its ore or about its
-- origin, the nearest that fits (a drill column: the one taking most drills).
function Plan:autoplace(s)
  if(s.kind == "lab" and self:place_lab(s)) then return true; end
  if(s.bp.carried and self.tail_name and self:place_line(s)) then return true; end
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
-- The across position of the output of the furnace column a line of `item` from `o` comes from (through the
-- assemblers that pass it on), or nil.
function Plan:root_across(o, item)
  local c, hops = o, 0;
  while(c and hops < 40) do
    if(smelts(c)) then
      local e = c.shape.ports.out[item];
      if(e and c.at) then return self:across(c.at.x + e.x, c.at.y + e.y); end
      return nil;
    end
    local m;
    for i, q in ipairs(self.nets) do if(q.t == c and q.item == item) then m = q; break; end end
    c = m and m.o;
    hops = hops + 1;
  end
  return nil;
end

-- The belt weight of the plate heads of s (set at the spot being tried) that stand in the line of their furnace
-- column: within LINE_TOL tiles across. Zero when the rule is off.
function Plan:line_hit(s, ins)
  if(C.LINE_BONUS == 0) then return 0; end
  local w = 0;
  for i, n in ipairs(ins) do
    if(n.item:sub(-6) == "-plate") then
      local hd, root = s.shape.ports["in"][n.item], self:root_across(n.o, n.item);
      if(hd and root and abs(self:across(s.at.x + hd.x, s.at.y + hd.y) - root) <= C.LINE_TOL) then w = w + n.w; end
    end
  end
  return w;
end

-- An iron column and a copper column are a pair when the copper plate's output is PAIR_GAP (+- PAIR_TOL) tiles across
-- on from the iron plate's: the heads of a consumer of both are that far apart. 1 when the furnace block s (set at the
-- spot being tried) makes such a pair with one that stands, else 0.
function Plan:pair_hit(s)
  if(C.PAIR_BONUS == 0 or not smelts(s)) then return 0; end
  local mine;
  for i, item in ipairs({"iron-plate", "copper-plate"}) do
    if(not mine and s.shape.ports.out[item]) then mine = item; end
  end
  if(not mine) then return 0; end
  local other = mine == "iron-plate" and "copper-plate" or "iron-plate";
  local function port(c, item) local e = c.shape.ports.out[item]; return self:across(c.at.x + e.x, c.at.y + e.y); end
  for i, m in ipairs(self.cells) do
    if(m ~= s and m.at and smelts(m) and overlaps(m, s) and m.shape.ports.out[other]) then
      local iron, copper;
      if(mine == "iron-plate") then iron, copper = port(s, mine), port(m, other); else iron, copper = port(m, other), port(s, mine); end
      if(abs(copper - iron - C.PAIR_GAP) <= C.PAIR_TOL) then return 1; end
    end
  end
  return 0;
end

function Plan:candidates(s, ins, may_replace, replacing)
  local bp, sh = s.bp, s.shape;
  local out, seen = {}, {};
  local was = s.at;
  local function take(x, y, in_line, before)
    local k = key(x, y);
    if(seen[k]) then return; end
    seen[k] = true;
    s.at = {x=x, y=y};
    local r = self:check(s, x, y, in_line, before);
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
    local direct = 0;
    for i, n in ipairs(ins) do
      local e = not n.gap and ends(n);
      if(e and e.direct) then direct = direct + 1; end
    end
    local score = est + C.PULL * sqrt((cx - self.landing[1]) ^ 2 + (cy - self.landing[2]) ^ 2) + (bp.partial and -3 * r.placed or 0)
      + 1.5 * burners - C.LINE_BONUS * self:line_hit(s, ins) - C.PAIR_BONUS * self:pair_hit(s) - C.DIRECT_BONUS * direct;
    out[#out + 1] = {x=x, y=y, after=in_line, before=before, est=est, score=score, placed=r.placed, over=over, n=#out + 1};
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
    -- the spot (X, Y) as a head in line: the item of its head straight on its sender's end, ALL when every head of a
    -- blueprint that takes more than one is (its belts carried straight on, see Floorplan.carry_tiles); and whether one
    -- such sender is built after it (no head right at the end of a sender built after it: that end would have no room then)
    local function at(X, Y)
      local in_line, early, joined, before = nil, false, {}, nil;
      s.at = {x=X, y=Y};
      for j, n in ipairs(ins) do
        local e = ends(n);
        if(e and e.direct and n.t == s) then in_line = n.item; early = early or n.o.from > s.from; joined[#joined + 1] = n.item; end
        if(e and e.direct and n.o == s) then before = before and (before .. "|" .. n.item) or n.item; end
      end
      if(in_line and #sh.takes > 1) then
        local all = true;
        for j, item in ipairs(sh.takes) do
          local one = false;
          for m, other in ipairs(joined) do one = one or other == item or same_port(sh, "in", other, item); end
          all = all and one;
        end
        if(all) then in_line = Floorplan.ALL; end
      end
      return in_line, early, before;
    end
    -- the spots where a head stands straight on its sender's end
    for i, n in ipairs(ins) do
      local o = n.o;
      local e, hd = n.t == s and not n.gap and not n.tap and not n.join and o.at and o.shape.ports.out[n.item], sh.ports["in"][n.item];
      if(e and hd and e.d == hd.d) then
        local X, Y = o.at.x + e.x + DXY[e.d][1] - hd.x, o.at.y + e.y + DXY[e.d][2] - hd.y;
        local in_line, early, before = at(X, Y);
        if(not early) then take(X, Y, in_line, before); end
      end
    end
    -- the spots where its ends run straight into the heads of a taker that stands (ground kept for later)
    for i, n in ipairs(ins) do
      local t = n.t;
      local e, hd = n.o == s and not n.tap and not n.join and t.at and sh.ports.out[n.item], t.shape.ports["in"][n.item];
      if(e and hd and e.d == hd.d) then
        local X, Y = t.at.x + hd.x - DXY[e.d][1] - e.x, t.at.y + hd.y - DXY[e.d][2] - e.y;
        local in_line, early, before = at(X, Y);
        if(not early) then take(X, Y, in_line, before); end
      end
    end
    -- the head's goal tile about the ideal point: each in-net's start (ten
    -- tiles on after a drill column)
    local wx, wy, ws = 0, 0, 0;
    s.at = {x=0, y=0};
    local outs = false;
    for i, n in ipairs(ins) do outs = outs or n.o == s; end
    for i, n in ipairs(ins) do
      local e = ends(n);
      if(e and outs) then
        -- (with lines from its ends: the corner each line would have it at, its end or head one tile off the other)
        local hd = sh.ports["in"][n.item];
        local px, py;
        if(n.o == s) then px, py = e.g[1] - e.s[1], e.g[2] - e.s[2];
        else px, py = e.s[1] - (hd.x - DXY[hd.d][1]), e.s[2] - (hd.y - DXY[hd.d][2]); end
        wx, wy, ws = wx + n.w * px, wy + n.w * py, ws + n.w;
      elseif(e) then
        local gap = n.gap and C.ORE_GAP or 1;
        wx = wx + n.w * (e.s[1] + DXY[e.sd][1] * gap);
        wy = wy + n.w * (e.s[2] + DXY[e.sd][2] * gap);
        ws = ws + n.w;
      end
    end
    local hd = ins[1] and sh.ports["in"][ins[1].item];
    local hx, hy;
    if(outs) then hx, hy = 0, 0;
    elseif(hd) then hx, hy = hd.x - DXY[hd.d][1], hd.y - DXY[hd.d][2];
    else hx, hy = floor(sh.w / 2), floor(sh.h / 2); end
    local cx, cy;
    if(ws > 0) then cx, cy = round(wx / ws), round(wy / ws);
    else local o = self:origin(s); cx, cy = round(o[1]), round(o[2]); end
    local tried = 0;
    for i, d in ipairs(spiral()) do
      local X, Y = cx + d[1] - hx, cy + d[2] - hy;
      local in_line, early, before = at(X, Y);
      if(not early) then take(X, Y, in_line, before); end
      tried = tried + 1;
      if(#out >= C.CANDS or tried > C.SPOT_TRIES) then break; end
    end
  end
  -- (furnace blocks on ore stand level, in one row, where one can: they are offered the spots at its height
  -- about what feeds them)
  if(smelts(s) and self.turns == 0 and self.row_y and not replacing) then
    local y = self.row_y;
    local sum, weight = 0, 0;
    for i, n in ipairs(ins) do
      local e, hd = n.o.at and n.o.shape.ports.out[n.item], sh.ports["in"][n.item];
      if(e and hd) then sum, weight = sum + n.w * (n.o.at.x + e.x - hd.x), weight + n.w; end
    end
    local from = (weight > 0 and round(sum / weight)) or (out[1] and out[1].x) or self.landing[1];
    for d = 0, C.ROW_REACH do
      take(from - d, y, nil);
      if(d > 0) then take(from + d, y, nil); end
    end
    -- (the wall stands in the ground held for it: every spot of its row)
    local hold = self.hold;
    if(hold) then
      for x = hold.x0, hold.x1 - sh.w + 1 do take(x, y, nil); end
    end
    -- (and of those the ones against a block that stands there: one wall of furnaces)
    local wall = {};
    if(C.WALL) then
      for i, m in ipairs(self.cells) do
        if(m ~= s and m.at and m.at.y == y and smelts(m) and overlaps(m, s)) then
          for g = C.WALL_GAP, C.WALL_GAPS do
            for j, x in ipairs({m.at.x + m.shape.w + g, m.at.x - sh.w - g}) do wall[x] = true; take(x, y, nil); end
          end
        end
      end
    end
    local level, flush, level_least, flush_least, load, every = {}, {}, INF, INF, 0, {};
    for i, c in ipairs(out) do
      if(c.y == y and (not hold or (c.x >= hold.x0 and c.x + sh.w - 1 <= hold.x1))) then
        level[#level + 1] = c;
        every[#every + 1] = c;
        level_least = min(level_least, c.score);
        if(wall[c.x]) then flush[#flush + 1] = c; flush_least = min(flush_least, c.score); end
      end
    end
    for i, n in ipairs(ins) do load = load + n.w; end
    if(#flush > 0 and flush_least <= level_least + C.WALL_MORE * load) then out = flush;
    elseif(#level > 0) then out = level; end
    -- (the slot of its kind, Plan:wall_slot, where the row has a spot at it)
    local fx = C.SLOTS and self:wall_slot(s, ins, y) or nil;
    if(fx ~= nil) then
      local f = {};
      for i, c in ipairs(every) do if(c.x == fx) then f[#f + 1] = c; end end
      if(#f > 0) then out = f; end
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

-- Puts cell s at spot c and lays the belts of `nets`, the other belts closed to them. Returns what they cost and those
-- of them that have no way from there (`first`: only the first such one, the rest not tried).
function Plan:settle(s, c, nets, keep, wide, first)
  s.at = {x=c.x, y=c.y, after=c.after, before=c.before};
  if(c.over) then self:replace(s, c.over); end
  self:put(s);
  if(keep or s.open_ends) then self:keep_heads(s, nets, keep); end
  local sum, lost = 0, {};
  for i, n in ipairs(nets) do
    n.path = Router.route(self.map, n, ends(n), INF, wide);
    Router.put(self.map, n);
    n.shut = nil;
    sum = sum + routed(n);
    if(not n.path) then
      lost[#lost + 1] = n;
      if(first) then break; end
    end
  end
  return sum, lost;
end

-- The same, with s and the belts taken off again.
function Plan:try_at(s, c, nets, keep, wide, first)
  local sum, lost = self:settle(s, c, nets, keep, wide, first);
  for i, n in ipairs(nets) do Router.take(self.map, n); n.path, n.shut = nil, nil; end
  self:take(s);
  if(c.over) then self:unreplace(s); end
  s.at = nil;
  return sum, lost;
end

-- How many cells of s's stage after it stand one straight on the end of the one before from spot c of s (a candidate),
-- each the next of the stage taking what the one before sends (Plan:next_taker), on the ground as it is; and the
-- cells of the stage whose ends run straight into one of those.
function Plan:chain_links(s, c)
  if(c.over) then return 0; end
  s.at = {x=c.x, y=c.y, after=c.after, before=c.before};
  self:put(s);
  local placed, cur, links = {s}, s, 0;
  for depth = 1, 8 do
    local t = self:next_taker(cur);
    if(not t or t.kind ~= "net" or t.bp.partial) then break; end
    local X, Y, joined = nil, nil, {};
    for j, item in ipairs(t.shape.takes) do
      local e, hd = cur.shape.ports.out[item], t.shape.ports["in"][item];
      if(e and hd and e.d == hd.d) then
        local x, y = cur.at.x + e.x + DXY[e.d][1] - hd.x, cur.at.y + e.y + DXY[e.d][2] - hd.y;
        if(not X) then X, Y = x, y; end
        if(x == X and y == Y) then joined[#joined + 1] = item; end
      end
    end
    if(not X) then break; end
    local in_line = joined[#joined];
    if(#t.shape.takes > 1 and #joined == #t.shape.takes) then in_line = Floorplan.ALL; end
    if(not self:check(t, X, Y, in_line).ok) then break; end
    t.at = {x=X, y=Y, after=in_line};
    self:put(t);
    placed[#placed + 1] = t;
    links = links + 1;
    cur = t;
  end
  -- (and the cells of the stage sending into one of those straight: ground kept for a block that feeds the chain)
  local chain = #placed;
  for i, u in ipairs(self.cells) do
    if(not u.at and u.key == s.key and u.kind == "net" and not u.bp.partial) then
      -- (the spot with the most of its ends in line)
      local spots, X, Y, items = {}, nil, nil, {};
      for j = 1, chain do
        local t = placed[j];
        for m, item in ipairs(u.shape.sends) do
          local e, hd = u.shape.ports.out[item], has(t.shape.takes, item) and t.shape.ports["in"][item];
          if(e and hd and e.d == hd.d) then
            local x, y = t.at.x + hd.x - DXY[e.d][1] - e.x, t.at.y + hd.y - DXY[e.d][2] - e.y;
            local k = key(x, y);
            spots[k] = spots[k] or {};
            local list = spots[k];
            list[#list + 1] = item;
            if(#list > #items) then X, Y, items = x, y, list; end
          end
        end
      end
      local before = X and table.concat(items, "|");
      if(X and self:check(u, X, Y, nil, before).ok) then
        u.at = {x=X, y=Y, before=before};
        self:put(u);
        placed[#placed + 1] = u;
        links = links + 1;
      end
    end
  end
  for k = #placed, 1, -1 do self:take(placed[k]); placed[k].at = nil; end
  return links;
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

-- ---------------------------------------------------------------- carrying on a power row
-- Cell s as its blueprint in `orient` ({turns=, mirror=}; nil: the base's).
function Plan:turn(s, orient)
  local bp = self.library(s.name, orient);
  s.bp, s.shape, s.orient = bp, Floorplan.shape(bp), orient;
end

-- Cell s turned into its tail (a row with no pump of its own), in `orient`.
function Plan:to_tail(s, orient)
  local bp = self.library(s.tail_name, orient);
  s.bp, s.shape, s.orient, s.tail = bp, Floorplan.shape(bp), orient, true;
end

-- A tail's step along its row: from one boiler to the one before it ({dx, dy}, towards the pump) and how
-- many boilers it adds.
local function tail_step(tail)
  local anchor = tail.anchors[1];
  local back, own = nil, 0;
  for i, b in ipairs(tail.buildings) do
    if(b.type == anchor.type) then
      own = own + 1;
      local dx, dy = anchor.position.x - b.position.x, anchor.position.y - b.position.y;
      if(not back or dx * dx + dy * dy < back[1] * back[1] + back[2] * back[2]) then back = {dx, dy}; end
    end
  end
  return back, own;
end

-- The middle of what the base is built about: the landing and the nearest patch of each ore.
function Plan:middle()
  if(self.mid) then return self.mid[1], self.mid[2]; end
  local lx, ly = self.landing[1], self.landing[2];
  local near = {};
  for i, p in ipairs(select(2, self:ores())) do
    local d = (p.cx - lx) ^ 2 + (p.cy - ly) ^ 2;
    if(not near[p.ore] or d < near[p.ore].d) then near[p.ore] = {d=d, x=p.cx, y=p.cy}; end
  end
  local x, y, n = lx, ly, 1;
  for i, ore in ipairs({"coal", "copper-ore", "iron-ore", "stone"}) do
    if(near[ore]) then x, y, n = x + near[ore].x, y + near[ore].y, n + 1; end
  end
  self.mid = {x / n, y / n};
  return self.mid[1], self.mid[2];
end

-- The centre of the free end of the row of cell s at X, Y once it is carried on to ROW_BOILERS; nil when the
-- ground of one of the tails to come is taken.
function Plan:line_end(s, X, Y)
  local tail = self.library(self.tail_name, s.orient);
  local anchor = tail and tail.anchors and tail.anchors[1];
  if(not anchor) then return nil; end
  local back, own = tail_step(tail);
  local far, n = nil, 0;
  for i, b in ipairs(s.bp.buildings) do
    if(b.type == anchor.type) then
      n = n + 1;
      local x, y = X + b.position.x, Y + b.position.y;
      if(not far or x * back[1] + y * back[2] < far[1] * back[1] + far[2] * back[2]) then far = {x, y}; end
    end
  end
  if(not far) then return nil; end
  local more = {bp=tail, shape=Floorplan.shape(tail), from=s.from, till=s.till};
  while(n + own <= C.ROW_BOILERS) do
    local x, y = floor(far[1] - anchor.position.x + 0.5), floor(far[2] - anchor.position.y + 0.5);
    if(not self:check(more, x, y).ok) then return nil; end
    n = n + own;
    far = {far[1] - back[1] * own, far[2] - back[2] * own};
  end
  return far;
end

--[[
  A power row that later ones carry on, placed for the whole line: of every turn
  and shore tile the nearest to its origin where the row and the tails to come
  all fit and the line leads away from the middle of the base, so that nothing of
  the base is behind it; else the nearest where the line fits at all. False when
  none does (the row alone then).
]]
function Plan:place_line(s)
  local o = self:origin(s);
  local ox, oy = round(o[1]), round(o[2]);
  local mx, my = self:middle();
  local was = {s.bp, s.shape, s.orient};
  local away, any;
  for k, orient in ipairs(Orientation.all(self.turns)) do
    self:turn(s, orient);
    local pump;
    for i, p in ipairs(s.shape.parts) do if(p.water) then pump = p; end end
    local w = pump.water[#pump.water];
    local cands = by_distance(self:shore(), ox, oy, w.x, w.y);
    table.sort(cands, nearest_first);
    for i, c in ipairs(cands) do
      if(away and c[3] >= away.d) then break; end
      if(self:check(s, c[1], c[2]).ok) then
        local e = self:line_end(s, c[1], c[2]);
        if(e) then
          if(not any or c[3] < any.d) then any = {x=c[1], y=c[2], d=c[3], orient=orient}; end
          local px, py = c[1] + pump.x0 + 0.5, c[2] + pump.y0 + 0.5;
          if((e[1] - px) * (px - mx) + (e[2] - py) * (py - my) > 0) then
            away = {x=c[1], y=c[2], d=c[3], orient=orient};
            break;
          end
        end
      end
    end
  end
  local best = away or any;
  if(not best) then s.bp, s.shape, s.orient = was[1], was[2], was[3]; return false; end
  self:turn(s, best.orient);
  s.at = {x=best.x, y=best.y};
  return true;
end

-- Cell s as its tail at the end of a power row planned before it, as BuildBlueprintTask:findAtTail finds it in
-- the game: its anchor boiler on a boiler of the row, its own on free ground past it, the row no longer than
-- ROW_BOILERS. Whether it found one.
function Plan:append(s)
  if(not s.tail_name) then return false; end
  -- the boilers standing with s, by their centre
  local boilers, list = {}, {};
  local function at(x, y) return floor(x * 2 + 0.5) .. "," .. floor(y * 2 + 0.5); end
  for i, h in ipairs(self.cells) do
    if(h ~= s and h.at and h.kind == "power" and h.from <= s.from and overlaps(h, s)) then
      for j, b in ipairs(h.bp.buildings) do
        if(prototypes.entity[b.type].type == "boiler") then
          local x, y = h.at.x + b.position.x, h.at.y + b.position.y;
          boilers[at(x, y)] = true;
          list[#list + 1] = {x, y, b.type, b.direction or 0, h.orient};
        end
      end
    end
  end
  local was = {s.bp, s.shape, s.orient};
  for i, b in ipairs(list) do
    -- (the tail turned as the row it carries on)
    local tail = self.library(s.tail_name, b[5]);
    local anchor = tail and tail.anchors and tail.anchors[1];
    if(anchor and anchor.type == b[3] and (anchor.direction or 0) == b[4]) then
      local back, own = tail_step(tail);
      local length, x, y = 0, b[1], b[2];
      while(boilers[at(x, y)]) do length, x, y = length + 1, x + back[1], y + back[2]; end
      if(length + own <= C.ROW_BOILERS) then
        self:to_tail(s, b[5]);
        local X, Y = floor(b[1] - anchor.position.x + 0.5), floor(b[2] - anchor.position.y + 0.5);
        if(self:check(s, X, Y).ok) then
          s.at = {x=X, y=Y};
          return true;
        end
        s.bp, s.shape, s.orient, s.tail = was[1], was[2], was[3], nil;
      end
    end
  end
  return false;
end

-- Whether column s sends what a power row of the plan takes.
function Plan:feeds_power(s)
  for i, item in ipairs(s.shape.sends) do
    for j, t in ipairs(self.cells) do
      if(t.kind == "power" and overlaps(t, s) and t.shape.ports["in"][item]) then return true; end
    end
  end
  return false;
end

-- A cell standing with column s whose head takes `item` by no line yet but one from s, or nil: a power row's
-- first, one built by the column's stage or earlier (a later plant would keep the column's end from the
-- furnaces); then, for coal, a furnace block's.
function Plan:head_waiting(s, item)
  for pass = 1, 2 do
    for i, t in ipairs(self.cells) do
      local kind;
      if(pass == 1) then kind = t.kind == "power" and t.from <= s.from;
      else kind = t.kind ~= "power" and item == "coal"; end
      if(kind and t ~= s and t.at and overlaps(t, s) and t.shape.ports["in"][item]) then
        local free = true;
        for j, n in ipairs(self.nets) do
          if(n.t == t and n.item == item and n.o ~= s) then free = false; end
        end
        if(free) then return t; end
      end
    end
  end
  return nil;
end

-- A cell of ground kept for later (a stage's `reserve`), placed, with a head of `item` no line comes to yet, for s to
-- send it to, or nil.
function Plan:kept_waiting(s, item)
  for i, t in ipairs(self.cells) do
    if(t.kept and t ~= s and t.at and overlaps(t, s) and t.shape.ports["in"][item] and fills_head(s.shape, t.shape, item)) then
      local free = true;
      for j, n in ipairs(self.nets) do
        if(n.t == t and (n.item == item or same_port(t.shape, "in", n.item, item))) then free = false; end
      end
      if(free) then return t; end
    end
  end
  return nil;
end

-- The coal of the furnace blocks: from a column's end, or a fed block's, on to the next block's head, the
-- nearest two first, so one column serves them all. Wired once everything stands: a block goes beside its
-- drills before the coal column does, and its coal must not decide the spot.
function Plan:chain_coal()
  local fed, used = {}, {};
  for i, n in ipairs(self.nets) do
    if(n.item == "coal") then fed[n.t.id], used[n.o.id] = true, true; end
  end
  while(true) do
    local from, to, best;
    for i, t in ipairs(self.cells) do
      local head = t.at and t.kind ~= "power" and t.shape.ports["in"].coal;
      if(head and not fed[t.id]) then
        for j, o in ipairs(self.cells) do
          local e = o ~= t and o.at and not used[o.id] and overlaps(o, t) and o.shape.ports.out.coal;
          if(e and (fed[o.id] or not o.shape.ports["in"].coal)) then
            local d = abs(o.at.x + e.x - t.at.x - head.x) + abs(o.at.y + e.y - t.at.y - head.y);
            if(not best or d < best) then from, to, best = o, t, d; end
          end
        end
      end
    end
    if(not from) then return; end
    self.nets[#self.nets + 1] = self:net(from, to, "coal", C.COAL_W);
    fed[to.id], used[from.id] = true, true;
  end
end

-- ---------------------------------------------------------------- the coal bus
-- The straight tiles of the coal belts laid, where a belt may be split off or come in: {{x=, y=, d=, n=}}.
function Plan:straights()
  local used = {};
  for i, n in ipairs(self.nets) do
    if(n.tap) then used[key(n.tap.x, n.tap.y)] = true; end
    if(n.join) then used[key(n.join.x, n.join.y)] = true; end
  end
  local out = {};
  for i, n in ipairs(self.nets) do
    if(n.item == "coal" and n.path) then
      local t = n.path.tiles;
      for j = 2, #t - 1 do
        local x, y, d = t[j][1], t[j][2], t[j][3];
        if(t[j][4] == "b" and t[j - 1][3] == d and not used[key(x, y)]) then out[#out + 1] = {x=x, y=y, d=d, n=n}; end
      end
    end
  end
  return out;
end

function Plan:free(n, x, y)
  return not self.map:closed(n, x, y) and self.map:others(n, key(x, y)) == 0;
end

-- Coal belt laid from or to the one of `spots` ({low= a lower bound of its length, set= () -> the net, its tap or
-- join put on it, or nil}) that gives the shortest, under `cap`: {cost=, net=, path=} or nil.
function Plan:shortest(spots, cap)
  for i, f in ipairs(spots) do f.i = i; end
  table.sort(spots, function(a, b) if(a.low ~= b.low) then return a.low < b.low; end return a.i < b.i; end);
  local best, tried = nil, 0;
  for i, f in ipairs(spots) do
    local under = best and best.cost or cap;
    if(f.low >= under or tried >= C.BUS_TRIES) then break; end
    local net = f.set();
    if(net) then
      tried = tried + 1;
      -- (the splitter's other half is a tile nothing may be laid through, the branch included)
      local half, k = {from=net.from, till=net.till}, net.tap and key(net.tap.sx, net.tap.sy);
      if(k) then SiteMap.add(self.map.use, k, half); end
      local path = Router.route(self.map, net, ends(net), INF);
      if(k) then SiteMap.remove(self.map.use, k, function(m) return m == half; end); end
      local own = path ~= nil;
      for j, t in ipairs(path and path.tiles or EMPTY) do
        if(self.map:others(net, key(t[1], t[2])) > 0) then own = false; end
      end
      if(own) then
        local cost = #path.tiles + Router.UG_PEN * path.ug + (net.tap and 1 or 0);
        if(cost < under) then best = {cost=cost, net=net, path=path}; end
      end
    end
  end
  return best;
end

-- The cheapest way coal gets to the head of `t`: from the free end of a block it passes through, or off a
-- splitter on a straight tile of what is laid, fed by the column `first`.
function Plan:bus_join(first, t, cap)
  local head = t.shape.ports["in"].coal;
  local gx, gy = t.at.x + head.x, t.at.y + head.y;
  local function far(x, y) return abs(x - gx) + abs(y - gy); end
  local spots, fed, used = {}, {}, {};
  for i, n in ipairs(self.nets) do
    if(n.item == "coal" and n.path) then
      fed[n.t.id] = true;
      if(not n.tap) then used[n.o.id] = true; end
    end
  end
  for i, o in ipairs(self.cells) do
    local e = o ~= t and o.at and not used[o.id] and fed[o.id] and o.shape.ports["in"].coal and o.shape.ports.out.coal;
    if(e and overlaps(o, t)) then
      spots[#spots + 1] = {low=far(o.at.x + e.x, o.at.y + e.y), set=function() return self:net(o, t, "coal", C.COAL_W); end};
    end
  end
  for i, q in ipairs(self:straights()) do
    for j, side in ipairs({1, 3}) do
      local v, ahead = DXY[(q.d + side) % 4], DXY[q.d];
      local sx, sy = q.x + v[1], q.y + v[2];
      local ax, ay = sx + ahead[1], sy + ahead[2];
      spots[#spots + 1] = {low=far(ax, ay) + 1, set=function()
        local n = self:net(first, t, "coal", C.COAL_W);
        -- (no splitter before logistics)
        if(not n.ug or not self:free(n, sx, sy) or not self:free(n, ax, ay)) then return nil; end
        n.tap = {x=q.x, y=q.y, d=q.d, sx=sx, sy=sy, on=q.n.id};
        return n;
      end};
    end
  end
  return self:shortest(spots, cap);
end

-- Another column's belt into the side of what is laid (`t`: a cell the net is counted to).
function Plan:bus_merge(column, t, cap)
  local out = column.shape.ports.out.coal;
  local x, y = column.at.x + out.x, column.at.y + out.y;
  local spots = {};
  for i, q in ipairs(self:straights()) do
    for j, side in ipairs({1, 3}) do
      local v = DXY[(q.d + side) % 4];
      local gx, gy = q.x + v[1], q.y + v[2];
      spots[#spots + 1] = {low=abs(x - gx) + abs(y - gy), set=function()
        local n = self:net(column, t, "coal", C.COAL_W);
        if(not self:free(n, gx, gy)) then return nil; end
        n.join = {x=q.x, y=q.y, d=(q.d + side + 2) % 4, on=q.n.id};
        return n;
      end};
    end
  end
  return self:shortest(spots, cap);
end

function Plan:lay(n, path)
  n.path = path;
  Router.put(self.map, n);
  self.nets[#self.nets + 1] = n;
end

--[[
  The coal as one bus: once everything stands and is routed, the coal belts are laid again as one tree, in the
  order of building, so what a branch is split off stands by then. The first column's belt goes to the head
  nearest it; then the cheapest first, each head is joined to what is laid (Plan:bus_join) and each other column
  comes into its side (Plan:bus_merge). A head with no way gets no net: the bot joins it to the nearest free end
  (ConnectBelts). Without a coal column nothing changes.
]]
function Plan:lay_bus()
  local function port(c, kind) return c.at and c.shape.ports[kind].coal; end
  local function order(a, b) if(a.from ~= b.from) then return a.from < b.from; end return a.n < b.n; end
  local columns = {};
  for i, c in ipairs(self.cells) do
    if(port(c, "out") and not c.shape.ports["in"].coal) then columns[#columns + 1] = c; end
  end
  table.sort(columns, order);
  local first = columns[1];
  if(not first) then return; end
  -- (a head's belt weighs what it weighed: the boilers' what the column mines)
  local kept, weight = {}, {};
  for i, n in ipairs(self.nets) do
    if(n.item == "coal") then
      Router.take(self.map, n);
      weight[n.t] = n.w;
    else
      kept[#kept + 1] = n;
    end
  end
  self.nets = kept;
  local heads, more = {}, {};
  for i, c in ipairs(self.cells) do
    if(port(c, "in") and overlaps(c, first)) then heads[#heads + 1] = c; end
  end
  table.sort(heads, order);
  for i = 2, #columns do more[#more + 1] = columns[i]; end
  local function when(t) return max(t.from, first.from); end
  local function without(list, drop)
    local out = {};
    for i, c in ipairs(list) do if(not drop[c]) then out[#out + 1] = c; end end
    return out;
  end
  local trunk;
  while(#heads > 0 or #more > 0) do
    local now = INF;
    for i, t in ipairs(heads) do now = min(now, when(t)); end
    for i, c in ipairs(more) do now = min(now, c.from); end
    local ready, joining, best = {}, {}, nil;
    for i, t in ipairs(heads) do if(when(t) == now) then ready[#ready + 1] = t; end end
    for i, c in ipairs(more) do if(c.from == now) then joining[#joining + 1] = c; end end
    if(not trunk) then
      for i, t in ipairs(ready) do
        local n = self:net(first, t, "coal", C.COAL_W);
        local path = Router.route(self.map, n, ends(n), INF);
        local own = path ~= nil and #path.tiles >= 3;
        for j, tile in ipairs(path and path.tiles or EMPTY) do
          if(self.map:others(n, key(tile[1], tile[2])) > 0) then own = false; end
        end
        if(own and (not best or #path.tiles < best.cost)) then best = {cost=#path.tiles, net=n, path=path, t=t}; end
      end
      if(best) then trunk = best.t; end
    else
      for i, t in ipairs(ready) do
        local found = self:bus_join(first, t, best and best.cost or INF);
        if(found) then best = found; best.t = t; end
      end
      for i, c in ipairs(joining) do
        local found = self:bus_merge(c, trunk, best and best.cost or INF);
        if(found) then best = found; best.column = c; end
      end
    end
    local drop = {};
    if(not best) then
      -- (none of these can be joined: left to the bot)
      for i, t in ipairs(ready) do drop[t] = true; end
      for i, c in ipairs(joining) do drop[c] = true; end
    else
      if(best.t) then best.net.w = weight[best.t] or best.net.w; end
      self:lay(best.net, best.path);
      drop[best.column or best.t] = true;
    end
    heads, more = without(heads, drop), without(more, drop);
  end
end

-- The nets to the heads of cell s that stands already (a power row, whose spot its water decides: the belt of
-- its coal is routed to it).
function Plan:feed(s)
  for i, item in ipairs(s.shape.takes) do
    local p = self:pick_sender(s, item);
    if(p) then
      local n = self:net(p.o, s, item, max(0.5, min(rate().belt, p.f)));
      n.path = Router.route(self.map, n, ends(n), INF);
      Router.put(self.map, n);
      self.nets[#self.nets + 1] = n;
    end
  end
end

-- Cell s placed with the nets to its heads.
function Plan:place(s)
  local bp = s.bp;
  if(s.tail_name and self:append(s)) then
    self:put(s);
    return true;
  end
  if((#s.shape.takes == 0 and #s.shape.sends == 0) or bp.power) then
    -- burner buildings near the landing, power where the bot would put it
    if(not ((s.kind == "burner" and self:place_burner(s)) or self:autoplace(s))) then return false; end
    self:put(s);
    if(bp.power) then self:feed(s); end
    return true;
  end
  local R = rate();
  local ins = {};
  -- (a consumer of both plates takes the copper first, and the iron from the column that makes a pair with it)
  local order = s.shape.takes;
  if(C.PAIR_PICK and has(s.shape.takes, "copper-plate") and has(s.shape.takes, "iron-plate")) then
    order = {"copper-plate"};
    for i, item in ipairs(s.shape.takes) do if(item ~= "copper-plate") then order[#order + 1] = item; end end
  end
  local copper_at;
  for i, item in ipairs(order) do
    local want = (item == "iron-plate" and copper_at ~= nil) and copper_at - C.PAIR_GAP or nil;
    local p = item ~= "coal" and self:pick_sender(s, item, want); -- (coal: chain_coal)
    if(p and item == "copper-plate") then copper_at = self:root_across(p.o, item); end
    if(p) then
      -- (an item that rides the other lane of a line already planned to this head has that line)
      local twin = false;
      for j, n in ipairs(ins) do
        if(n.o == p.o and same_port(p.o.shape, "out", n.item, item) and same_port(s.shape, "in", n.item, item)) then twin = true; end
      end
      if(not twin) then ins[#ins + 1] = self:net(p.o, s, item, max(0.5, min(R.belt, p.f))); end
    end
  end
  -- (the nets stay in the order of the blueprint's `takes`: it decides the order they are laid in)
  if(order ~= s.shape.takes) then
    local idx = {};
    for i, item in ipairs(s.shape.takes) do idx[item] = i; end
    table.sort(ins, function(a, b) return idx[a.item] < idx[b.item]; end);
  end
  -- (one fed by a blueprint of its own has no use without it: not placed, and the bot would not build it)
  if(bp.fed_by and #ins == 0) then return false; end
  -- (and the lines from its ends to the heads of ground kept for later that wait for what it sends: the plan placed
  -- that ground with the stage that kept it, before this sender, so the head had no line yet)
  for i, item in ipairs(s.shape.sends) do
    local t = item ~= "coal" and self:kept_waiting(s, item);
    -- (an item on the other lane of a line already planned to that head has that line)
    for j, n in ipairs(ins) do
      if(t and n.o == s and n.t == t and same_port(s.shape, "out", n.item, item) and same_port(t.shape, "in", n.item, item)) then t = nil; end
    end
    if(t) then ins[#ins + 1] = self:net(s, t, item, max(0.5, min(R.belt, t.shape.wants[item] or 1))); end
  end
  -- (and the lines from its ends to heads that stand: a column's coal to a power row)
  for i, item in ipairs(bp.partial and s.shape.sends or EMPTY) do
    local t = self:head_waiting(s, item);
    -- (the furnaces burn little: their line weighs the least)
    if(t) then ins[#ins + 1] = self:net(s, t, item, t.kind == "power" and max(0.5, min(R.belt, R.ed * s.shape.electric)) or C.COAL_W); end
  end
  local cands = self:candidates(s, ins, true);
  if(#cands == 0) then
    -- nowhere about its senders: where the bot would put it, its nets kept
    if(not self:autoplace(s)) then return false; end
    cands = {{x=s.at.x, y=s.at.y, score=0, est=0, placed=0}};
    s.at = nil;
  end
  local late = self:on_top(s);
  if(late and self:other_senders(s, ins, cands)) then
    local other = self:candidates(s, ins, true);
    if(#other > 0) then cands = other; end
  end
  -- (the first of blocks its stage builds one on the end of the other: a spot counts as many of them as fit there in line)
  -- (one fed by a block of its stage already placed is not the first: it goes on the end of that one)
  local first = true;
  for i, n in ipairs(ins) do
    if(n.t == s and n.o.key == s.key and n.o.at) then first = false; end
  end
  if(C.CHAIN_BONUS > 0 and first and s.kind == "net" and #cands > 1 and self:next_taker(s)) then
    for i, c in ipairs(cands) do c.score = c.score - C.CHAIN_BONUS * self:chain_links(s, c); end
    table.sort(cands, function(a, b) if(a.score ~= b.score) then return a.score < b.score; end return a.n < b.n; end);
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
      looked[i] = {x=c.x, y=c.y, after=c.after, before=c.before, est=c.est, placed=c.placed, over=c.over, n=i,
        score=c.score + (tc[1] and tc[1].score or C.FAIL * 10)};
    end
    table.sort(looked, function(a, b) if(a.score ~= b.score) then return a.score < b.score; end return a.n < b.n; end);
    top = looked;
  end
  while(#top > C.TOP) do table.remove(top); end
  local best, keep, wide = top[1], nil, nil;
  if(#ins > 0 and #top > 1) then
    -- (a late block's own belts first leave the tile past each of its ends free, for the next late block: on seed 1 the copper of
    -- `structures` ran right along its ends, 2026-12-26; where that lets no spot through, as without it)
    local was = {};
    for i, n in ipairs(ins) do was[i] = n; end
    for pass = late and 1 or 2, 2 do
      s.open_ends = pass == 1 or nil;
      for i, n in ipairs(was) do ins[i] = n; end
      local bc, open = INF, false;
      for i, c in ipairs(top) do
        local cost, lost = self:try_at(s, c, ins);
        local v = cost + c.score - c.est;
        if(v < bc) then bc, best, open = v, c, #lost == 0; end
      end
      if(late and not open) then best, keep, wide, open = self:open_spot(s, ins, cands, best); end
      if(open) then break; end
    end
  end
  self:settle(s, best, ins, keep, wide);
  s.open_ends = nil;
  for i, n in ipairs(ins) do self.nets[#self.nets + 1] = n; end
  return true;
end

-- Whether cell s is of a stage placed last (`on_top`).
function Plan:on_top(s) return self.stages[s.from].on_top == true; end

-- The belts of a late block s whose sender's end has no way, in the wide window too, to any of the C.TOP cheapest spots of
-- `cands` (closed in by what stands): each from the next free sender that has one, if any (seeds 1 and 950356627 with an iron pair
-- kept, 2026-12-26: the end of the second circuit line). Whether any was changed. Not for a head two items share.
function Plan:other_senders(s, ins, cands)
  local changed = false;
  for i, n in ipairs(ins) do
    local alone = n.t == s;
    for j, item in ipairs(s.shape.takes) do
      if(item ~= n.item and same_port(s.shape, "in", n.item, item)) then alone = false; end
    end
    local function has_way(m)
      for j = 1, min(#cands, C.TOP) do
        local sum, lost = self:try_at(s, cands[j], {m}, false, Router.WIDE);
        if(#lost == 0) then return true; end
      end
      return false;
    end
    local but, m = {}, n;
    while(alone and m and not has_way(m)) do
      but[m.o] = true;
      local p = self:pick_sender(s, n.item, nil, but);
      m = p and self:net(p.o, s, n.item, max(0.5, min(rate().belt, p.f)));
    end
    if(alone and m and m ~= n) then ins[i] = m; changed = true; end
  end
  return changed;
end

-- Which spots of `cands` a belt of `ins` into cell s has no way to in the window, whatever the order ({[index]=true}): it
-- can't get to them even with s nowhere and the others not laid, and those only close more ground to it.
function Plan:cut_off(s, ins, cands, wide)
  local map, off = self.map, {};
  for i, n in ipairs(ins) do
    local heads, from, x0, y0, x1, y1 = {}, nil, INF, INF, -INF, -INF;
    for j, c in ipairs(n.t == s and cands or EMPTY) do
      s.at = c;
      local e = ends(n);
      if(e and not e.direct and not c.over) then
        local a0, b0, a1, b1 = Router.window(map, e, wide);
        x0, y0, x1, y1 = min(x0, a0), min(y0, b0), max(x1, a1), max(y1, b1);
        heads[j], from = e.g, e;
      end
    end
    s.at = nil;
    local reached = from and Router.reach(map, n, from, x0, y0, x1, y1);
    for j, g in pairs(heads) do off[j] = off[j] or not reached(g[1], g[2]); end
  end
  return off;
end

-- A spot of `cands` for cell s of a stage placed last that lets every belt of `ins` through, when none of the first C.TOP
-- does (`best` is the cheapest of those): on a finished base no belt makes way later. The first spot past them that does;
-- with no such spot, all of them again with the belts that had no way from the best one laid first (`ins` is put in that
-- order). Then the same with each belt kept off the tiles before the block's other heads (keep_heads), then in the wider
-- window of lay_wide too, last in one wider still (Router.FAR: round a red column that 13 lab columns grew on, seed 4) (seed 950356627, 2026-12-26: the ground held for the furnaces lay across the way of the plastic, and
-- the copper over the tile before its head). `best` when nothing helps. Returns the spot, whether the heads
-- are kept, the window to lay it in and whether every belt has a way.
function Plan:open_spot(s, ins, cands, best)
  local was, off = {}, nil;
  for i, n in ipairs(ins) do was[i] = n; end
  for step = 1, 4 do
    local keep, wide = step > 1, step == 3 and Router.WIDE or step == 4 and Router.FAR or nil;
    if(step ~= 2) then off = self:cut_off(s, was, cands, wide); end
    local dead = {}; -- the spots where a belt laid before all the others had no way: it has none in any order
    for i in ipairs(cands) do dead[i] = off[i]; end
    for i, n in ipairs(was) do ins[i] = n; end
    for round = 0, #ins - 1 do
      if(round > 0) then
        local sum, lost = self:try_at(s, best, ins, keep, wide);
        local first, rest = {}, {};
        for i, n in ipairs(ins) do table.insert(has(lost, n) and first or rest, n); end
        for i, n in ipairs(rest) do first[#first + 1] = n; end
        for i, n in ipairs(first) do ins[i] = n; end
      end
      for i = (round > 0 or keep) and 1 or C.TOP + 1, #cands do
        if(not dead[i]) then
          local sum, lost = self:try_at(s, cands[i], ins, keep, wide, true);
          if(#lost == 0) then return cands[i], keep, wide, true; end
          dead[i] = lost[1] == ins[1];
        end
      end
    end
  end
  return best;
end

-- The tile before each head and end of cell s that a belt of `nets` is for, closed to the others of them (`keep`), and the one
-- past each of its ends, closed to those it is not for (`s.open_ends`, Plan:place). SiteMap:closed; n.shut, until they are laid.
function Plan:keep_heads(s, nets, keep)
  local at, shut = {}, {};
  for i, n in ipairs(nets) do
    local e = ends(n);
    local t = e and not e.direct and (n.t == s and e.g or e.s);
    at[i] = t and key(t[1], t[2]) or false;
    if(keep and at[i]) then shut[#shut + 1] = at[i]; end
  end
  for i, item in ipairs(s.open_ends and s.shape.sends or EMPTY) do
    local e = s.shape.ports.out[item];
    if(e) then shut[#shut + 1] = key(s.at.x + e.x + DXY[e.d][1], s.at.y + e.y + DXY[e.d][2]); end
  end
  for i, n in ipairs(nets) do
    n.shut = {};
    for j, k in ipairs(shut) do if(k ~= at[i]) then n.shut[k] = true; end end
  end
end

-- The cells of the stages placed last (`on_top`; user, 2026-12-26): one by one, columns first, then what belts feed, last the
-- shore blocks that make no power (kind "power", no belts: AcidPlant), when the rest of the base stands. Nothing of the rest moves for them, no belt of it is laid anew; what finds no spot or no way is told as for any other.
function Plan:place_on_top()
  local cells = {};
  for i, c in ipairs(self.cells) do if(c.kind and not c.at and self:on_top(c)) then cells[#cells + 1] = c; end end
  for i, kind in ipairs({"column", "net", "power"}) do
    for j, s in ipairs(cells) do if(s.kind == kind) then self:place(s); end end
  end
end

-- What whole plans are compared by, in a fixed order (user, 2026-12-18): first the nets with no way, then the belts.
function Plan:total()
  local sum = 0;
  for i, n in ipairs(self.nets) do sum = sum + routed(n) + (n.path and 0 or C.NO_WAY); end
  return sum;
end

local function snapshot(cells)
  local at = {};
  for i, c in ipairs(cells) do
    if(c.at) then at[c.id] = {x=c.at.x, y=c.at.y, after=c.at.after, before=c.at.before}; end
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
    -- (a cell in line with a sender or a taker stays: moved, the blocks joined end to head would come apart)
    local joined = {};
    if(C.DIRECT_BONUS > 0) then
      for i, n in ipairs(self.nets) do
        local e = ends(n);
        if(e and e.direct) then joined[n.o], joined[n.t] = true, true; end
      end
    end
    local worst = {};
    for i, c in ipairs(list) do
      -- (a column that had burners taken down stays: its ground is what they stood on; a power row where its
      -- water is and its line leads away from the base)
      if(cost[c] > 1 and c.at and not c.over and c.kind ~= "power" and not joined[c]) then worst[#worst + 1] = c; end
    end
    table.sort(worst, function(a, b) if(cost[a] ~= cost[b]) then return cost[a] > cost[b]; end return a.n < b.n; end);
    for i = 1, min(#worst, C.WORST) do
      local s = worst[i];
      local mine, now = {}, 0;
      for j, n in ipairs(self.nets) do
        if(n.o == s or n.t == s) then mine[#mine + 1] = n; now = now + routed(n); end
      end
      local here = {x=s.at.x, y=s.at.y, after=s.at.after, before=s.at.before};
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

-- The blocks fed by one that only passes an item on, while a block that makes it has its end free (pick_sender with
-- `made`): each is put anew by its makers, last of all and alone, and only where every line of it has a way; else it
-- stays. So nothing else of the plan moves, and no line loses its way by it.
function Plan:reseat()
  for i, s in ipairs(self.cells) do
    local mine, able = {}, s.at ~= nil and s.kind == "net" and not s.over;
    for j, n in ipairs(able and self.nets or {}) do
      if(n.o == s or n.t == s) then mine[#mine + 1] = n; able = able and not n.join and not n.tap; end
    end
    local swap, next_nets = {}, {};
    if(able) then
      -- (its heads free while the senders are picked)
      local all, others = self.nets, {};
      for j, n in ipairs(all) do if(n.t ~= s) then others[#others + 1] = n; end end
      self.nets, self.reseating = others, true;
      for j, n in ipairs(mine) do
        local p = n.t == s and has(n.o.shape.takes, n.item) and self:pick_sender(s, n.item) or nil;
        if(p and p.made == 1 and p.late == 0 and p.f >= self:sends(n.o, n.item)) then
          swap[n] = self:net(p.o, s, n.item, n.w);
        end
        next_nets[j] = swap[n] or n;
      end
      self.nets, self.reseating = all, nil;
    end
    if(next(swap)) then
      local here, paths = s.at, {};
      for j, n in ipairs(mine) do paths[j] = n.path; Router.take(self.map, n); end
      self:take(s);
      s.at = nil;
      local best, bc = nil, INF;
      -- (past the first C.TOP spots the first one that does)
      for j, c in ipairs(self:candidates(s, next_nets)) do
        if(j > C.TOP and best) then break; end
        local v, lost = self:try_at(s, c, next_nets);
        if(#lost == 0 and v < bc) then bc, best = v, c; end
      end
      if(best) then
        self:settle(s, best, next_nets);
        for j, n in ipairs(self.nets) do self.nets[j] = swap[n] or n; end
      else
        -- (back as it was, its belts on the very tiles they had)
        s.at = here;
        self:put(s);
        for j, n in ipairs(mine) do n.path = paths[j]; Router.put(self.map, n); end
      end
    end
  end
end

-- The nets the finished plan has no way for, the heaviest first, looked for once more in a window Router.WIDE times as wide
-- (seed 42, 2026-12-26: the way round four coal columns lay past the usual one). Nothing laid moves for them.
function Plan:lay_wide()
  local lost = {};
  for i, n in ipairs(self.nets) do if(not n.path) then lost[#lost + 1] = n; end end
  table.sort(lost, Router.heaviest_first);
  for i, n in ipairs(lost) do
    n.path = Router.route(self.map, n, ends(n), INF, Router.WIDE);
    Router.put(self.map, n);
  end
end

-- The last belt of an end no line goes on from, turned aside where it would run into a laid belt that carries something
-- else (user, 2026-12-26: SiteMap:closed lets a line past the ends of its own two blocks). Only onto an empty tile, which
-- is held as the end's own from then on; with neither side empty it stays. (Not a power row: its tail
-- may carry it on.) c.turned: {{index= (the building), d= (0..3)}}.
function Plan:turn_ends()
  local map = self.map;
  local function goes_on(c, item)
    for i, n in ipairs(self.nets) do
      if(n.o == c and not n.tap and same_port(c.shape, "out", n.item, item)) then return true; end
    end
    return false;
  end
  -- (does net n, laid over tile (x, y), take from an end of c that sends `mine` and faces way d what it does not carry)
  local function takes_foreign(n, c, x, y, d, mine)
    if(not n.path or not overlaps(n, c)) then return false; end
    for i, t in ipairs(n.path.tiles) do
      if(t[1] == x and t[2] == y) then
        if(t[3] == (d + 2) % 4) then return false; end
        for j, item in ipairs(mine) do
          if(item ~= n.item and not same_port(n.o.shape, "out", n.item, item)) then return true; end
        end
        return false;
      end
    end
    return false;
  end
  for i, c in ipairs(self.cells) do
    c.turned = nil;
    for j, item in ipairs(c.at and not c.reserve and not c.bp.power and c.shape.sends or EMPTY) do
      local p = c.shape.ports.out[item];
      local index;
      for k, part in ipairs(p and not goes_on(c, item) and c.shape.parts or EMPTY) do
        if(part.kind == "transport-belt" and not part.kept and part.x0 == p.x and part.y0 == p.y) then index = part.index; break; end
      end
      for k, e in ipairs(c.turned or EMPTY) do if(e.index == index) then index = nil; end end
      if(index) then
        local x, y = c.at.x + p.x, c.at.y + p.y;
        local ax, ay = x + DXY[p.d][1], y + DXY[p.d][2];
        local mine, into = {}, false;
        for k, other in ipairs(c.shape.sends) do if(same_port(c.shape, "out", other, item)) then mine[#mine + 1] = other; end end
        for k, n in ipairs(map.use[key(ax, ay)] or EMPTY) do into = into or takes_foreign(n, c, ax, ay, p.d, mine); end
        for k, side in ipairs(into and {1, 3} or EMPTY) do
          local d = (p.d + side) % 4;
          local bx, by = x + DXY[d][1], y + DXY[d][2];
          local b = key(bx, by);
          if(map:inside(bx, by) and not map.water[b] and not map.blocked[b] and not any_with(map.bld[b], c)
              and not any_with(map.use[b], c) and not any_with(map.prt[b], c)) then
            c.turned = c.turned or {};
            c.turned[#c.turned + 1] = {index=index, d=d};
            SiteMap.add(map.prt, b, {cell=c, item=item, out=true});
            c.own[#c.own + 1], c.prt_keys[#c.prt_keys + 1] = b, b;
            break;
          end
        end
      end
    end
  end
end

-- Each cell's head in line as the plan stands now (a taker placed before its sender, or a sender moved, made it
-- otherwise than at its spot's choosing): the item of a head straight on its sender's end, ALL when every head of
-- one taking more than one is, or none; a copy of a stack after the first keeps ALL. Its `before` likewise.
function Plan:in_line_now()
  for i, c in ipairs(self.cells) do
    if(c.at and c.at.after ~= Floorplan.ALL) then
      local joined, last, before = {}, nil, nil;
      for j, n in ipairs(self.nets) do
        local e = not n.join and not n.tap and ends(n);
        if(e and e.direct and n.t == c) then joined[#joined + 1] = n.item; last = n.item; end
        if(e and e.direct and n.o == c) then before = before and (before .. "|" .. n.item) or n.item; end
      end
      local after = last;
      if(last and #c.shape.takes > 1) then
        local all = true;
        for j, item in ipairs(c.shape.takes) do
          local one = false;
          for m, other in ipairs(joined) do one = one or other == item or same_port(c.shape, "in", other, item); end
          all = all and one;
        end
        if(all) then after = Floorplan.ALL; end
      end
      if(after ~= c.at.after or before ~= c.at.before) then
        -- (its own belts lie by now, on the tiles behind its heads and ahead of its ends: lifted, or they fail its check)
        local mine = {};
        for j, n in ipairs(self.nets) do if(n.o == c or n.t == c) then mine[#mine + 1] = n; end end
        for j, n in ipairs(mine) do Router.take(self.map, n); end
        self:take(c);
        c.at.after, c.at.before = after, before;
        self:put(c);
        for j, n in ipairs(mine) do Router.put(self.map, n); end
      end
    end
  end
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

-- The height of the furnace row: a first placing of the same plan, not routed together nor improved, and the
-- middle one of its furnace blocks (a first block alone may stand far off by its ore).
function Plan:scout()
  local p = Floorplan.new(self.o);
  p.scouting = true;
  local y = p:place_all();
  self.map.bld, self.map.prt, self.map.use, self.map.hist = {}, {}, {}, {};
  return y;
end

-- The ground held for the furnace wall (C.HOLD), found before anything is placed, as a speedrunner picks the ground for
-- his: the free rectangle of `lines` furnace lines side by side and the tallest furnace block deep, with no ore within
-- C.HOLD_ORE tiles of it (the ore belts come through that gap), no water within C.HOLD_WATER (the power rows), no rock,
-- a ring of 2 tiles round it on the map, and of those the one nearest the iron and copper the wall smelts.
-- {x0=, y0=, x1=, y1=} or nil.
function Plan:wall_rect(lines)
  local map, depth = self.map, 0;
  for i, c in ipairs(self.cells) do if(smelts(c)) then depth = max(depth, c.shape.h); end end
  local w = lines * C.HOLD_LINE_W;
  local W, H = map.x1 - map.x0 + 1, map.y1 - map.y0 + 1;
  if(depth == 0 or w + 4 > W or depth + 4 > H) then return nil; end
  local function sums(test)
    local ps = {};
    for j = 1, (W + 1) * (H + 1) do ps[j] = 0; end
    for r = 1, H do
      local row, y = 0, map.y0 + r - 1;
      for c = 1, W do
        if(test(key(map.x0 + c - 1, y))) then row = row + 1; end
        ps[r * (W + 1) + c + 1] = ps[(r - 1) * (W + 1) + c + 1] + row;
      end
    end
    return ps;
  end
  local ore = sums(function(k) return map.ore[k] ~= nil; end);
  local water = sums(function(k) return map.water[k] == true; end);
  local rock = sums(function(k) return map.blocked[k] == true; end);
  -- (tiles of the box in x0..x1, y0..y1 -- the window is cut to the box)
  local function count(ps, x0, y0, x1, y1)
    x0, y0, x1, y1 = max(x0, map.x0) - map.x0, max(y0, map.y0) - map.y0, min(x1, map.x1) - map.x0, min(y1, map.y1) - map.y0;
    if(x0 > x1 or y0 > y1) then return 0; end
    return ps[(y1 + 1) * (W + 1) + x1 + 2] - ps[y0 * (W + 1) + x1 + 2] - ps[(y1 + 1) * (W + 1) + x0 + 1] + ps[y0 * (W + 1) + x0 + 1];
  end
  -- (the iron and copper the wall smelts: the nearest patch of each to the landing)
  local tx, ty, n = 0, 0, 0;
  for i, name in ipairs({"iron-ore", "copper-ore"}) do
    local best, bd;
    for j, p in ipairs(select(2, self:ores())) do
      local d = sqrt((p.cx - self.landing[1]) ^ 2 + (p.cy - self.landing[2]) ^ 2);
      if(p.ore == name and (not bd or d < bd)) then best, bd = p, d; end
    end
    if(best) then tx, ty, n = tx + best.cx, ty + best.cy, n + 1; end
  end
  if(n == 0) then tx, ty = self.landing[1], self.landing[2]; else tx, ty = tx / n, ty / n; end
  -- (the lines run on from the ore towards the landing and the base: the wall stands between, on the base's side of the
  -- ore, and as near the middle of the two as the ground allows)
  local mx, my = (tx + self.landing[1]) / 2, (ty + self.landing[2]) / 2;
  local mo, mw = C.HOLD_ORE, C.HOLD_WATER;
  for pass = 1, 2 do
    local best, best_d;
    for y = map.y0 + 2, map.y1 - depth - 1, 2 do
      for x = map.x0 + 2, map.x1 - w - 1, 2 do
        local x1, y1 = x + w - 1, y + depth - 1;
        local d = sqrt((x + w / 2 - mx) ^ 2 + (y + depth / 2 - my) ^ 2);
        -- (pass 1: not on the far side of the ore from the landing)
        local side = pass == 2 or (y + depth / 2 - ty) * (self.landing[2] - ty) >= 0 or n == 0;
        if(side and (not best_d or d < best_d) and count(rock, x - 1, y - 1, x1 + 1, y1 + 1) == 0
          and count(ore, x - mo, y - mo, x1 + mo, y1 + mo) == 0 and count(water, x - mw, y - mw, x1 + mw, y1 + mw) == 0) then
          best, best_d = {x0=x, y0=y, x1=x1, y1=y1}, d;
        end
      end
    end
    if(best) then return best; end
  end
  return nil;
end
function Plan:set_hold(box)
  self.hold = box;
  self.map.hold = {};
  if(not box) then return; end
  for x = box.x0, box.x1 do
    for y = box.y0, box.y1 do self.map.hold[key(x, y)] = true; end
  end
end
-- The kind of a furnace block for the wall's order: copper, iron (its plates leave) or steel (iron ore, no plate out).
local function has_item(list, item)
  for i, v in ipairs(list) do if(v == item) then return true; end end
  return false;
end
function Plan:slot_kind(c)
  if(has_item(c.shape.takes, "copper-ore")) then return "copper"; end
  if(c.shape.ports.out["iron-plate"]) then return "iron"; end
  if(c.shape.ports.out["steel-plate"] or has_item(c.shape.takes, "iron-ore")) then return "steel"; end
  return "iron";
end
-- The slots of the wall: C.SLOT_ORDER of the kinds the order has blocks of, side by side in the held row, SLOT_GAP between,
-- laid about the middle of the iron and copper patches nearest the landing (the ore comes down on them), inside the held
-- ground. nil: no ground held, lines not south, the blocks wider than the ground. (The planner's wallSlots.)
function Plan:wall_slots()
  if(self.slots ~= nil) then return self.slots or nil; end
  self.slots = false;
  local hold = self.hold;
  if(not C.SLOTS or not hold or self.turns ~= 0) then return nil; end
  local count, width = {}, {};
  for i, c in ipairs(self.cells) do
    if(smelts(c)) then
      local k = self:slot_kind(c);
      count[k] = (count[k] or 0) + 1;
      width[k] = max(width[k] or 0, c.shape.w);
    end
  end
  local left, seq = {}, {};
  for k, n in pairs(count) do left[k] = n; end
  for i, k in ipairs(C.SLOT_ORDER) do
    if((left[k] or 0) > 0) then seq[#seq + 1] = k; left[k] = left[k] - 1; end
  end
  if(#seq == 0) then return nil; end
  local function gap(a, b) return (a == "steel" or b == "steel") and C.SLOT_GAP_STEEL or C.SLOT_GAP; end
  -- (the iron and copper patches nearest the landing: the slots lie about their middle, and the order is turned round
  -- where the iron is the west one, so that no block's ore crosses the slot of the other kind)
  local tx, tw, at = 0, 0, {};
  for i, pair in ipairs({{"iron-ore", "iron"}, {"copper-ore", "copper"}}) do
    local best, bd;
    for j, p in ipairs(select(2, self:ores())) do
      local d = sqrt((p.cx - self.landing[1]) ^ 2 + (p.cy - self.landing[2]) ^ 2);
      if(p.ore == pair[1] and (not bd or d < bd)) then best, bd = p, d; end
    end
    if(best) then at[pair[2]] = best.cx; end
    if(best and count[pair[2]]) then tx, tw = tx + best.cx * count[pair[2]], tw + count[pair[2]]; end
  end
  if(at.iron and at.copper and at.iron < at.copper) then
    for i = 1, floor(#seq / 2) do seq[i], seq[#seq + 1 - i] = seq[#seq + 1 - i], seq[i]; end
  end
  local total = 0;
  for i, k in ipairs(seq) do total = total + width[k] + (i > 1 and gap(seq[i - 1], k) or 0); end
  if(total > hold.x1 - hold.x0 + 1) then return nil; end
  tx = tw > 0 and tx / tw or (hold.x0 + hold.x1) / 2;
  local x = max(hold.x0, min(hold.x1 - total + 1, round(tx - total / 2)));
  local slots = {};
  for i, k in ipairs(seq) do
    if(i > 1) then x = x + gap(seq[i - 1], k); end
    slots[#slots + 1] = {kind=k, x=x};
    x = x + width[k];
  end
  self.slots = slots;
  return slots;
end
-- The slot x for block s on row y: the free one of its kind whose head is nearest the end of its drill pair (straight in).
function Plan:wall_slot(s, ins, y)
  local slots = self:wall_slots();
  if(not slots) then return nil; end
  local kind = self:slot_kind(s);
  local free = {};
  for i, t in ipairs(slots) do
    if(t.kind == kind) then
      local taken = false;
      for j, m in ipairs(self.cells) do
        if(m ~= s and m.at and m.at.y == y and m.at.x == t.x and smelts(m)) then taken = true; break; end
      end
      if(not taken) then free[#free + 1] = t; end
    end
  end
  if(#free == 0) then return nil; end
  for i, n in ipairs(ins) do
    local e = n.t == s and is_ore(n.item) and n.o.at and n.o.shape.ports.out[n.item];
    local hd = s.shape.ports["in"][n.item];
    if(e and hd) then
      local at, best = n.o.at.x + e.x, free[1];
      for j, t in ipairs(free) do
        if(abs(t.x + hd.x + 2.5 - at) < abs(best.x + hd.x + 2.5 - at)) then best = t; end
      end
      return best.x;
    end
  end
  return free[1].x;
end
function Plan:level()
  local ys = {};
  for i, c in ipairs(self.cells) do if(c.at and smelts(c)) then ys[#ys + 1] = c.at.y; end end
  table.sort(ys);
  return ys[floor(#ys / 2) + 1];
end

function Plan:place_all()
  if(C.ROW and not self.scouting and self.turns == 0) then
    -- (a map planned on before holds nothing: the rectangle is looked for first, the wall stands in it, else as before)
    self:set_hold(nil);
    local rect;
    if(C.HOLD) then
      for lines = C.HOLD_LINES, C.HOLD_MIN, -1 do
        rect = self:wall_rect(lines);
        if(rect) then break; end
      end
    end
    if(rect) then self.row_y = rect.y0; self:set_hold(rect); else self.row_y = self:scout(); end
  end
  self.slots = nil;
  local groups = {burner={}, column={}, power={}, net={}, attached={}};
  -- (labs are placed in the order of the cells, among the nets: their ground is not left to what comes later)
  for i, c in ipairs(self.cells) do
    if(c.kind and not self:on_top(c)) then table.insert(groups[c.kind == "lab" and "net" or c.kind], c); end
  end
  -- (one cell standing against burner buildings put beside each host as it is
  -- placed, so the next host leaves it room)
  local function attach_to(host)
    for i, c in ipairs(groups.attached) do
      if(not c.at and self:attach(c, host)) then return; end
    end
  end
  local function column_placed(s)
    -- (what a column alone feeds, fed_by, is placed with it: the ground after
    -- its end is not left to the columns and power rows placed next)
    if(s.at) then
      local t = self:next_taker(s);
      if(t and t.bp.fed_by == s.name) then self:place(t); end
    end
  end
  local later, feeders = {}, {};
  for g, kind in ipairs({"burner", "column", "power", "net"}) do
    -- (the column that feeds the boilers is placed from the head it feeds, so after the power rows, and the
    -- columns that follow it after it, as they are built)
    if(kind == "net") then
      for i, s in ipairs(feeders) do self:place(s); column_placed(s); end
    end
    for i, s in ipairs(groups[kind]) do
      local wait = #(s.shape.takes) > 0 and s.kind ~= "power";
      for j, item in ipairs(s.shape.takes) do
        if(item ~= "coal" and self:pick_sender(s, item)) then wait = false; end
      end
      -- (a taker with nothing placed yet to feed it waits for the rest: its sender comes in a later stage)
      if(s.at) then
      elseif(kind == "column" and (#feeders > 0 or self:feeds_power(s))) then feeders[#feeders + 1] = s;
      elseif(wait) then later[#later + 1] = s; else self:place(s); end
      if(kind == "burner" and s.at) then attach_to(s); end
      if(kind == "column") then column_placed(s); end
    end
  end
  for i, s in ipairs(later) do if(not s.at) then self:place(s); end end
  -- (a stack with no room as one block: its copies each on a spot of its own)
  local loose = {};
  for i, s in ipairs(self.cells) do if(s.ids and not s.at and not self:on_top(s)) then loose[#loose + 1] = s; end end
  for i, s in ipairs(loose) do
    self:unstack(s);
    for k, p in ipairs(s.parts) do self:place(p); end
  end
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
  self:chain_coal();
  if(self.scouting) then return self:level(); end
  local rounds = self:route_all();
  local imp = self:improve();
  if(self:total() > imp.best_cost) then
    for i, c in ipairs(self.cells) do c.at = imp.best_at[c.id]; end
    self:relay();
  end
  if(C.BUS) then self:lay_bus(); end
  self:reseat();
  self:lay_wide(); -- (the older belts first: a late block is not to take their way)
  self:place_on_top();
  self:lay_wide();
  self:unstack();
  self:in_line_now();
  self:turn_ends();
  local placed, failed = 0, 0;
  for i, n in ipairs(self.nets) do if(not n.path) then failed = failed + 1; end end
  for i, c in ipairs(self.cells) do if(c.at) then placed = placed + 1; end end
  return {rounds=rounds, moves=imp.moves, nets=#self.nets, no_way=failed, placed=placed, cells=#self.cells, cost=self:total()};
end

return Floorplan;
