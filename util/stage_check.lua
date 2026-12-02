require 'util/recipes'
require 'controllers/production_blocks/library'
require 'controllers/managers/resource_manager'
require 'controllers/tasks/build_order_task'

--[[
  StageCheck: whether the mod has what a stage takes - the way to one of the
  solver's milestones (blueprints/milestones.lua, stages.lua) - before a build
  order is made for it. The solver plans with blocks the mod may not have, a
  shared storage and no hand work; this says, from the game's prototypes and
  the production block library, where every item of the stage would really come from and
  what is left to the bot's hands.

  An item's source, the first that applies:
   - "block": a production block holds it in an output
   - "machine": a production block has a machine making it (the bot carries it the
     ingredients)
   - "craft": the bot hand-crafts it
   - "mine": the bot mines it by hand
   - "smelt": the bot smelts it by hand from ore it mines
   - "missing": the mod can't get it
  Not counted: what the buildings of the stage's production blocks cost, and the walking
  and carrying (the mod moves nothing between production blocks by itself).
]]
StageCheck = {};

StageCheck.MILESTONES = require 'blueprints/milestones';
StageCheck.BLOCKS = require 'blueprints/plan_blocks';
local HAVE = require 'blueprints/stages';

-- The stages, one a milestone, in the solver's order.
StageCheck.STAGES = {};
for i, milestone in ipairs(StageCheck.MILESTONES) do
  local have = HAVE[milestone.tech] or {};
  StageCheck.STAGES[i] = {name=milestone.tech, research=milestone.research, order=have.order, extra=have.extra,
    short=have.short, minute=milestone.minute, need=milestone.need, blocks=milestone.blocks};
end

-- The keys of a milestone's `need`, in the order they are told.
StageCheck.KEYS = {"iron", "copper", "coal", "stone", "furnaces", "labs", "red", "green", "power"};
local DRILLS = {["iron-ore"]="iron", ["copper-ore"]="copper", coal="coal", stone="stone"};
local PACK_MACHINES = {["automation-science-pack"]="red", ["logistic-science-pack"]="green"};

-- The buildings of the blueprints of plan `name` built on the way to
-- `milestone`, counted as the milestones' `need`: {key = count}, power in kW.
-- Every lab of its blueprints counts, though a science blueprint built on a lab
-- of ours leaves its own out.
function StageCheck.counts(name, milestone)
  local counts = {};
  for i, key in ipairs(StageCheck.KEYS) do counts[key] = 0; end
  local function add(key, count)
    counts[key] = counts[key] + count;
  end
  for i, production_block_name in ipairs(BuildOrderTask.queue(name, milestone)) do
    local production_block = ProductionBlockLibrary.get(production_block_name);
    for j, building in ipairs(production_block.buildings) do
      local prototype = prototypes.entity[building.type];
      if(building.type == "burner-mining-drill") then
        add(DRILLS[building.resource or production_block.resource], 1);
      elseif(building.type == "stone-furnace") then
        add("furnaces", 1);
      elseif(prototype.type == "lab") then
        add("labs", 1);
      elseif(building.recipe and PACK_MACHINES[building.recipe]) then
        add(PACK_MACHINES[building.recipe], 1);
      elseif(prototype.type == "generator") then
        add("power", prototype.get_max_power_output() * 60 / 1000);
      end
    end
  end
  return counts;
end

local MAX_DEPTH = 20;

-- `goals` and their prerequisites not in `seen` (updated), prerequisites first.
local function technologies(goals, seen)
  local result = {};
  local function visit(name)
    if(seen[name]) then return; end
    seen[name] = true;
    local names = {};
    for prerequisite in pairs(prototypes.technology[name].prerequisites) do names[#names + 1] = prerequisite; end
    table.sort(names);
    for i, prerequisite in ipairs(names) do visit(prerequisite); end
    result[#result + 1] = name;
  end
  for i, goal in ipairs(goals) do visit(goal); end
  return result;
end

local function sorted_keys(t)
  local keys = {};
  for key in pairs(t) do keys[#keys + 1] = key; end
  table.sort(keys);
  return keys;
end

-- The recipe of `unlocked` ({name = true}) making `item`: the one of its
-- name, else the first by name, barrels aside; or nil.
local function recipe_for(item, unlocked)
  local named = prototypes.recipe[item];
  if(named and unlocked[item] and Recipes.product_amount(named, item) > 0) then
    return named;
  end
  for i, name in ipairs(sorted_keys(unlocked)) do
    local recipe = prototypes.recipe[name];
    if(not name:find("barrel") and Recipes.product_amount(recipe, item) > 0) then
      return recipe;
    end
  end
  return nil;
end

-- Whether the bot's stone furnace makes `recipe` from ore it can mine.
local function hand_smeltable(recipe)
  local ingredient = recipe.ingredients[1];
  if(#recipe.ingredients ~= 1 or ingredient.type ~= "item" or not ResourceManager.drops(ingredient.name)) then
    return false;
  end
  for category in pairs(prototypes.entity["stone-furnace"].crafting_categories) do
    if(recipe.has_category(category)) then return true; end
  end
  return false;
end

-- Machines that work with fluids, and the blocks whose assembling machines
-- take one. (Pipes alone say nothing: a block's share of the replay's pipes
-- includes some that ran past it. The power production block connects its own water.)
local FLUID_MACHINES = {["pumpjack"]=true, ["oil-refinery"]=true, ["chemical-plant"]=true};
local FLUID_BLOCKS = {blue_circuits=true, rocket_fuel=true};
local BASIC_BELTS = {["transport-belt"]=true, ["underground-belt"]=true, ["splitter"]=true};
local BELT_TYPES = {["transport-belt"]=true, ["underground-belt"]=true, ["splitter"]=true};

-- What the bot lacks to build a block of the solver's plans
-- (blueprints/plan_blocks.lua), sorted; empty when it can. A block of burner
-- drills, with or without furnaces, keeps to itself; every other one gets or
-- gives items over belts that run on to other blocks.
function StageCheck.block_needs(name)
  local needs, drills, alone = {}, false, true;
  needs["fluids"] = FLUID_BLOCKS[name];
  for part in pairs(StageCheck.BLOCKS[name].parts) do
    local prototype = prototypes.entity[part];
    drills = drills or part == "burner-mining-drill";
    alone = alone and (part == "burner-mining-drill" or part == "stone-furnace");
    if(FLUID_MACHINES[part]) then
      needs["fluids"] = true;
    elseif(part == "rocket-silo" or part == "beacon" or part:find("module")) then
      needs["silo, beacons, modules"] = true;
    elseif(prototype and BELT_TYPES[prototype.type] and not BASIC_BELTS[part]) then
      needs["fast belts"] = true;
    end
  end
  if(not (alone and drills)) then
    needs["belts between blocks"] = true;
  end
  return sorted_keys(needs);
end

-- Where the mod gets `item` with the recipes of `unlocked`: the source (see
-- above) and the recipe it goes by, if any.
function StageCheck.source(item, unlocked)
  local recipe = recipe_for(item, unlocked);
  local machine = false;
  for i, production_block in ipairs(ProductionBlockLibrary.listed()) do
    for j, output in ipairs(production_block.outputs) do
      if(output.type == item) then return "block", recipe; end
    end
    for j, building in ipairs(production_block.buildings) do
      local made = building.recipe and prototypes.recipe[building.recipe];
      if(made and Recipes.product_amount(made, item) > 0) then machine = made; end
    end
  end
  if(machine) then return "machine", machine; end
  if(recipe and Recipes.is_handcraftable(recipe, true)) then return "craft", recipe; end
  if(ResourceManager.drops(item)) then return "mine", nil; end
  if(recipe and hand_smeltable(recipe)) then return "smelt", recipe; end
  return "missing", recipe;
end

-- Adds `count` of `item` and of what it is made of to `report`.
local function demand(report, unlocked, item, count, depth)
  local source, recipe = StageCheck.source(item, unlocked);
  local entry = report.items[item] or {count=0, source=source};
  report.items[item] = entry;
  entry.count = entry.count + count;
  if(source == "block" or source == "mine" or not recipe or depth >= MAX_DEPTH) then
    return;
  end
  local crafts = count / Recipes.product_amount(recipe, item);
  if(source == "craft") then
    report.hand_seconds = report.hand_seconds + crafts * recipe.energy;
  end
  -- past a missing item too: what it takes may be missing as well
  for i, ingredient in ipairs(recipe.ingredients) do
    if(ingredient.type == "item") then
      demand(report, unlocked, ingredient.name, ingredient.amount * crafts, depth + 1);
    else
      report.fluids[ingredient.name] = true;
    end
  end
end

-- What one `production block` makes a minute, {item = count}: its outputs at full work
-- and the products of its machines.
local function production_block_rates(production_block)
  local rates, seen = {}, {};
  for i, output in ipairs(production_block.outputs) do
    if(not seen[output.type]) then
      seen[output.type] = true;
      rates[output.type] = production_block:productionRate(output.type) * 60;
    end
  end
  for i, building in ipairs(production_block.buildings) do
    local made = building.recipe and prototypes.recipe[building.recipe];
    if(made) then
      local speed = prototypes.entity[building.type].get_crafting_speed();
      for j, product in ipairs(made.products) do
        rates[product.name] = (rates[product.name] or 0) +
          speed / made.energy * Recipes.product_amount(made, product.name) * 60;
      end
    end
  end
  return rates;
end

-- What the buildings of the build order `name` can do for `report`.
local function capacities(report, name, milestone)
  local labs, lab_speed, supply, usage = 0, 0, 0, 0;
  local rates = {};
  for i, production_block_name in ipairs(BuildOrderTask.queue(name, milestone)) do
    local production_block = ProductionBlockLibrary.get(production_block_name);
    -- a science production block with one lab is built on a lab of ours when there is
    -- one (BuildProductionBlockTask:findAtOurLab)
    local own = 0;
    for j, building in ipairs(production_block.buildings) do
      if(prototypes.entity[building.type].type == "lab") then own = own + 1; end
    end
    local shared = production_block.packs ~= nil and own == 1 and labs > 0;
    for j, building in ipairs(production_block.buildings) do
      local prototype = prototypes.entity[building.type];
      local reused = shared and prototype.type == "lab";
      if(prototype.type == "lab" and not reused) then
        labs = labs + 1;
        lab_speed = lab_speed + prototype.get_researching_speed();
      end
      if(prototype.type == "generator") then
        supply = supply + prototype.get_max_power_output() * 60;
      elseif(prototype.electric_energy_source_prototype and not reused) then
        usage = usage + prototype.get_max_energy_usage() * 60;
      end
    end
    for item, rate in pairs(production_block_rates(production_block)) do
      rates[item] = (rates[item] or 0) + rate;
    end
  end
  report.rates = rates;
  report.labs = labs;
  report.lab_minutes = lab_speed > 0 and report.lab_seconds / lab_speed / 60 or nil;
  report.power = {supply=supply / 1000, usage=usage / 1000};
  -- minutes the order's machines and production blocks, all standing, take for the stage
  for i, item in ipairs(sorted_keys(report.items)) do
    local entry = report.items[item];
    local rate = (entry.source == "block" or entry.source == "machine") and rates[item];
    if(rate and rate > 0) then
      entry.minutes = entry.count / rate;
    end
  end
end

--[[
  A report for every stage of `stages` (default STAGES), in order:
   {name=, order=, minute=, production blocks=, source= (the solver's),
    technologies={names}, packs={pack = count},
    items={item = {count=, source=, minutes= (with an order)}},
    hand_seconds=, lab_seconds=, missing={texts}, ready=, and with an order
    labs=, lab_minutes=, power={supply=, usage=} (kW, all machines working)}
  Ready: nothing missing and, with an order, power enough for it.
]]
function StageCheck.run(stages)
  local seen, unlocked, result = {}, {}, {};
  for name, recipe in pairs(prototypes.recipe) do
    if(recipe.enabled) then unlocked[name] = true; end
  end
  for i, stage in ipairs(stages or StageCheck.STAGES) do
    local report = {name=stage.name, order=stage.order, minute=stage.minute, need=stage.need,
      technologies=technologies(stage.research, seen), packs={}, items={}, fluids={},
      hand_seconds=0, lab_seconds=0, missing={}};
    local triggers = {};
    for j, name in ipairs(report.technologies) do
      local tech = prototypes.technology[name];
      for k, effect in ipairs(tech.effects) do
        if(effect.type == "unlock-recipe") then unlocked[effect.recipe] = true; end
      end
      if(tech.research_trigger) then
        triggers[#triggers + 1] = {name=name, trigger=tech.research_trigger};
      else
        for k, ingredient in ipairs(tech.research_unit_ingredients) do
          local count = tech.research_unit_count * ingredient.amount;
          report.packs[ingredient.name] = (report.packs[ingredient.name] or 0) + count;
        end
        report.lab_seconds = report.lab_seconds + tech.research_unit_count * tech.research_unit_energy / 60;
      end
    end
    -- the bot does craft-item triggers only (ResearchTriggerTask)
    for j, found in ipairs(triggers) do
      if(found.trigger.type ~= "craft-item") then
        report.missing[#report.missing + 1] = "trigger " .. found.trigger.type .. " of " .. found.name;
      end
    end
    for j, item in ipairs(sorted_keys(report.packs)) do
      demand(report, unlocked, item, report.packs[item], 0);
    end
    for j, item in ipairs(sorted_keys(stage.extra or {})) do
      demand(report, unlocked, item, stage.extra[item], 0);
    end
    for j, item in ipairs(sorted_keys(report.items)) do
      if(report.items[item].source == "missing") then report.missing[#report.missing + 1] = item; end
    end
    for j, fluid in ipairs(sorted_keys(report.fluids)) do
      report.missing[#report.missing + 1] = "fluid " .. fluid;
    end
    if(stage.order) then
      report.has = StageCheck.counts(stage.order, stage.name);
      capacities(report, stage.order, stage.name);
      if(report.power.usage > report.power.supply) then
        report.missing[#report.missing + 1] = "power";
      end
    end
    report.ready = #report.missing == 0;
    if(stage.blocks) then
      -- the solver's blocks built by now, by what the bot lacks for them
      report.blocks = {built=0, can=0, needs={}};
      for name, count in pairs(stage.blocks) do
        local needs = StageCheck.block_needs(name);
        report.blocks.built = report.blocks.built + count;
        if(#needs == 0) then report.blocks.can = report.blocks.can + count; end
        for j, need in ipairs(needs) do
          report.blocks.needs[need] = (report.blocks.needs[need] or 0) + count;
        end
      end
    end
    result[#result + 1] = report;
  end
  return result;
end

-- `report` as lines of text.
function StageCheck.lines(report)
  local function number(x) return string.format(x < 10 and "%.1f" or "%.0f", x); end
  local lines = {};
  local function add(text) lines[#lines + 1] = text; end
  add("stage " .. report.name .. ": " .. (report.ready and "ready" or "NOT ready") .. ", " ..
    #report.technologies .. " technologies, order " .. (report.order or "none"));
  local needed = {};
  for i, key in ipairs(StageCheck.KEYS) do
    if(report.need and report.need[key]) then
      needed[#needed + 1] = key .. " " .. (report.has and (math.floor(report.has[key]) .. "/") or "") .. report.need[key];
    end
  end
  add("  solver: minute " .. string.format("%.1f", report.minute) ..
    (#needed > 0 and ((report.has and ", the order's of its buildings: " or ", its buildings: ") ..
      table.concat(needed, ", ")) or ""));
  if(report.blocks) then
    local needs = {};
    for i, need in ipairs(sorted_keys(report.blocks.needs)) do
      needs[#needs + 1] = need .. " " .. report.blocks.needs[need];
    end
    add("  solver's blocks by then: " .. report.blocks.built .. ", the bot can build " .. report.blocks.can ..
      "; the rest need: " .. table.concat(needs, ", "));
  end
  local packs = {};
  for i, pack in ipairs(sorted_keys(report.packs)) do
    packs[#packs + 1] = pack:gsub("%-science%-pack", "") .. " " .. report.packs[pack];
  end
  add("  packs: " .. (#packs > 0 and table.concat(packs, ", ") or "none"));
  for i, source in ipairs({"block", "machine", "craft", "mine", "smelt"}) do
    local parts = {};
    for j, item in ipairs(sorted_keys(report.items)) do
      local entry = report.items[item];
      if(entry.source == source) then
        parts[#parts + 1] = item .. " " .. math.ceil(entry.count) ..
          (entry.minutes and (" (" .. number(entry.minutes) .. " min)") or "");
      end
    end
    if(#parts > 0) then add("  " .. source .. ": " .. table.concat(parts, ", ")); end
  end
  add("  hand-crafting: " .. number(report.hand_seconds / 60) .. " min" ..
    (report.lab_minutes and (", labs: " .. report.labs .. " for " .. number(report.lab_minutes) .. " min") or "") ..
    (report.power and (", power: " .. number(report.power.usage) .. " of " .. number(report.power.supply) .. " kW") or ""));
  if(#report.missing > 0) then add("  missing: " .. table.concat(report.missing, ", ")); end
  return lines;
end

return StageCheck;
