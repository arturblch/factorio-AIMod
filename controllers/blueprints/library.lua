require 'blueprint'
require 'util/blueprint_string'

--[[
  BlueprintLibrary: every blueprint the bot knows how to build, made from the
  blueprints listed in blueprints/library.lua (util/blueprint_string.lua) while
  control.lua loads; a build order (blueprints/orders.lua) names them. A listed
  blueprint whose string can't be read is left out, with a line in the game's
  log.
]]
BlueprintLibrary = {};

local LIBRARY = require 'blueprints/library';

local listed = {};  -- every blueprint in the list, in order
local by_name = {};
local variants = {}; -- name -> every layout of an entry with several (blueprint = {a, b})
local checks = {};  -- name -> {errors=, warnings=, flows=} from BlueprintString.parse

-- An entry with `shared` (an ore) stands against the burner buildings of
-- another blueprint mining that ore (RedScienceAtColumn at an IronColumn4's
-- furnaces): those of its own are that one's, so they are neither built,
-- counted nor supplied by it. They stand last in its string and leave
-- `buildings` for `shared_buildings` ({type=, position=}); their tiles stay in
-- the geometry, where BuildBlueprintTask:findAtColumn wants them to be ours.
local function share(data, ore)
  data.shared = ore;
  data.shared_buildings = {};
  local first;
  for i, building in ipairs(data.buildings) do
    if(prototypes.entity[building.type].burner_prototype) then
      first = first or i;
      data.shared_buildings[#data.shared_buildings + 1] = {type=building.type, position=building.position};
    elseif(first) then
      return "the shared buildings must come last";
    end
  end
  if(not first) then
    return "nothing to share";
  end
  for i = #data.buildings, first, -1 do
    table.remove(data.buildings, i);
  end
  for i, list in ipairs({"inputs", "outputs"}) do
    local kept = {};
    for j, entry in ipairs(data[list] or {}) do
      if(entry.building < first) then kept[#kept + 1] = entry; end
    end
    data[list] = data[list] and kept;
  end
  return nil;
end

for i, entry in ipairs(LIBRARY.entries) do
  local layouts = type(entry.blueprint) == "table" and entry.blueprint or {entry.blueprint};
  for k, layout in ipairs(layouts) do
    local data, problem, check = BlueprintString.parse{
      name=entry.name,
      blueprint=LIBRARY.blueprints[layout] or layout,
      resource=entry.resource,
      product=entry.product,
      partial=entry.partial,
      sends=entry.sends,
      takes=entry.takes,
      shared=entry.shared,
    };
    if(data and entry.shared and #check.errors == 0) then
      local wrong = share(data, entry.shared);
      if(wrong) then check.errors[#check.errors + 1] = wrong; end
    end
    if(data and #check.errors == 0) then
      local blueprint = Blueprint:new(data);
      if(k == 1) then
        listed[#listed + 1] = blueprint;
        by_name[entry.name] = blueprint;
        checks[entry.name] = check;
      end
      variants[entry.name] = variants[entry.name] or {};
      table.insert(variants[entry.name], blueprint);
    else
      log("AIMod: blueprint " .. tostring(entry.name) .. " (" .. tostring(layout) .. ") left out of the library: " ..
        (problem or table.concat(check.errors, "; ")));
    end
  end
end

-- the blueprints code and tests refer to by name
BurnerToFurnaceBlueprint = by_name.BurnerToFurnace;
BurnerToFurnaceCopperBlueprint = by_name.BurnerToFurnaceCopper;
BurnerToBurnerBlueprint = by_name.BurnerToBurner;

function BlueprintLibrary.get(name)
  return by_name[name];
end

-- Every layout of the blueprint `name` (one but for an entry with several).
function BlueprintLibrary.variants(name)
  return variants[name] or {};
end

-- Every blueprint of the library, in its order.
function BlueprintLibrary.listed()
  return listed;
end

-- The checks of a listed blueprint: {errors=, warnings=, flows=}.
function BlueprintLibrary.checks(name)
  return checks[name];
end
