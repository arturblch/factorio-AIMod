require 'util/blueprint_string'

--[[
  BlueprintPlan: shows a blueprint where it is going to stand, so a player can
  see what the bot is about to build. BuildBlueprintTask shows it once it has
  picked the spot and takes it away when the blueprint stands or the spot is
  given up; /aimod-plan shows one for a minute (control.lua).

  The buildings are the game's own entity ghosts, as a player with a
  blueprint in hand would lay them (a ghost takes no part in building: the
  bot's building over one removes it). On the ground beside them: the ore
  tiles the drills need, in the ore's map colour, and the blueprint's name.
  Nothing else on the map changes.
]]
BlueprintPlan = {};

local TEXT_COLOR = {r=0.3, g=0.8, b=1, a=0.9};
local ORE_ALPHA = 0.35;

-- The ore's map colour, translucent. map_color comes in 0..255, and a colour
-- with any part above 1 is read that way whole, alpha too: scale it down.
local function ore_color(resource)
  local prototype = prototypes.entity[resource or ""];
  local color = prototype and prototype.map_color or {r=128, g=128, b=128};
  local scale = (color.r > 1 or color.g > 1 or color.b > 1) and 255 or 1;
  local r, g, b = color.r / scale, color.g / scale, color.b / scale;
  if(r + g + b < 0.3) then
    r, g, b = 0.25, 0.25, 0.25; -- coal is black on the map, lighter here or it can't be seen
  end
  return {r=r, g=g, b=b, a=ORE_ALPHA};
end

-- Shows `blueprint` with its tile (0, 0) at `location` on `surface` for `force`
-- (default: the player force). Returns the ghosts and rendering objects, for
-- BlueprintPlan.clear; `time_to_live` (ticks, optional) removes them by
-- itself. A building whose spot a ghost can't take (one of ours stands
-- there) gets none, nor does one of `skip` ({building index = true}).
function BlueprintPlan.draw(blueprint, location, surface, time_to_live, force, skip)
  local corner = {x=math.floor(location.x), y=math.floor(location.y)};
  local objects = {};
  local function add(object) objects[#objects + 1] = object; end
  local common = {surface=surface, time_to_live=time_to_live};
  local function with(fields)
    for k, v in pairs(common) do fields[k] = v; end
    return fields;
  end

  local x0, y0, x1 = math.huge, math.huge, -math.huge;
  for i, tile in ipairs(blueprint.geometry) do
    local x, y = corner.x + tile.position.x, corner.y + tile.position.y;
    x0, y0, x1 = math.min(x0, x), math.min(y0, y), math.max(x1, x + 1);
    if(tile.resource) then
      add(rendering.draw_rectangle(with{color=ore_color(tile.resource), filled=true, draw_on_ground=true,
        left_top={x, y}, right_bottom={x + 1, y + 1}}));
    end
  end
  for i, building in ipairs(blueprint.buildings) do
    local ghost = not (skip and skip[i]) and surface.create_entity{name="entity-ghost", inner_name=building.type, force=force or "player",
      position={x=corner.x + building.position.x, y=corner.y + building.position.y},
      direction=building.direction or defines.direction.north};
    if(ghost) then
      if(time_to_live) then ghost.time_to_live = time_to_live; end
      add(ghost);
    end
  end
  add(rendering.draw_text(with{text=blueprint.name, color=TEXT_COLOR, target={x=(x0 + x1) / 2, y=y0 - 0.8},
    alignment="center", scale=1.2}));
  return objects;
end

function BlueprintPlan.clear(objects)
  for i, object in ipairs(objects or {}) do
    if(object.valid) then
      object.destroy();
    end
  end
end

return BlueprintPlan;
