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
local checks = {};  -- name -> {errors=, warnings=, flows=} from BlueprintString.parse
for i, entry in ipairs(LIBRARY.entries) do
  local data, problem, check = BlueprintString.parse{
    name=entry.name,
    blueprint=LIBRARY.blueprints[entry.blueprint] or entry.blueprint,
    resource=entry.resource,
    product=entry.product,
    partial=entry.partial,
    sends=entry.sends,
    takes=entry.takes,
  };
  if(data and #check.errors == 0) then
    local blueprint = Blueprint:new(data);
    listed[#listed + 1] = blueprint;
    by_name[entry.name] = blueprint;
    checks[entry.name] = check;
  else
    log("AIMod: blueprint " .. tostring(entry.name) .. " left out of the library: " ..
      (problem or table.concat(check.errors, "; ")));
  end
end

-- the blueprints code and tests refer to by name
BurnerToFurnaceBlueprint = by_name.BurnerToFurnace;
BurnerToFurnaceCopperBlueprint = by_name.BurnerToFurnaceCopper;
BurnerToBurnerBlueprint = by_name.BurnerToBurner;

function BlueprintLibrary.get(name)
  return by_name[name];
end

-- Every blueprint of the library, in its order.
function BlueprintLibrary.listed()
  return listed;
end

-- The checks of a listed blueprint: {errors=, warnings=, flows=}.
function BlueprintLibrary.checks(name)
  return checks[name];
end
