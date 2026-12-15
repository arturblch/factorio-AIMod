require 'util/recipes'

--[[
  Ratios: how many of one building keep another busy, worked out from the
  game's prototypes and not written down by hand, so that a version bump that
  changes a number changes them too. A layout is cut by them: a drill column
  as long as the furnaces it feeds take, a power row as long as its pump
  carries. CLAUDE.md ("Ratios") has the table, tests/unit/ratios_test.lua pins
  the 2.1 numbers. Rates are per second at full work, normal quality, no
  modules and no research bonus (mining productivity is not counted).
]]
Ratios = {};

-- Items one tile of belt holds: 4 a lane, two lanes. The engine's, in no prototype.
local ITEMS_PER_BELT_TILE = 8;

local function entity(name)
  return assert(prototypes.entity[name], "no entity " .. name);
end

-- Items a second a boiler (or any burner) of `name` burns at full work.
function Ratios.burns(name, fuel)
  return entity(name).get_max_energy_usage() * 60 / prototypes.item[fuel].fuel_value;
end

local function recipe(name)
  return assert(prototypes.recipe[name], "no recipe " .. name);
end

-- Items per second one drill mines of a resource.
function Ratios.drill(drill_name, resource_name)
  local mineable = entity(resource_name).mineable_properties;
  local amount = 0;
  for i, product in pairs(mineable.products or {}) do
    if(product.type == "item") then
      amount = amount + (product.amount or ((product.amount_min or 0) + (product.amount_max or 0)) / 2)
        * (product.probability or 1);
    end
  end
  return entity(drill_name).mining_speed / mineable.mining_time * amount;
end

-- Items per second a full belt carries, both lanes; a lane is half.
function Ratios.belt(belt_name)
  return entity(belt_name).belt_speed * 60 * ITEMS_PER_BELT_TILE;
end

-- Crafts per second one machine (or furnace) works through of a recipe.
local function crafts(machine_name, recipe_name)
  return entity(machine_name).get_crafting_speed() / recipe(recipe_name).energy;
end

Ratios.crafts = crafts;

-- Items of `item` per second one machine makes with a recipe.
function Ratios.makes(machine_name, recipe_name, item)
  return crafts(machine_name, recipe_name) * Recipes.product_amount(recipe(recipe_name), item);
end

-- Items of `item` per second one machine takes with a recipe.
function Ratios.uses(machine_name, recipe_name, item)
  for i, ingredient in pairs(recipe(recipe_name).ingredients) do
    if(ingredient.name == item) then
      return crafts(machine_name, recipe_name) * ingredient.amount;
    end
  end
  return 0;
end

