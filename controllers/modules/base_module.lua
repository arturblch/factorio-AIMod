require 'util'
require 'util/power'
require 'controllers/tasks/fuel_building_task'
require 'controllers/tasks/wait_for_output_task'
require 'controllers/tasks/gatherResourcesTask'

--[[
  BaseModule: a small fixed layout of buildings, made from a blueprint
  (blueprints/library.lua, util/blueprint.lua).
   - buildings[i].entity is set by PlaceBuildingTask once the building stands
   - inputs: {building=i, type="coal", slot="fuel"} - fuel the bot keeps topped up
       slot "chest": a chest the bot keeps filled, which the module takes
       on: fuel to the burners `burns` (the furnaces of a smelting line), or
       an item its assembling machines take (the plates of a mall; no
       `burns`)
   - outputs: {building=i, type="iron-plate", slot="output"|"fuel", keep=n}
       slot "output" (default) is the building's result inventory (a chest's
       own inventory); slot "fuel" takes surplus fuel, leaving `keep` behind
]]
BaseModule = {}

local LOW_FUEL = 2; -- refuel when fewer items than this are left
local FUEL_AMOUNT = 5;
-- A fuel chest: `start` when built; then BaseModule:chestLevels by what the
-- module burns - due once it holds less than `low_minutes` of it, topped up
-- to `minutes` of it, between `min` and `max`. Ten stone furnaces burn 13.5
-- coal a minute (270 a fill), a boiler 13.5 an engine at full power but only
-- 1 while the power module feeds a lab: a fill of 400 for that had the bot
-- mining coal by hand a fifth of its time.
BaseModule.CHEST_FUEL = {start=50, minutes=20, min=50, max=400, low_minutes=3, low_min=10};
-- A chest of an item that isn't fuel (the plates of a mall): `start` when
-- built, topped up to `fill` once below `low`. The machines stop with a
-- stack of their product waiting, so what they take is what the bot takes
-- out: a gear machine makes at most 60 a minute of 120 plates.
BaseModule.CHEST_STOCK = {start=100, fill=200, low=50};

-- {low=, fill=} of a chest input: a fuel chest's by what the module burns
-- now, another's CHEST_STOCK.
function BaseModule:chestLevels(input)
  if(not input.burns) then
    return {low=BaseModule.CHEST_STOCK.low, fill=BaseModule.CHEST_STOCK.fill};
  end
  local c = BaseModule.CHEST_FUEL;
  local per_minute = self:fuelUse(input.type) * 60;
  local fill = math.min(math.max(math.ceil(per_minute * c.minutes / 10) * 10, c.min), c.max);
  local low = math.min(math.max(math.ceil(per_minute * c.low_minutes), c.low_min), fill / 2);
  return {low=low, fill=fill};
end

function BaseModule:new(o)
  o = o or {};
  setmetatable(o, self);
  self.__index = self;
  return o;
end

-- A private copy of a module definition, so every built module (and every
-- player) keeps its own building -> entity links.
function BaseModule:instantiate()
  return util.table.deepcopy(self);
end

function BaseModule:entity(index)
  local building = self.buildings[index];
  local entity = building and building.entity;
  if(entity and entity.valid) then
    return entity;
  end
  return nil;
end

-- Every building of the module stands.
function BaseModule:allPlaced()
  for i, building in ipairs(self.buildings) do
    if(not self:entity(i)) then
      return false;
    end
  end
  return true;
end

-- All buildings stand and none of them ran out of ore to mine.
function BaseModule:isOperational()
  for i, building in ipairs(self.buildings) do
    local entity = self:entity(i);
    if(not entity) then
      return false;
    end
    if(entity.status == defines.entity_status.no_minable_resources) then
      return false;
    end
  end
  return true;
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

-- {entity=, inventory=, available=} for every output that gives `product`
function BaseModule:outputsForProduct(product)
  local result = {};
  for i, output in ipairs(self.outputs) do
    local entity = self:entity(output.building);
    if(output.type == product and entity) then
      local inventory = output_inventory(entity, output);
      if(inventory) then
        local available = inventory.get_item_count(product) - (output.keep or 0);
        result[#result + 1] = {entity=entity, inventory=inventory, available=math.max(available, 0)};
      end
    end
  end
  return result;
end

function BaseModule:outputCount(product)
  local total = 0;
  for i, output in ipairs(self:outputsForProduct(product)) do
    total = total + output.available;
  end
  return total;
end

-- The most of `product` the outputs can hold at once for the bot (beyond
-- what each keeps): a pair of coal drills holds 2 x 45, so waiting for 94
-- coal there would never end.
function BaseModule:outputCapacity(product)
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

function BaseModule:hasOutputAvailable(product)
  return self:outputCount(product) > 0;
end

-- Production rates. Everything is derived from prototypes, so a module's rate
-- follows the game's numbers (a burner drill mines 0.25 ore/s, a stone
-- furnace smelts a plate in 3.2 s) and needs no tuning in the module data.

local function average_amount(product)
  local amount = product.amount or ((product.amount_min or 0) + (product.amount_max or 0)) / 2;
  return amount * (product.independent_probability or product.probability or 1);
end

-- Items per second a drill building mines and which item, or 0, nil when the
-- building is no drill.
local function drill_rate(module, building)
  local drill = prototypes.entity[building.type];
  local resource = prototypes.entity[building.resource or module.resource or ""];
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

-- Items of `product` per second the module makes when it runs without a
-- break (fueled, output emptied in time), net of what it burns itself; 0 if
-- it doesn't make it.
-- - "output" outputs: the machines' crafting speed, or what the drills feed
--   them, whichever is less (a burner drill can't keep a stone furnace busy).
-- - "fuel" outputs: what the drills mine, less what the module's own
--   burners take of it (BurnerToBurner feeds itself from its own coal).
function BaseModule:productionRate(product)
  local mined = {};
  for i, building in ipairs(self.buildings) do
    local rate, item = drill_rate(self, building);
    if(item) then
      mined[item] = (mined[item] or 0) + rate;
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

-- What the drills feed the furnaces over what the furnaces can smelt, for
-- the first smelted output (1 = balanced, below = idle furnaces, above =
-- drills waiting); nil when the module smelts nothing.
function BaseModule:smeltingLoad()
  local mined = {};
  for i, building in ipairs(self.buildings) do
    local rate, item = drill_rate(self, building);
    if(item) then
      mined[item] = (mined[item] or 0) + rate;
    end
  end
  for i, output in ipairs(self.outputs) do
    local capacity, feed = 0, 0;
    for j, building in ipairs(self.buildings) do
      local machine = prototypes.entity[building.type];
      if(machine.type == "furnace") then
        local recipe, ingredient, needed, made = machine_recipe(machine, output.type, mined);
        if(recipe) then
          capacity = capacity + machine.get_crafting_speed() / recipe.energy * made;
          feed = (mined[ingredient] or 0) / needed * made;
        end
      end
    end
    if(capacity > 0) then
      return feed / capacity;
    end
  end
  return nil;
end

-- Items of `fuel` per second the module needs brought to it while it works:
-- what its bot-fueled burners take at full work. A module that feeds
-- itself (BurnerToBurner) needs none; its own burning is already taken off
-- its productionRate.
function BaseModule:fuelUse(fuel)
  if(self.power) then
    -- a boiler burns what the engines deliver, not its full 1.8 MW
    return Power.fuelUse(self, fuel);
  end
  local total = 0;
  for i, input in ipairs(self.inputs) do
    if(input.slot == "fuel" and input.type == fuel and input.ongoing ~= false) then
      total = total + fuel_burn_rate(self.buildings[input.building], fuel);
    elseif(input.slot == "chest" and input.type == fuel) then
      for j, index in ipairs(input.burns or {}) do
        total = total + fuel_burn_rate(self.buildings[index], fuel);
      end
    end
  end
  return total;
end

local function burnt_out(entity)
  local burner = entity and entity.burner;
  return burner ~= nil and burner.inventory.is_empty() and burner.remaining_burning_fuel <= 0;
end

-- The inventory of `entity` an input fills: a chest's own or the fuel slot.
local function input_inventory(entity, input)
  if(input.slot == "chest") then
    return entity.get_inventory(defines.inventory.chest);
  end
  return entity.get_fuel_inventory();
end
BaseModule.input_inventory = input_inventory;

-- A fuel input that has burnt out: nothing in the slot, nothing burning; a
-- fuel chest: empty, and every burner it feeds burnt out.
function BaseModule:isStarved()
  for i, input in ipairs(self.inputs) do
    local entity = self:entity(input.building);
    if(input.slot == "fuel" and burnt_out(entity)) then
      return true;
    elseif(input.slot == "chest" and entity and input_inventory(entity, input).is_empty()) then
      local all = true;
      for j, index in ipairs(input.burns or {}) do
        all = all and burnt_out(self:entity(index));
      end
      if(all) then return true; end
    end
  end
  return false;
end

-- Prefix fuel tasks with one GatherResourceTask per fuel type, so the bot
-- fetches fuel for the whole module in one trip instead of one per building.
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

-- What a chest input gets when the module is built.
function BaseModule.chestStart(input)
  return input.burns and BaseModule.CHEST_FUEL.start or BaseModule.CHEST_STOCK.start;
end

-- Fuel for one round of fueling every fuel input, {fuel = amount}.
function BaseModule:fuelNeeds()
  local totals = {};
  for i, input in ipairs(self.inputs) do
    if(input.slot == "fuel") then
      totals[input.type] = (totals[input.type] or 0) + FUEL_AMOUNT;
    elseif(input.slot == "chest") then
      totals[input.type] = (totals[input.type] or 0) + BaseModule.chestStart(input);
    end
  end
  return totals;
end

-- FuelBuildingTasks for every fuel input that is running low.
function BaseModule:fuelTasks()
  local tasks = {};
  for i, input in ipairs(self.inputs) do
    local entity = self:entity(input.building);
    local inventory = entity and (input.slot == "fuel" or input.slot == "chest") and input_inventory(entity, input);
    if(inventory) then
      local count = inventory.get_item_count(input.type);
      if(input.slot == "fuel" and count < LOW_FUEL) then
        tasks[#tasks + 1] = FuelBuildingTask:new{building=self.buildings[input.building], fuel=input.type, amount=FUEL_AMOUNT};
      elseif(input.slot == "chest") then
        local levels = self:chestLevels(input);
        if(count < levels.low) then
          tasks[#tasks + 1] = FuelBuildingTask:new{building=self.buildings[input.building], fuel=input.type,
                                                   amount=levels.fill, slot="chest"};
        end
      end
    end
  end
  return gather_fuel_first(tasks);
end

-- Fuel every fuel input once, right after the module is built. The buildings
-- don't exist yet when these tasks are created; FuelBuildingTask resolves
-- the entity when it runs.
function BaseModule:startTasks()
  local tasks = {};
  for i, input in ipairs(self.inputs) do
    if(input.slot == "fuel") then
      tasks[#tasks + 1] = FuelBuildingTask:new{building=self.buildings[input.building], fuel=input.type, amount=FUEL_AMOUNT};
    elseif(input.slot == "chest") then
      tasks[#tasks + 1] = FuelBuildingTask:new{building=self.buildings[input.building], fuel=input.type,
                                               amount=BaseModule.chestStart(input), slot="chest"};
    end
  end
  return gather_fuel_first(tasks);
end

-- Tasks that end with at least `qty` of `product` waiting in the outputs
-- (or with the module out of fuel, so the caller can re-plan). `total`
-- (optional): what the caller wants in the inventory in the end, see
-- WaitForOutputTask.
function BaseModule:generateTasksForOutput(product, qty, total)
  local tasks = self:fuelTasks();
  -- no more than the outputs hold: the rest comes on the next round, as the
  -- task that asked plans again while it has too few
  qty = math.min(qty, self:outputCapacity(product));
  if(self:outputCount(product) < qty) then
    tasks[#tasks + 1] = WaitForOutputTask:new{module=self, type=product, qty=qty, total=total};
  end
  return tasks;
end
