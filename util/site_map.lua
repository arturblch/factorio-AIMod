--[[
  SiteMap: the ground as a grid of tiles, for placing blueprints and routing
  belts without asking the surface each time (util/floorplan.lua,
  util/router.lua; the planner's chip.js keeps the same in `occ`, BLD, PRT, USE).

  A tile key is SiteMap.key(x, y). Layers:
   - water[k], ore[k] (the resource's name), blocked[k] (a cliff, a building of
     ours standing, ground held for something else: closed to everything);
   - hold[k]: ground kept for the furnace wall (Plan:wall_rect): closed to every cell and
     belt but a furnace block's and the belts that join one (net.wall);
   - bld[k]: the cells (planned blueprints, {id=, from=, till=}) on the tile;
   - prt[k]: {cell=, item=, out=} the tile ahead of a cell's open end (out) or
     behind its head, where its line runs; nothing else goes there;
   - use[k]: the nets (belts) laid over the tile, hist[k]: how often the tile
     was fought over (PathFinder);
   - ends[k]: an end of a pair of pipes stands here, or the pair passes below: 0 one that runs north-south, 1 east-west, true
     both. No other pair along the same line goes over it (rule connect_pipes; the plan has none).
  A cell or net stands from stage `from` until stage `till` (not including it);
  two only collide when they stand at the same time (SiteMap.overlaps).
  Not stored in `storage`: made anew from the surface when needed.
]]
SiteMap = {};
SiteMap.__index = SiteMap;

local floor, ceil = math.floor, math.ceil;
local EMPTY = {};

function SiteMap.key(x, y)
  return (x + 8192) * 16384 + (y + 8192);
end
local key = SiteMap.key;

function SiteMap.unkey(k)
  return floor(k / 16384) - 8192, k % 16384 - 8192;
end

function SiteMap.overlaps(a, b)
  return a.from < b.till and b.from < a.till;
end
local overlaps = SiteMap.overlaps;

-- An empty map of the box {x0=, y0=, x1=, y1=} (tiles, both ends in it).
function SiteMap.new(box)
  return setmetatable({x0=box.x0, y0=box.y0, x1=box.x1, y1=box.y1,
    water={}, ore={}, blocked={}, hold={}, ends={}, bld={}, prt={}, use={}, hist={}}, SiteMap);
end

function SiteMap:inside(x, y)
  return x >= self.x0 and x <= self.x1 and y >= self.y0 and y <= self.y1;
end

function SiteMap:water_at(x, y)
  return not self:inside(x, y) or self.water[key(x, y)] == true;
end

-- Adds `e` to the list at layer[k] / takes it out.
function SiteMap.add(layer, k, e)
  local list = layer[k];
  if(not list) then list = {}; layer[k] = list; end
  list[#list + 1] = e;
end
function SiteMap.remove(layer, k, test)
  local list = layer[k];
  if(not list) then return; end
  local kept = {};
  for i, e in ipairs(list) do
    if(not test(e)) then kept[#kept + 1] = e; end
  end
  layer[k] = #kept > 0 and kept or nil;
end

-- The tiles under a bounding box closed to everything.
function SiteMap:block(box)
  local lt, rb = box.left_top, box.right_bottom;
  for x = floor(lt.x + 0.01), ceil(rb.x - 0.01) - 1 do
    for y = floor(lt.y + 0.01), ceil(rb.y - 0.01) - 1 do
      self.blocked[key(x, y)] = true;
    end
  end
end

-- Whether tile (x, y) is closed to net `n`: off the map, water, blocked, a
-- building of a cell standing with it, the tile ahead of another cell's end or
-- behind its head.
function SiteMap:closed(n, x, y)
  return not self:inside(x, y) or self:shut_at(n, key(x, y));
end
-- The same of a tile of the map by its key.
function SiteMap:shut_at(n, k)
  if(self.water[k] or self.blocked[k]) then return true; end
  if(self.hold[k] and not n.wall) then return true; end
  if(n.shut and n.shut[k]) then return true; end -- (Plan:keep_heads)
  local bld, prt = self.bld[k], self.prt[k];
  for i = 1, bld and #bld or 0 do
    if(overlaps(bld[i], n)) then return true; end
  end
  for i = 1, prt and #prt or 0 do
    local cell = prt[i].cell;
    if(cell ~= n.o and cell ~= n.t and overlaps(cell, n)) then return true; end
  end
  return false;
end

-- How many other nets standing with `n` are laid over tile k.
function SiteMap:others(n, k)
  local c = 0;
  for i, m in ipairs(self.use[k] or EMPTY) do
    if(m ~= n and overlaps(m, n)) then c = c + 1; end
  end
  return c;
end

-- Whether another net's underground pair has an end on tile k.
function SiteMap:ug_end(n, k)
  for i, m in ipairs(self.use[k] or EMPTY) do
    if(m ~= n and overlaps(m, n) and m.path and m.path.ug_at[k]) then return true; end
  end
  return false;
end

local function water_names()
  local names = {};
  for name, tile in pairs(prototypes.tile) do
    if(tile.collision_mask.layers["water_tile"]) then names[#names + 1] = name; end
  end
  names[#names + 1] = "out-of-map";
  return names;
end

--[[
  The map of `box` from what stands on `surface`: water (and the edge of the
  world), ore, cliffs and every building of `force` (blocked). `skip(entity)`
  (optional) leaves one of ours out.
]]
function SiteMap.scan(surface, force, box, skip)
  local map = SiteMap.new(box);
  local area = {{box.x0, box.y0}, {box.x1 + 1, box.y1 + 1}};
  for i, tile in pairs(surface.find_tiles_filtered{area=area, name=water_names()}) do
    map.water[key(tile.position.x, tile.position.y)] = true;
  end
  for i, entity in pairs(surface.find_entities_filtered{area=area, type="resource"}) do
    map.ore[key(floor(entity.position.x), floor(entity.position.y))] = entity.name;
  end
  for i, entity in pairs(surface.find_entities_filtered{area=area, type="cliff"}) do
    map:block(entity.bounding_box);
  end
  for i, entity in pairs(surface.find_entities_filtered{area=area, force=force}) do
    if(entity.type ~= "character" and entity.type ~= "entity-ghost" and not (skip and skip(entity))) then
      map:block(entity.bounding_box);
    end
  end
  return map;
end

return SiteMap;
