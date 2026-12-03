--[[
  BeltPath: where a belt line goes between two buildings, a pure search on the
  tile grid (nothing is placed here).

  A belt line starts on the tile an entity drops its product on (a mining
  drill's or an inserter's `drop_position`) and ends on the tile another
  entity picks from (an inserter's `pickup_position`); see BeltPath.ends. It
  goes round whatever stands in the way. Trees and rocks don't count: ClearAreaTask
  takes them away before a belt is placed. The path is the shortest one by the
  number of tiles; among those the order of directions below decides, so the
  same game gives the same line.
]]
BeltPath = {};

-- How far beyond the two ends the line may go, and the tiles looked at before
-- giving up: first near, then, with no way there (a long way round the rows of
-- buildings between a drill column and its furnaces), wide.
local SEARCHES = {{margin=12, visited=6000}, {margin=48, visited=40000}};

local function directions()
  return {
    {dx=0, dy=-1, direction=defines.direction.north},
    {dx=1, dy=0, direction=defines.direction.east},
    {dx=0, dy=1, direction=defines.direction.south},
    {dx=-1, dy=0, direction=defines.direction.west},
  };
end

-- The tile {x, y} (its corner, whole numbers) that holds `position`.
function BeltPath.tile_of(position)
  return {x=math.floor(position.x), y=math.floor(position.y)};
end

-- Whether a belt can go on tile `tile`: free, or with only trees or rocks on it.
local function passable(surface, tile, force)
  local center = {x=tile.x + 0.5, y=tile.y + 0.5};
  if(surface.can_place_entity{name="transport-belt", position=center, direction=defines.direction.north, force=force}) then
    return true;
  end
  if(surface.get_tile(tile.x, tile.y).collides_with("water_tile")) then
    return false;
  end
  local blocking = surface.find_entities_filtered{area={{tile.x + 0.1, tile.y + 0.1}, {tile.x + 0.9, tile.y + 0.9}}};
  if(#blocking == 0) then
    return false; -- blocked by something that is not an entity (a cliff, the edge of the map)
  end
  for i, entity in ipairs(blocking) do
    if(entity.type ~= "tree" and entity.type ~= "simple-entity") then
      return false;
    end
  end
  return true;
end

local function search(surface, start, goal, force, limits)
  local x0 = math.min(start.x, goal.x) - limits.margin;
  local x1 = math.max(start.x, goal.x) + limits.margin;
  local y0 = math.min(start.y, goal.y) - limits.margin;
  local y1 = math.max(start.y, goal.y) + limits.margin;
  local function key(tile) return tile.x .. "," .. tile.y; end
  if(not passable(surface, start, force) or not passable(surface, goal, force)) then
    return nil;
  end
  local came = {[key(start)] = false};
  local queue, head, visited = {start}, 1, 0;
  local dirs = directions();
  local found = false;
  while(head <= #queue and not found and visited < limits.visited) do
    local tile = queue[head];
    head = head + 1;
    visited = visited + 1;
    if(tile.x == goal.x and tile.y == goal.y) then
      found = true;
    else
      for i, step in ipairs(dirs) do
        local next_tile = {x=tile.x + step.dx, y=tile.y + step.dy};
        local k = key(next_tile);
        if(came[k] == nil and next_tile.x >= x0 and next_tile.x <= x1 and next_tile.y >= y0 and next_tile.y <= y1
            and passable(surface, next_tile, force)) then
          came[k] = {tile=tile, direction=step.direction};
          queue[#queue + 1] = next_tile;
        end
      end
    end
  end
  if(not found) then
    return nil;
  end
  -- back from the goal: each tile faces the way the next one was reached by
  local reversed, tile = {}, goal;
  while(came[key(tile)]) do
    local from = came[key(tile)];
    reversed[#reversed + 1] = {tile=from.tile, direction=from.direction};
    tile = from.tile;
  end
  local path = {};
  for i = #reversed, 1, -1 do
    path[#path + 1] = {position={x=reversed[i].tile.x + 0.5, y=reversed[i].tile.y + 0.5}, direction=reversed[i].direction};
  end
  local last_direction = #path > 0 and path[#path].direction or defines.direction.east;
  path[#path + 1] = {position={x=goal.x + 0.5, y=goal.y + 0.5}, direction=last_direction};
  return path;
end

--[[
  The belts from tile `start` to tile `goal` ({x=, y=} corners), both included:
  {{position={x=, y=} (centre), direction=}, ...}, each facing the next, the last
  one as the one before it. Nil when there is no way. `force` is the force the
  belts will be of (default "player").
]]
function BeltPath.find(surface, start, goal, force)
  local path;
  for i, limits in ipairs(SEARCHES) do
    path = path or search(surface, start, goal, force or "player", limits);
  end
  return path;
end

--[[
  The tiles a belt line between two entities starts and ends on: where `source`
  drops (a mining drill or an inserter), where `target` picks from (an
  inserter). Nil, with the reason as the second value, when an entity has no
  such position.
]]
function BeltPath.ends(source, target)
  if(not (source.valid and (source.type == "mining-drill" or source.type == "inserter"))) then
    return nil, "the source drops nowhere";
  end
  if(not (target.valid and target.type == "inserter")) then
    return nil, "the target picks from nowhere";
  end
  return BeltPath.tile_of(source.drop_position), BeltPath.tile_of(target.pickup_position);
end

return BeltPath;
