require 'util/recipes'

--[[
  Estimate: how long work the bot does by itself takes, in seconds of game
  time, worked out from the game's data (recipes, technologies) and not
  measured. Only the work with a known length: hand-crafting and research.
  What waits on ore, walking or smelting is not in it. Not used anywhere yet but
  to tell a stage's expected end (StageTask.expected_end).
]]
Estimate = {};

local MAX_DEPTH = 8;

-- Seconds of hand-crafting `qty` x `recipe_name` with its intermediates (raw
-- items cost nothing here: they are got, not made); the inventory is not
-- looked at, so it is the whole cost.
function Estimate.craft(force, recipe_name, qty, depth)
  depth = depth or 0;
  local recipe = force.recipes[recipe_name];
  if(not recipe or depth > MAX_DEPTH) then
    return 0;
  end
  local speed = 1 + force.manual_crafting_speed_modifier;
  local made = Recipes.product_amount(recipe, recipe_name);
  local crafts = math.ceil(qty / (made > 0 and made or 1));
  local seconds = crafts * recipe.energy / speed;
  for i, ingredient in pairs(recipe.ingredients) do
    if(ingredient.type == "item") then
      local sub = Recipes.handcraft_recipe_for(force, ingredient.name);
      if(sub and sub.name ~= recipe_name) then
        seconds = seconds + Estimate.craft(force, sub.name, crafts * ingredient.amount, depth + 1);
      end
    end
  end
  return seconds;
end

-- Seconds of hand-crafting the buildings of `blueprint`.
function Estimate.build(force, blueprint)
  local seconds = 0;
  for i, building in ipairs(blueprint.buildings) do
    seconds = seconds + Estimate.craft(force, building.type, 1);
  end
  return seconds;
end

-- Seconds `labs` labs take for the units of `techs` (names, those not researched
-- and with units to research; one lab at least).
function Estimate.research(force, techs, labs)
  local seconds = 0;
  for i, name in ipairs(techs) do
    local tech = force.technologies[name];
    if(tech and not tech.researched and #tech.research_unit_ingredients > 0) then
      seconds = seconds + tech.research_unit_count * tech.research_unit_energy / 60;
    end
  end
  return seconds / (math.max(labs, 1) * (1 + force.laboratory_speed_modifier));
end

return Estimate;
