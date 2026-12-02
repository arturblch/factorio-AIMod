require 'production_block'
require 'util/blueprint'

--[[
  ProductionBlockLibrary: every production block the bot knows how to build, made from the
  blueprints listed in blueprints/library.lua (util/blueprint.lua) while
  control.lua loads; a build order (blueprints/orders.lua) names them. A listed
  production block whose blueprint can't be read is left out, with a line in the game's
  log.
]]
ProductionBlockLibrary = {};

local LIBRARY = require 'blueprints/library';

local listed = {};  -- every production block in the list, in order
local by_name = {};
local checks = {};  -- name -> {errors=, warnings=, flows=} from Blueprint.parse
for i, entry in ipairs(LIBRARY.entries) do
  local data, problem, check = Blueprint.parse{
    name=entry.name,
    blueprint=LIBRARY.blueprints[entry.blueprint] or entry.blueprint,
    resource=entry.resource,
    product=entry.product,
  };
  if(data and #check.errors == 0) then
    local production_block = ProductionBlock:new(data);
    listed[#listed + 1] = production_block;
    by_name[entry.name] = production_block;
    checks[entry.name] = check;
  else
    log("AIMod: production block " .. tostring(entry.name) .. " left out of the library: " ..
      (problem or table.concat(check.errors, "; ")));
  end
end

-- the production blocks code and tests refer to by name
BurnerToFurnaceBlock = by_name.BurnerToFurnace;
BurnerToFurnaceCopperBlock = by_name.BurnerToFurnaceCopper;
BurnerToBurnerBlock = by_name.BurnerToBurner;

function ProductionBlockLibrary.get(name)
  return by_name[name];
end

-- Every production block of the library, in its order.
function ProductionBlockLibrary.listed()
  return listed;
end

-- The checks of a listed production block: {errors=, warnings=, flows=}.
function ProductionBlockLibrary.checks(name)
  return checks[name];
end
