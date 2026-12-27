require 'util'
require 'util/ratios'
require 'controllers/tasks/feed_machine_task'
require 'controllers/tasks/wait_for_output_task'
require 'controllers/tasks/gatherResourcesTask'

--[[
  Blueprint: a small fixed layout of buildings, made from a blueprint string
  (blueprints/library.lua, util/blueprint_string.lua).
   - buildings[i].entity is set by PlaceBuildingTask once the building stands
   - inputs: {building=i, type="coal", slot="fuel"} - fuel the bot keeps topped up
   - partial: {min_drills=n} or nil; buildings[i].skipped marks a drill of a
       placed one that had no place to stand: it is not missing, and the spot
       is kept (its position in the blueprint) to be filled later
   - outputs: {building=i, type="iron-plate", slot="output"|"fuel", keep=n}
       slot "output" (default) is the building's result inventory (a chest's
       own inventory); slot "fuel" takes surplus fuel, leaving `keep` behind
   - stock: like outputs, or nil: the furnaces of a line, whose inserters take
       the plates. What piles up in one (STOCK_LEAST or more) the bot may take;
       it never waits for more there (BlueprintResourceSource)
]]
Blueprint = {}

local LOW_FUEL = 2; -- refuel when fewer items than this are left
local FUEL_AMOUNT = 5;
-- a furnace of a working line holds a plate or two: from this many on its
-- inserter is behind (the belt is full)
Blueprint.STOCK_LEAST = 10;
function Blueprint:new(o)
  o = o or {};
  setmetatable(o, self);
  self.__index = self;
  return o;
end

-- A private copy of a blueprint definition, so every built blueprint (and every
-- player) keeps its own building -> entity links.
function Blueprint:instantiate()
  return util.table.deepcopy(self);
end

function Blueprint:entity(index)
  local building = self.buildings[index];
  local entity = building and building.entity;
  if(entity and entity.valid) then
    return entity;
  end
  return nil;
end

-- Every building of the blueprint stands, but for the skipped ones.
function Blueprint:allPlaced()
  for i, building in ipairs(self.buildings) do
    if(not building.skipped and not self:entity(i)) then
      return false;
    end
  end
  return true;
end

-- Whether buildings of this name are drills. Kept: prototypes don't change while the game runs.
local drill_names = {};
local function is_drill(name)
  local known = drill_names[name];
  if(known == nil) then
    known = prototypes.entity[name].type == "mining-drill";
    drill_names[name] = known;
  end
  return known;
end

-- All buildings stand and none of them ran out of ore to mine; a partial one
-- works on while any of its drills has ore. (The most asked question of the mod: only a drill
-- is asked for its status, nothing else runs out of ore.)
function Blueprint:isOperational()
  local drills, spent = 0, 0;
  for i, building in ipairs(self.buildings) do
    local entity = building.entity;
    if(not (entity and entity.valid)) then
      if(not building.skipped) then return false; end
    elseif(is_drill(building.type)) then
      drills = drills + 1;
      if(entity.status == defines.entity_status.no_minable_resources) then
        if(not self.partial) then return false; end
        spent = spent + 1;
      end
    end
  end
  return spent == 0 or spent < drills;
end

local function output_inventory(entity, output)
  if(output.slot == "fuel") then
    return entity.get_fuel_inventory();
  end
  if(entity.type == "container") then
    return entity.get_inventory(defines.inventory.chest);
  end
  return entity.get_output_inventory();
end

-- Adds to `result` what `list` (outputs or stock) gives of `product`; less than
-- `least` in one place counts as nothing.
local function add_outputs(self, result, list, product, least)
  for i, output in ipairs(list) do
    local entity = self:entity(output.building);
    if(output.type == product and entity) then
      local inventory = output_inventory(entity, output);
      if(inventory) then
        local available = inventory.get_item_count(product) - (output.keep or 0);
        result[#result + 1] = {entity=entity, inventory=inventory, available=available >= least and available or 0};
      end
    end
  end
end

-- {entity=, inventory=, available=} for every output and stock that gives `product`
function Blueprint:outputsForProduct(product)
  local result = {};
  add_outputs(self, result, self.outputs, product, 0);
  add_outputs(self, result, self.stock or {}, product, Blueprint.STOCK_LEAST);
  return result;
end

-- Whether `product` is only to be had from what piles up in a line's furnaces:
-- nothing to wait for.
function Blueprint:onlyStock(product)
  for i, output in ipairs(self.outputs) do
    if(output.type == product) then
      return false;
    end
  end
  for i, output in ipairs(self.stock or {}) do
    if(output.type == product) then
      return true;
    end
  end
  return false;
end

function Blueprint:outputCount(product)
  local total = 0;
  for i, output in ipairs(self:outputsForProduct(product)) do
    total = total + output.available;
  end
  return total;
end

-- The most of `product` the outputs can hold at once for the bot (beyond
-- what each keeps): a pair of coal drills holds 2 x 45, so waiting for 94
-- coal there would never end.
function Blueprint:outputCapacity(product)
  local total = 0;
  for i, output in ipairs(self.outputs) do
    local entity = self:entity(output.building);
    local inventory = output.type == product and entity and output_inventory(entity, output);
    if(inventory) then
      local room = inventory.get_item_count(product) + inventory.get_insertable_count(product) - (output.keep or 0);
      total = total + math.max(room, 0);
    end
  end
  return total;
end

function Blueprint:hasOutputAvailable(product)
  return self:outputCount(product) > 0;
end

-- Production rates. Everything is derived from prototypes, so a blueprint's rate
-- follows the game's numbers (a burner drill mines 0.25 ore/s, a stone
-- furnace smelts a plate in 3.2 s) and needs no tuning in the blueprint data.

local function average_amount(product)
  local amount = product.amount or ((product.amount_min or 0) + (product.amount_max or 0)) / 2;
  return amount * (product.independent_probability or product.probability or 1);
end

-- Items per second a drill building mines and which item, or 0, nil when the
-- building is no drill.
local function drill_rate(blueprint, building)
  local drill = prototypes.entity[building.type];
  local resource = prototypes.entity[building.resource or blueprint.resource or ""];
  if(not (drill and drill.type == "mining-drill" and resource)) then
    return 0, nil;
  end
  local mineable = resource.mineable_properties;
  for i, product in pairs(mineable.products or {}) do
    if(product.type == "item") then
      return drill.mining_speed / mineable.mining_time * average_amount(product), product.name;
    end
  end
  return 0, nil;
end

-- Items of `item` per second a building burns as fuel at full work, or 0.
local function fuel_burn_rate(building, item)
  local prototype = prototypes.entity[building.type];
  local burner = prototype and prototype.burner_prototype;
  local fuel = prototypes.item[item];
  if(not (burner and fuel and fuel.fuel_value > 0)) then
    return 0;
  end
  for i, category in pairs(fuel.fuel_categories or {}) do
    if(burner.fuel_categories[category]) then
      -- energy usage is per tick
      return prototype.get_max_energy_usage() * 60 / (fuel.fuel_value * burner.effectivity);
    end
  end
  return 0;
end

-- The recipe a crafting machine uses to make `product` out of one of the
-- `inputs` ({item = true}): recipe, ingredient, ingredient amount, product
-- amount. Cached: prototypes don't change while the game runs.
local recipe_cache = {};
local function machine_recipe(machine, product, inputs)
  for name, recipe in pairs(prototypes.recipe) do
    local made = 0;
    for i, result in pairs(recipe.products) do
      if(result.type == "item" and result.name == product) then
        made = average_amount(result);
      end
    end
    local category_fits = false;
    for category in pairs(machine.crafting_categories or {}) do
      if(recipe.has_category(category)) then
        category_fits = true;
      end
    end
    if(made > 0 and category_fits and #recipe.ingredients == 1 and inputs[recipe.ingredients[1].name]) then
      local ingredient = recipe.ingredients[1];
      return recipe, ingredient.name, ingredient.amount, made;
    end
  end
  return nil;
end

-- Items of `product` per second the blueprint makes when it runs without a
-- break (fueled, output emptied in time), net of what it burns itself; 0 if
-- it doesn't make it.
-- - "output" outputs: the machines' crafting speed, or what the drills feed
--   them, whichever is less (a burner drill can't keep a stone furnace busy).
-- - "fuel" outputs: what the drills mine, less what the blueprint's own
--   burners take of it (BurnerToBurner feeds itself from its own coal).
function Blueprint:productionRate(product)
  local mined = {};
  for i, building in ipairs(self.buildings) do
    local rate, item = drill_rate(self, building);
    if(item and not building.skipped) then
      mined[item] = (mined[item] or 0) + rate;
    end
  end

  for i, port in ipairs(self.ports or {}) do
    if(port.kind == "in") then
      mined[port.item] = mined[port.item] or 0; -- what its line brings
    end
  end
  local inputs = {};
  for item in pairs(mined) do
    inputs[#inputs + 1] = item;
  end
  table.sort(inputs);
  local fuel_output, smelted, raw = false, false, false;
  for i, output in ipairs(self.outputs) do
    if(output.type == product) then
      if(output.slot == "fuel") then
        fuel_output = true;
      elseif(prototypes.entity[self.buildings[output.building].type].type == "container" and mined[product]) then
        raw = true; -- a drill fills a chest
      else
        smelted = true; -- a furnace's result slot, or a chest an inserter fills from it
      end
    end
  end
  if(raw) then
    return mined[product];
  end
  local capacity, feed = 0, 0;
  if(smelted) then
    for i, building in ipairs(self.buildings) do
      local machine = prototypes.entity[building.type];
      if(machine.type == "furnace" or machine.type == "assembling-machine") then
        local key = machine.name .. "|" .. product .. "|" .. table.concat(inputs, ",");
        local cached = recipe_cache[key];
        if(not cached) then
          local recipe, ingredient, needed, made = machine_recipe(machine, product, mined);
          cached = recipe and {energy=recipe.energy, ingredient=ingredient, needed=needed, made=made} or {};
          recipe_cache[key] = cached;
        end
        if(cached.energy) then
          capacity = capacity + machine.get_crafting_speed() / cached.energy * cached.made;
          feed = (mined[cached.ingredient] or 0) / cached.needed * cached.made;
        end
      end
    end
  end
  if(capacity > 0) then
    if(self.takes) then
      return capacity; -- what its line brings is the sender's
    end
    return math.min(capacity, feed);
  end
  if(fuel_output) then
    local burnt = 0;
    for i, building in ipairs(self.buildings) do
      burnt = burnt + fuel_burn_rate(building, product);
    end
    return math.max((mined[product] or 0) - burnt, 0);
  end
  return 0;
end

-- Crafts per second of each assembling machine at full work, by building index: its own capacity, and no
-- more than the other machines of the blueprint take of what it makes (a gear machine works only as fast as the
-- red science machine takes its gears). Machines that make the same share what is taken, by their capacity.
function Blueprint:crafting()
  local cap, recipes = {}, {};
  for i, building in ipairs(self.buildings) do
    if(building.recipe and prototypes.entity[building.type].type == "assembling-machine") then
      cap[i], recipes[i] = Ratios.crafts(building.type, building.recipe), prototypes.recipe[building.recipe];
    end
  end
  local done = {};
  local function effective(i, seen)
    if(done[i]) then return done[i]; end
    if(seen[i]) then return cap[i]; end -- (a ring of machines: its capacity)
    seen[i] = true;
    local crafts = cap[i];
    for _, product in pairs(recipes[i].products) do
      if(product.type == "item") then
        local taken, consumed, makers = 0, false, 0;
        for j, recipe in pairs(recipes) do
          for _, other in pairs(recipe.products) do
            if(other.name == product.name) then makers = makers + cap[j] * (other.amount or 1); end
          end
          if(j ~= i) then
            for _, ingredient in pairs(recipe.ingredients) do
              if(ingredient.name == product.name) then
                consumed = true;
                taken = taken + effective(j, seen) * ingredient.amount;
              end
            end
          end
        end
        if(consumed) then crafts = math.min(crafts, taken * cap[i] / makers); end
      end
    end
    seen[i] = nil;
    done[i] = crafts;
    return crafts;
  end
  local result = {};
  for i in pairs(cap) do result[i] = effective(i, {}); end
  return result;
end

-- The smelting recipe a furnace runs on the plate `item` alone (steel from
-- iron), or nil: an ore's takers are not counted, the library pairs drills and
-- furnaces.
local function smelting_of(item)
  local made = prototypes.recipe[item];
  if(not (made and made.has_category("smelting"))) then return nil; end
  for name, recipe in pairs(prototypes.recipe) do
    if(recipe.has_category("smelting") and #recipe.ingredients == 1 and recipe.ingredients[1].name == item) then
      return name;
    end
  end
  return nil;
end

-- Items of `item` per second a port of this blueprint moves at full work, or nil when it is not known:
--  - "in": what its assembling machines take of it, and its furnaces of a plate (nil if none);
--  - "out": what the blueprint makes of it when it takes none of it (a furnace block's plates); a blueprint
--    that passes the item on has no rate of its own (what the takers before it leave).
function Blueprint:portRate(kind, item)
  if(kind == "in") then
    local crafts, total, found = self:crafting(), 0, false;
    local smelting = smelting_of(item);
    for _, building in ipairs(self.buildings) do -- (furnaces: steel from iron plates, plates from ore)
      if(smelting and prototypes.entity[building.type].type == "furnace") then
        total, found = total + Ratios.uses(building.type, smelting, item), true;
      end
    end
    for i, n in pairs(crafts) do
      local rate = Ratios.uses(self.buildings[i].type, self.buildings[i].recipe, item);
      if(rate > 0) then
        total, found = total + n / Ratios.crafts(self.buildings[i].type, self.buildings[i].recipe) * rate, true;
      end
    end
    return found and total or nil;
  end
  for _, port in ipairs(self.ports or {}) do
    if(port.kind == "in" and port.item == item) then return nil; end
  end
  -- furnaces smelting it (the plate's recipe is named for the plate)
  local smelted, recipe = 0, prototypes.recipe[item];
  for _, building in ipairs(self.buildings) do
    if(recipe and prototypes.entity[building.type].type == "furnace" and recipe.has_category("smelting")) then
      smelted = smelted + Ratios.makes(building.type, item, item);
    end
  end
  if(smelted > 0) then return smelted; end
  local rate = self:productionRate(item);
  return rate > 0 and rate or nil;
end

local function burnt_out(entity)
  local burner = entity and entity.burner;
  return burner ~= nil and burner.inventory.is_empty() and burner.remaining_burning_fuel <= 0;
end

-- A fuel input that has burnt out: nothing in the slot, nothing burning.
function Blueprint:isStarved()
  for i, input in ipairs(self.inputs) do
    if(input.slot == "fuel" and burnt_out(self:entity(input.building))) then
      return true;
    end
  end
  return false;
end

-- Prefix fuel tasks with one GatherResourceTask per fuel type, so the bot
-- fetches fuel for the whole blueprint in one trip instead of one per building.
local function gather_fuel_first(fuel_tasks)
  local totals = {};
  for i, task in ipairs(fuel_tasks) do
    totals[task.fuel] = (totals[task.fuel] or 0) + task.amount;
  end
  local tasks = {};
  for fuel, amount in pairs(totals) do
    tasks[#tasks + 1] = GatherResourceTask:new{type=fuel, qty=amount};
  end
  for i, task in ipairs(fuel_tasks) do
    tasks[#tasks + 1] = task;
  end
  return tasks;
end

-- Fuel for one round of fueling every fuel input, {fuel = amount}.
function Blueprint:fuelNeeds()
  local totals = {};
  for i, input in ipairs(self.inputs) do
    if(input.slot == "fuel") then
      totals[input.type] = (totals[input.type] or 0) + FUEL_AMOUNT;
    end
  end
  return totals;
end

-- FuelBuildingTasks for every fuel input that is running low.
function Blueprint:fuelTasks()
  local tasks = {};
  for i, input in ipairs(self.inputs) do
    local entity = self:entity(input.building);
    local inventory = entity and input.slot == "fuel" and entity.get_fuel_inventory();
    if(inventory and inventory.get_item_count(input.type) < LOW_FUEL) then
      tasks[#tasks + 1] = FuelBuildingTask:new{building=self.buildings[input.building], fuel=input.type, amount=FUEL_AMOUNT};
    end
  end
  return gather_fuel_first(tasks);
end

-- Fuel every fuel input once, right after the blueprint is built. The buildings
-- don't exist yet when these tasks are created; FuelBuildingTask resolves
-- the entity when it runs.
function Blueprint:startTasks()
  local tasks = {};
  for i, input in ipairs(self.inputs) do
    if(input.slot == "fuel") then
      tasks[#tasks + 1] = FuelBuildingTask:new{building=self.buildings[input.building], fuel=input.type, amount=FUEL_AMOUNT};
    end
  end
  return gather_fuel_first(tasks);
end

-- Tasks that end with at least `qty` of `product` waiting in the outputs
-- (or with the blueprint out of fuel, so the caller can re-plan). `total`
-- (optional): what the caller wants in the inventory in the end, see
-- WaitForOutputTask.
function Blueprint:generateTasksForOutput(product, qty, total)
  local tasks = self:fuelTasks();
  -- no more than the outputs hold: the rest comes on the next round, as the
  -- task that asked plans again while it has too few
  qty = math.min(qty, self:outputCapacity(product));
  if(self:outputCount(product) < qty) then
    tasks[#tasks + 1] = WaitForOutputTask:new{blueprint=self, type=product, qty=qty, total=total};
  end
  return tasks;
end
