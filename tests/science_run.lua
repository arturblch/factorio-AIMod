--[[
  The science blueprints in a real game: tools/run-headless.ps1 -Science copies the mod, appends
  `require 'tests/science_run'` to the copy's control.lua and runs it like a scenario (headless, with the bot off).
  Not loaded by the mod itself.

  The blueprints the order builds for the packs (and the labs that take them), each as the library has it, on the
  empty lab surface, with power from an electric energy interface and what the rest of the base brings put in by the
  script: plates on the belts' first tiles, both lanes, as a furnace line's belt would (it never runs short), and
  by hand what the bot carries (copper into a red machine, the plates a column's furnaces hold). Two runs, by the packs
  the research needs, since the stages that build them have those researched and no more:
    red:   research of red packs only (R17 RedScienceAtColumn, R18 LabRow, RedScienceLine after R27)
    green: research of red and green packs (the oil-gathering stage: PackStation, PreGreenScience; and
           GreenScience, ScienceStation, which the order no longer builds)
  Lab speed and productivity bonuses are zeroed (research_all_technologies would give the first labs of a belt every
  pack), so the labs hold the pace of the first stages. A site passes when all its machines made something, its labs
  worked (a lab with one kind of pack to its machine: held a pack), and where two items share a belt each has its
  lane. The report says, per site, the stages of blueprints/orders.lua that build the blueprint (read from the order,
  not written here) and what the stage's copies make a minute at the pace measured.
]]
local Lab = require 'tests/lib/lab'

local RED, GREEN, BLUE, PURPLE = "automation-science-pack", "logistic-science-pack", "chemical-science-pack", "production-science-pack"
local YELLOW = "utility-science-pack"
local PACKS = { [RED] = true, [GREEN] = true, [BLUE] = true, [PURPLE] = true, [YELLOW] = true }

-- the ports of RefineryAdvanced: crude and water never short; `drains`: what is taken out of a port, a second at most
-- (none: all that is there)
local function oil(name, blueprint, x, y, drains, extra)
  local site = { name = name, blueprint = blueprint, x = x, y = y, drains = drains,
    sources = { { x = 17.5, y = -0.5, fluid = "crude-oil" }, { x = 18.5, y = 18.5, fluid = "water" } } }
  for k, v in pairs(extra or {}) do site[k] = v end
  return site
end
-- the lubricant block, its ports likewise: crude a tile east of its pipe, water there too or from `port`
local function lubricant_block(name, x, y, drains, extra)
  local site = { name = name, blueprint = "LubricantRefinery", x = x, y = y, drains = drains,
    sources = { { x = 14.5, y = 3.5, fluid = "crude-oil" }, not (extra and extra.port) and { x = 14.5, y = 5.5, fluid = "water" } or nil } }
  for k, v in pairs(extra or {}) do site[k] = v end
  return site
end
local function light(rate) return { x = 6.5, y = -0.5, fluid = "light-oil", rate = rate } end
local function gas(rate) return { x = 10.5, y = 18.5, fluid = "petroleum-gas", rate = rate } end
local function lubricant(rate) return { x = 6.5, y = 18.5, fluid = "lubricant", rate = rate } end

local PHASES = {
  { name = "red", research = "physical-projectile-damage-1", ticks = 18000, sites = {
    { name = "RedScienceAtColumn west", blueprint = "RedScienceAtColumn", variant = 1, x = -38, y = -38,
      furnaces = true, hand = { [RED] = { "copper-plate" } } },
    { name = "RedScienceAtColumn east", blueprint = "RedScienceAtColumn", variant = 2, x = -18, y = -38,
      furnaces = true, hand = { [RED] = { "copper-plate" } } },
    { name = "RedScienceLine", blueprint = "RedScienceLine", x = 2, y = -38,
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } },
                { x = 6.5, y = 0.5, items = { "copper-plate", "copper-plate" } } } },
    { name = "LabRow", blueprint = "LabRow", x = 20, y = -38, east_lab = { RED } },
  } },
  { name = "green", research = "mining-productivity-1", ticks = 36000, sites = {
    { name = "PackStation", blueprint = "PackStation", x = -38, y = -38,
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } },
                { x = 1.5, y = 0.5, items = { "copper-plate", "copper-plate" } },
                { x = 13.5, y = 0.5, items = { "inserter", "transport-belt" } } },
      lanes = { { x = 7.5, y = 13.5, label = "pack belt end" } } },
    { name = "PreGreenScience", blueprint = "PreGreenScience", x = -38, y = -10,
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } },
                { x = 6.5, y = 0.5, items = { "copper-plate", "copper-plate" } } },
      lanes = { { x = 6.5, y = 21.5, label = "products exit", left = "inserter", right = "transport-belt" } } },
    { name = "ScienceStation", blueprint = "ScienceStation", x = -18, y = -38,
      feeds = { { x = 7.5, y = 0.5, items = { "inserter", "transport-belt" } } },
      hand = { [RED] = { "iron-gear-wheel", "copper-plate" }, [GREEN] = { "inserter", "transport-belt" } } },
    { name = "GreenScience", blueprint = "GreenScience", x = 2, y = -38, packs_only = true,
      feeds = { { x = 4.5, y = 0.5, items = { "inserter", "transport-belt" } } } },
  } },
  -- the plastic plants and the sulfur plant on one pipe of gas, as much of it a second as one refinery makes of what the
  -- wells of a game gave (seed 4, 2026-12-22: 5.6): one plant of each shares it (the sulfur needs little)
  { name = "blue", research = "mining-productivity-1", ticks = 36000, sites = {
    { name = "SulfurPlant", blueprint = "SulfurPlant", x = -37, y = -38, water = { 7, -1, 10, 1 } },
    { name = "PlasticPlant", blueprint = "PlasticPlant", x = -38, y = -33, gas = { x = 6.5, y = 0.5, rate = 5.6 },
      feeds = { { x = 9.5, y = 4.5, items = { "coal", "coal" } } } },
    { name = "EngineLine", blueprint = "EngineLine", x = -10, y = -38, drain = { x = 11.5, y = 6.5 },
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } } } },
    { name = "AdvCircuitLine", blueprint = "AdvCircuitLine", x = -10, y = -20, drain = { x = 11.5, y = 11.5 },
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } },
                { x = 0.5, y = 1.5, items = { "copper-plate", "copper-plate" } } } },
    { name = "BlueScienceLine2", blueprint = "BlueScienceLine2", x = -10, y = 0,
      feeds = { { x = 0.5, y = 6.5, items = { "engine-unit", "engine-unit" } },
                { x = 0.5, y = 7.5, items = { "advanced-circuit", "advanced-circuit" } } } },
  } },
  -- engines and blue packs in one block, and two copies right after it, fed by the first one's belts alone
  { name = "blueblock", research = "mining-productivity-1", ticks = 72000, sites = {
    { name = "BlueScienceBlock", blueprint = "BlueScienceBlock", x = -38, y = -38,
      feeds = { { x = 0.5, y = 4.5, items = { "iron-plate", "iron-plate" } },
                { x = 0.5, y = 5.5, items = { "advanced-circuit", "advanced-circuit" } } } },
    { name = "BlueScienceBlock copy", blueprint = "BlueScienceBlock", x = -29, y = -38 },
    { name = "BlueScienceBlock third copy", blueprint = "BlueScienceBlock", x = -20, y = -38,
      lanes = { { x = 8.5, y = 4.5, label = "iron belt end", left = "iron-plate", right = "iron-plate" },
                { x = 8.5, y = 5.5, label = "circuit belt end", left = "advanced-circuit", right = "advanced-circuit" } } },
  } },
  -- production science and its modules (the chests, of modules, of iron plates and of the bricks' coal, are kept up like the bot does)
  { name = "purple", research = "mining-productivity-1", ticks = 36000, sites = {
    -- the bricks at full work: what leaves is taken off the end of the belt
    { name = "BrickSmelter", blueprint = "BrickSmelter", x = -32, y = 0, pole = { x = -1.5, y = 3.5 }, drain = { x = 0.5, y = 12.5 },
      feeds = { { x = 1.5, y = 0.5, items = { "stone", "stone" } } } },
    -- from the ore to the packs: drills, furnaces right under them, and the science line on the furnaces' belt
    { name = "StoneDrills", blueprint = "StoneDrills", x = 13, y = -38, ore = { "stone", 0, 0, 9, 16 } },
    { name = "BrickSmelter on the drills", blueprint = "BrickSmelter", x = 16, y = -21, pole = { x = -1.5, y = 3.5 },
      belts = { { 0, 13, "south" }, { 0, 14, "south" }, { 0, 15, "east" } } },
    { name = "ProductionScienceLine on the bricks", blueprint = "ProductionScienceLine", x = 17, y = -7,
      feeds = { { x = 0.5, y = 0.5, items = { "steel-plate", "steel-plate" } },
                { x = 0.5, y = 16.5, items = { "advanced-circuit", "advanced-circuit" } } },
      lanes = { { x = 10.5, y = 1.5, label = "stone belt end", left = "stone", right = "stone-brick" } } },
    { name = "ProductionScienceLine", blueprint = "ProductionScienceLine", x = -38, y = -38,
      feeds = { { x = 0.5, y = 0.5, items = { "steel-plate", "steel-plate" } },
                { x = 0.5, y = 1.5, items = { "stone", "stone-brick" } },
                { x = 0.5, y = 16.5, items = { "advanced-circuit", "advanced-circuit" } } },
      lanes = { { x = 10.5, y = 1.5, label = "stone belt end", left = "stone", right = "stone-brick" } } },
    -- a copy right after it, fed by the belts of the first alone
    { name = "ProductionScienceLine copy", blueprint = "ProductionScienceLine", x = -27, y = -38 },
    { name = "ModuleLine", blueprint = "ModuleLine", x = -10, y = -38,
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } },
                { x = 0.5, y = 1.5, items = { "copper-plate", "copper-plate" } },
                { x = 0.5, y = 11.5, items = { "advanced-circuit", "advanced-circuit" } } } },
    -- the same with its end emptied, and fewer red circuits than both sides could take (39 a minute; the module
    -- machines take 30): half goes to the modules, half on
    { name = "ModuleLine, half sent on", blueprint = "ModuleLine", x = -10, y = -20, drain = { x = 9.5, y = 11.5 },
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } },
                { x = 0.5, y = 1.5, items = { "copper-plate", "copper-plate" } },
                { x = 0.5, y = 11.5, items = { "advanced-circuit", "advanced-circuit" }, rate = 39 } } },
  } },
  -- processing units, their acid and low density structure: one of each, and three stacked, of which only the first is fed (each processor
  -- line has a chest of iron, each low density line plastic of its own and a chest of steel) and only the last one's product belt emptied
  { name = "chips", research = "mining-productivity-1", ticks = 36000, bare_inserters = true, sites = {
    { name = "ProcessorLine 1 of 3", blueprint = "ProcessorLine", x = -38, y = -38,
      gas = { x = 0.5, y = 14.5, rate = 5, fluid = "sulfuric-acid" },
      feeds = { { x = 0.5, y = 0.5, items = { "copper-plate", "copper-plate" } },
                { x = 0.5, y = 15.5, items = { "advanced-circuit", "advanced-circuit" } } } },
    { name = "ProcessorLine 2 of 3", blueprint = "ProcessorLine", x = -29, y = -38 },
    { name = "ProcessorLine 3 of 3", blueprint = "ProcessorLine", x = -20, y = -38, drain = { x = 8.5, y = 16.5 } },
    -- the acid from the plant itself, by one piece of pipe out of its tank
    { name = "ProcessorLine on the plant's acid", blueprint = "ProcessorLine", x = 4, y = -38, drain = { x = 8.5, y = 16.5 },
      feeds = { { x = 0.5, y = 0.5, items = { "copper-plate", "copper-plate" } },
                { x = 0.5, y = 15.5, items = { "advanced-circuit", "advanced-circuit" } } },
      pipes = { { 9, 14 } } },
    { name = "AcidPlant", blueprint = "AcidPlant", x = 14, y = -25, water = { 9, 0, 12, 2 } },
    { name = "LowDensityLine 1 of 3", blueprint = "LowDensityLine", x = -38, y = 5,
      feeds = { { x = 0.5, y = 4.5, items = { "copper-plate", "copper-plate" } },
                { x = 0.5, y = 9.5, items = { "plastic-bar", "plastic-bar" } } } },
    { name = "LowDensityLine 2 of 3", blueprint = "LowDensityLine", x = -29, y = 5,
      feeds = { { x = 0.5, y = 9.5, items = { "plastic-bar", "plastic-bar" } } } },
    { name = "LowDensityLine 3 of 3", blueprint = "LowDensityLine", x = -20, y = 5, drain = { x = 8.5, y = 11.5 },
      feeds = { { x = 0.5, y = 9.5, items = { "plastic-bar", "plastic-bar" } } },
      lanes = { { x = 2.5, y = 5.5, label = "steel and plastic", left = "steel-plate", right = "plastic-bar" },
                { x = 8.5, y = 5.5, label = "steel and plastic end", left = "steel-plate", right = "plastic-bar" } } },
    { name = "LowDensityLine", blueprint = "LowDensityLine", x = 4, y = 5, drain = { x = 8.5, y = 11.5 },
      feeds = { { x = 0.5, y = 4.5, items = { "copper-plate", "copper-plate" } },
                { x = 0.5, y = 9.5, items = { "plastic-bar", "plastic-bar" } } } },
  } },
  -- the end of the game (no stage builds it yet): rocket fuel, the silo's concrete, the silo on belts and on chests with a launch
  -- each (tests/lib/rocket_run.lua), and how the silo itself is crafted. No inserter bonus: the bot researches none
  { name = "rocket", research = "mining-productivity-1", ticks = 90000, bare_inserters = true, rocket = true, sites = {
    { name = "RocketFuelLine", blueprint = "RocketFuelLine", x = -36, y = -36, pole = { x = -1.5, y = 4.5 }, drain = { x = 11.5, y = 5.5 },
      gas = { x = 0.5, y = 0.5, rate = 30, fluid = "light-oil" } },
    { name = "ConcretePlant", blueprint = "ConcretePlant", x = -38, y = -20, water = { 7, 2, 10, 5 }, reaches = { item = "concrete", count = 1000 } },
    { name = "RocketSilo", blueprint = "RocketSilo", x = -10, y = -38, launch = "empty",
      feeds = { { x = 1.5, y = 0.5, items = { "processing-unit", "processing-unit" } },
                { x = 4.5, y = 0.5, items = { "low-density-structure", "low-density-structure" } },
                { x = 7.5, y = 0.5, items = { "rocket-fuel", "rocket-fuel" } } } },
    { name = "RocketSiloChests", blueprint = "RocketSiloChests", x = 10, y = -38, launch = "satellite" },
  } },
  -- advanced oil: with every product taken at the rates the end of the game needs, with only light oil, with only gas
  -- (as much as there is), an hour: a tank nothing empties is full after 13 to 30 minutes, and what comes then counts
  { name = "oil", research = "mining-productivity-1", ticks = 216000, sites = {
    oil("1 cracker, all drained", "RefineryAdvanced", -39, -38, { light(18.3), gas(34.8), lubricant(1.3) }),
    oil("1 cracker, only light", "RefineryAdvanced", -18, -38, { light() }),
    oil("1 cracker, only gas", "RefineryAdvanced", 3, -38, { gas() }),
    oil("3 crackers, all drained", "RefineryAdvanced3", -39, -16, { light(18.3), gas(34.8), lubricant(1.3) }),
    oil("3 crackers, only light", "RefineryAdvanced3", -18, -16, { light() }),
    oil("3 crackers, only gas", "RefineryAdvanced3", 3, -16, { gas() }),
    -- one refinery on basic processing first, the rest after 5 minutes, on the ground kept
    oil("in two goes, all drained", "RefineryStart", -39, 6, { light(18.3), gas(34.8), lubricant(1.3) },
      { after = { tick = 18000, blueprint = "RefineryRest", recipe = "advanced-oil-processing" } }),
    -- the block of the order: only its gas taken, as in the base, till its light oil is full (555 crafts); and all of it taken,
    -- its water from the port on the shore, joined by the script where the bot lays a line
    lubricant_block("lubricant, only gas", -18, 6, { { x = 5.5, y = -0.5, fluid = "petroleum-gas" } }),
    lubricant_block("lubricant with its port, all drained", 3, 6, { { x = 5.5, y = -0.5, fluid = "petroleum-gas" },
      { x = 0.5, y = 1.5, fluid = "light-oil" }, { x = 1.5, y = 9.5, fluid = "lubricant" } },
      { port = { blueprint = "WaterPort", x = 14, y = 8 }, pipes = { { 14, 7 }, { 14, 6 }, { 14, 5 } } }),
  } },
  -- steel and plastic that leave on belts (of these the order builds SteelFurnaceLine); `measure`: the minutes at the end the rates are taken over
  { name = "bulk", research = "mining-productivity-1", ticks = 72000, measure = 5, sites = {
    { name = "SteelSmelter24", blueprint = "SteelSmelter24", x = -38, y = -38, belts = { { 10, 28, "south" } }, -- (the tile past the end is emptied, so the chest gets its part)
      drain = { { x = 10.5, y = 28.5 }, { x = 18.5, y = 0.5 } },
      feeds = { { x = 10.5, y = 0.5, items = { "iron-ore", "iron-ore" } }, { x = 2.5, y = 0.5, items = { "coal", "coal" } } } },
    -- the same behind the drills it is meant for, whole on their ore, one tile of belt between
    { name = "IronDrillPair", blueprint = "IronDrillPair", x = -10, y = -40, ore = { "iron-ore", 0, 0, 15, 16 } },
    { name = "SteelSmelter24 on the drills", blueprint = "SteelSmelter24", x = -16, y = -20, drain = { { x = 10.5, y = 28.5 } },
      feeds = { { x = 2.5, y = 0.5, items = { "coal", "coal" } } }, belts = { { 10, -1, "south" }, { 10, 28, "south" } } },
    -- fed with plates, its coal out of its chest, the steel taken off its belt's end
    { name = "SteelFurnaceLine", blueprint = "SteelFurnaceLine", x = -38, y = -5, drain = { x = 0.5, y = 25.5 },
      feeds = { { x = 4.5, y = 0.5, items = { "iron-plate", "iron-plate" } } } },
    { name = "PlasticLine", blueprint = "PlasticLine", x = 12, y = -38, gas = { x = 0.5, y = 6.5, rate = 20 }, belts = { { 4, 1, "east" } },
      drain = { { x = 4.5, y = 1.5 }, { x = 3.5, y = 0.5 } }, feeds = { { x = 0.5, y = 0.5, items = { "coal", "coal" } } } },
    -- two of them, the second fed by the first alone: coal, gas for both at the west end; the plastic of both at the east end
    { name = "PlasticLine first of two", blueprint = "PlasticLine", x = 12, y = -20, gas = { x = 0.5, y = 6.5, rate = 40 },
      feeds = { { x = 0.5, y = 0.5, items = { "coal", "coal" } } } },
    { name = "PlasticLine second of two", blueprint = "PlasticLine", x = 16, y = -20,
      drain = { { x = 3.5, y = 1.5 }, { x = 3.5, y = 0.5 } } },
    { name = "PlasticLine2", blueprint = "PlasticLine2", x = 12, y = -5, gas = { x = 0.5, y = 6.5, rate = 40 }, belts = { { 8, 1, "east" } },
      drain = { { x = 8.5, y = 1.5 }, { x = 7.5, y = 0.5 } }, feeds = { { x = 0.5, y = 0.5, items = { "coal", "coal" } } } },
  } },
  -- the plastic plant with a belt besides its chest against the one without, the chest emptied all the time (`empties`: the bot at his
  -- best), its belt emptied, full, and on to a low density line, which it reaches on one lane. No inserter bonus: the bot researches none
  { name = "plastic", research = "mining-productivity-1", ticks = 72000, measure = 10, bare_inserters = true, sites = {
    { name = "PlasticPlant", blueprint = "PlasticPlant", x = -38, y = -38, gas = { x = 6.5, y = 0.5, rate = 20 }, empties = true, feeds = { { x = 9.5, y = 4.5, items = { "coal", "coal" } } } },
    { name = "PlasticPlantBelt, its belt emptied", blueprint = "PlasticPlantBelt", x = -18, y = -38, gas = { x = 6.5, y = 0.5, rate = 20 },
      empties = true, drain = { x = 0.5, y = 0.5 }, feeds = { { x = 9.5, y = 4.5, items = { "coal", "coal" } } } },
    { name = "PlasticPlantBelt, its belt full", blueprint = "PlasticPlantBelt", x = 2, y = -38, gas = { x = 6.5, y = 0.5, rate = 20 }, empties = true, feeds = { { x = 9.5, y = 4.5, items = { "coal", "coal" } } } },
    { name = "PlasticPlantBelt of the chain", blueprint = "PlasticPlantBelt", x = -30, y = -20, gas = { x = 6.5, y = 0.5, rate = 20 }, empties = true, feeds = { { x = 9.5, y = 4.5, items = { "coal", "coal" } } },
      belts = { { -1, 0, "south" }, { -1, 1, "south" }, { -1, 2, "south" }, { -1, 3, "south" }, { -1, 4, "south" }, { -1, 5, "south" },
                { -1, 6, "south" }, { -1, 7, "south" }, { -1, 8, "south" }, { -1, 9, "south" }, { -1, 10, "south" }, { -1, 11, "south" },
                { -1, 12, "south" }, { -1, 13, "south" }, { -1, 14, "south" }, { -1, 15, "south" }, { -1, 16, "south" }, { -1, 17, "east" } } },
    { name = "LowDensityLine of the chain", blueprint = "LowDensityLine", x = -30, y = -12, drain = { x = 8.5, y = 11.5 },
      feeds = { { x = 0.5, y = 4.5, items = { "copper-plate", "copper-plate" } } } },
  } },
  -- utility science (of it the order builds BatteryPlant), the plates of the batteries from chests. The fluid comes into a pipe the script puts outside the blueprint's port
  { name = "yellow", research = "mining-productivity-1", ticks = 72000, sites = {
    { name = "BatteryPlant", blueprint = "BatteryPlant", x = -38, y = -38,
      gas = { x = -0.5, y = 5.5, rate = 12, fluid = "sulfuric-acid" } },
    -- a copy right after it, its acid by the pipe of the first alone; the batteries of both leave by its end
    { name = "BatteryPlant copy", blueprint = "BatteryPlant", x = -34, y = -38, drain = { x = 3.5, y = 6.5 } },
    { name = "UtilityScienceLine", blueprint = "UtilityScienceLine", x = -34, y = -20, pole = { x = -1.5, y = 5.5 },
      gas = { x = -0.5, y = 10.5, rate = 5, fluid = "lubricant" },
      feeds = { { x = 0.5, y = 0.5, items = { "battery", "battery" } },
                { x = 0.5, y = 1.5, items = { "electronic-circuit", "electronic-circuit" } },
                { x = 0.5, y = 2.5, items = { "engine-unit", "engine-unit" } },
                { x = 0.5, y = 11.5, items = { "processing-unit", "processing-unit" } },
                { x = 0.5, y = 12.5, items = { "low-density-structure", "low-density-structure" } } } },
    { name = "UtilityScienceLine copy", blueprint = "UtilityScienceLine", x = -23, y = -20, pole = { x = 13.5, y = 5.5 } },
    -- from the plates: an engine line and a battery plant on the science line's belts, as rule connect_belts would join them
    { name = "BatteryPlant of the chain", blueprint = "BatteryPlant", x = 10, y = -2,
      gas = { x = -0.5, y = 5.5, rate = 12, fluid = "sulfuric-acid" },
      belts = { { 4, 6, "south" }, { 4, 7, "south" }, { 4, 8, "south" }, { 4, 9, "south" }, { 4, 10, "south" }, { 4, 11, "south" }, { 4, 12, "east" } } },
    { name = "EngineLine of the chain", blueprint = "EngineLine", x = 1, y = 6,
      feeds = { { x = 0.5, y = 0.5, items = { "iron-plate", "iron-plate" } } }, belts = { { 12, 6, "east" }, { 13, 6, "east" } } },
    { name = "UtilityScienceLine of the chain", blueprint = "UtilityScienceLine", x = 15, y = 10, pole = { x = 13.5, y = 5.5 },
      gas = { x = -0.5, y = 10.5, rate = 5, fluid = "lubricant" },
      feeds = { { x = 0.5, y = 1.5, items = { "electronic-circuit", "electronic-circuit" } },
                { x = 0.5, y = 11.5, items = { "processing-unit", "processing-unit" } },
                { x = 0.5, y = 12.5, items = { "low-density-structure", "low-density-structure" } } } },
  } },
  -- power rows: water at the pump, coal on the belt's head, nothing in the boilers or their inserters at first, and a
  -- load of half as much again as the engines can give; tails = what carries the row on, each at the end of the last
  { name = "power", research = "mining-productivity-1", ticks = 36000, sites = {
    { name = "SteamPowerRow8", blueprint = "SteamPowerRow8", x = -38, y = -38, tails = {} },
    { name = "SteamPowerRow8 and a tail", blueprint = "SteamPowerRow8", x = 4, y = -38, tails = { "SteamPowerTail8" } },
    -- as the order has it: the opening's row of three boilers and three engines carried on
    { name = "SteamPowerRow and a tail of 8", blueprint = "SteamPowerRow", x = -22, y = -16, tails = { "SteamPowerTail8" } },
    { name = "SteamPowerRow4", blueprint = "SteamPowerRow4", x = 4, y = -16, tails = {} },
    -- the longest line C.ROW_BOILERS lets stand on one pump and one belt: 24 boilers, 48 engines
    { name = "SteamPowerRow8 and five tails", blueprint = "SteamPowerRow8", x = 23, y = 0,
      tails = { "SteamPowerTail8", "SteamPowerTail8", "SteamPowerTail8", "SteamPowerTail8", "SteamPowerTail8" } },
    { name = "SteamPowerRow8 and a tail of 4", blueprint = "SteamPowerRow8", x = -20, y = 18, tails = { "SteamPowerTail4" } },
  } },
  -- the same turned and mirrored
  { name = "power-turned", research = "mining-productivity-1", ticks = 18000, sites = {
    { name = "turned 1", blueprint = "SteamPowerRow8", orient = { turns = 1 }, x = -34, y = -10, tails = { "SteamPowerTail8" } },
    { name = "turned 2", blueprint = "SteamPowerRow8", orient = { turns = 2 }, x = -14, y = -36, tails = { "SteamPowerTail8" } },
    { name = "turned 3", blueprint = "SteamPowerRow8", orient = { turns = 3 }, x = 20, y = -10, tails = { "SteamPowerTail8" } },
    { name = "mirrored", blueprint = "SteamPowerRow8", orient = { turns = 0, mirror = true }, x = -12, y = -4, tails = { "SteamPowerTail8" } },
  } },
}

if AIMOD_SCIENCE_PHASE then -- (run-headless.ps1 -Phase)
  local wanted = {}
  for _, phase in ipairs(PHASES) do if phase.name == AIMOD_SCIENCE_PHASE then wanted[1] = phase end end
  if not wanted[1] then error("no phase " .. AIMOD_SCIENCE_PHASE) end
  PHASES = wanted
end

local RocketRun = require 'tests/lib/rocket_run'

local state = { index = 0, sites = {} }

local function say(text) log("[test] " .. text) end
local function fail(text)
  state.failed = true
  say("SCIENCE FAIL: " .. text)
end

local STATUS = {}
for name, value in pairs(defines.entity_status) do STATUS[value] = name end
local function status_name(entity)
  local s = entity.status
  return s and STATUS[s] or "nil"
end

local function fmt(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. t[k] end
  return table.concat(out, " ")
end

-- The stages of the order that build `name`: "R17 x3 (electric-mining-drill)", and the counts per stage.
local function stages_of(name)
  local found = {}
  for _, stage in ipairs(MilestoneGoalTask.stages("base", "rocket-silo")) do
    local n = 0
    for _, list in ipairs({ stage.build or {}, stage.fill or {} }) do
      for _, b in ipairs(list) do if b == name then n = n + 1 end end
    end
    if n > 0 then found[#found + 1] = { id = stage.key, n = n, milestone = stage.milestone } end -- key: the id, or "<milestone>/<place>"
  end
  return found
end

local function build(spec)
  local surface = Lab.surface()
  local source = spec.variant and BlueprintLibrary.variants(spec.blueprint)[spec.variant] or BlueprintLibrary.get(spec.blueprint)
  if not source then fail(spec.name .. ": no such blueprint " .. spec.blueprint) return nil end
  local blueprint = source:instantiate()
  for _, building in ipairs(blueprint.buildings) do
    local args = { name = building.type, force = "player",
      position = { spec.x + building.position.x, spec.y + building.position.y }, direction = building.direction,
      type = building.belt_end } -- (an underground belt: "input" or "output")
    if building.recipe then args.recipe = building.recipe end
    if building.belt_end then args.type = building.belt_end end -- (an underground belt's)
    building.entity = surface.create_entity(args)
    if not building.entity then
      fail(spec.name .. ": no entity " .. building.type .. " at " .. building.position.x .. ", " .. building.position.y)
      return nil
    end
    if building.bar then building.entity.get_inventory(defines.inventory.chest).set_bar(building.bar + 1) end
    if building.recipe and building.entity.type == "assembling-machine" and not building.entity.get_recipe() then
      building.entity.set_recipe(building.recipe)
    end
  end
  -- the furnaces of the iron column the blueprint stands against (`shared`): the column builds them, so they are
  -- not in `buildings`; the harness puts them where the blueprint says the column's are (Plan:attach checks this)
  blueprint.hosted = {}
  for _, shared in ipairs(blueprint.shared_buildings or {}) do
    local entity = surface.create_entity{ name = shared.type, force = "player",
      position = { spec.x + shared.position.x, spec.y + shared.position.y } }
    if not entity then fail(spec.name .. ": no entity " .. shared.type .. " of the column") return nil end
    blueprint.hosted[#blueprint.hosted + 1] = entity
  end
  return blueprint
end

-- an electric energy interface beside one of the blueprint's poles, wired to it
local function power(blueprint)
  local surface = Lab.surface()
  for _, building in ipairs(blueprint.buildings) do
    if building.type == "small-electric-pole" then
      local at = building.entity.position
      for r = 2, 4 do
        for dx = -r, r do
          for dy = -r, r do
            local where = { name = "electric-energy-interface", force = "player", position = { at.x + dx, at.y + dy } }
            if surface.can_place_entity(where) then
              local source = surface.create_entity(where)
              if source.is_connected_to_electric_network() then
                source.power_production = 5000000 / 60
                return true
              end
              source.destroy()
            end
          end
        end
      end
    end
  end
  return false
end

-- (poles all inside the blueprint reach no interface: one more pole beside it, as the bot's line of poles would come)
local function pole_beside(spec)
  if spec.pole then Lab.entity("small-electric-pole", { spec.x + spec.pole.x, spec.y + spec.pole.y }) end
end

-- the refineries' crafts and what the machines and tanks hold, a line every 5 minutes
local function watch_oil(site, minute)
  local made, most, tanks = 0, 0, {}
  for _, m in ipairs(site.machines) do
    if m.entity.name == "oil-refinery" then made, most = made + m.entity.products_finished, most + 60 end
  end
  for _, tank in ipairs(site.tanks) do
    local fluid = tank.get_fluid(1)
    if fluid then tanks[fluid.name] = string.format("%.0f%%", 100 * fluid.amount / tank.get_fluid_capacity(1)) end
  end
  local out = {}
  for fluid, n in pairs(site.taken) do out[fluid] = string.format("%.1f", (n - (site.taken_before[fluid] or 0)) / 300) end
  site.taken_before = {}
  for fluid, n in pairs(site.taken) do site.taken_before[fluid] = n end
  site.log[#site.log + 1] = string.format("  to minute %d: refineries made %d in 5 minutes (%d at full work); out a second %s; tanks %s",
    minute, made - site.made_before, most, fmt(out), fmt(tanks))
  site.made_before = made
end

-- the belt at a place, plain or the mouth of an underground one
local function belt_at(x, y)
  return Lab.surface().find_entity("transport-belt", { x, y }) or Lab.surface().find_entity("underground-belt", { x, y })
end

-- a power row and its tails, each with its anchor on the boiler of the row furthest from the pump, as
-- BuildBlueprintTask:findAtTail puts it, and a load on their network
local function make_power_site(spec)
  local surface = Lab.surface()
  local orient = spec.orient and { turns = spec.orient.turns, mirror = spec.orient.mirror or false }
  local row = BlueprintLibrary.get(spec.blueprint, orient)
  for _, tile in ipairs(row.geometry) do
    if tile.tile == "water" then Lab.water(spec.x + tile.position.x, spec.y + tile.position.y) end
  end
  local site = { spec = spec, labs = {}, machines = {}, furnaces = {}, smelters = {}, drills = {}, feeds = {}, chests = {},
    drained = {}, drains = {}, kept = {}, filled = {}, sinks = {}, tanks = {}, taken = {}, engines = {}, boilers = {}, samples = 0, sum = 0 }
  local pump, last, pole
  local function add(name, x, y)
    local blueprint = BlueprintLibrary.get(name, orient):instantiate()
    for _, building in ipairs(blueprint.buildings) do
      local where = { name = building.type, force = "player", direction = building.direction,
        position = { x + building.position.x, y + building.position.y } }
      if not surface.can_place_entity(where) then fail(spec.name .. ": no room for " .. building.type .. " of " .. name) end
      local entity = surface.create_entity(where)
      if not entity then return fail(spec.name .. ": no entity " .. building.type) end
      if building.type == "offshore-pump" then pump = entity
      elseif building.type == "small-electric-pole" then pole = entity
      elseif building.type == "steam-engine" then site.engines[#site.engines + 1] = { entity = entity, full = 0, least = math.huge }
      elseif building.type == "boiler" then site.boilers[#site.boilers + 1] = entity end
    end
    return blueprint
  end
  local blueprint = add(spec.blueprint, spec.x, spec.y)
  local head = blueprint.buildings[blueprint.ports[1].index].position
  site.feeds[1] = { belt = surface.find_entity("transport-belt", { spec.x + head.x, spec.y + head.y }), items = { "coal", "coal" } }
  for _, name in ipairs(spec.tails) do
    local far = -1
    for _, boiler in ipairs(site.boilers) do
      local p, q = boiler.position, pump.position
      local d = (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2
      if d > far then far, last = d, p end
    end
    local anchor = BlueprintLibrary.get(name, orient).anchors[1].position
    add(name, last.x - anchor.x, last.y - anchor.y)
  end
  site.capacity = #site.engines * site.engines[1].entity.prototype.get_max_power_output() * 60 / 1e6
  local at = pole.position
  for r = 3, 12 do
    for dx = -r, r do for dy = -r, r do
      local where = { name = "electric-energy-interface", force = "player", position = { at.x + dx, at.y + dy } }
      if not site.load and surface.can_place_entity(where) then
        local load = surface.create_entity(where)
        -- (the row's own pole may not reach over the engines: one more pole, as the bot's line would come)
        for _, d in ipairs({ { 0, 2 }, { 0, -2 }, { 2, 0 }, { -2, 0 } }) do
          local p = { name = "small-electric-pole", force = "player", position = { load.position.x + d[1], load.position.y + d[2] } }
          if not load.is_connected_to_electric_network() and surface.can_place_entity(p) then
            local more = surface.create_entity(p)
            if more.electric_network_id ~= pole.electric_network_id then more.destroy() end
          end
        end
        if load.is_connected_to_electric_network() then site.load = load else load.destroy() end
      end
    end end
  end
  if not site.load then fail(spec.name .. ": no place for the load") return nil end
  site.load.power_production = 0
  site.load.power_usage = 1.5 * site.capacity * 1e6 / 60
  site.load.electric_buffer_size = 1.5 * site.capacity * 1e6
  site.load.energy = 0
  for _, engine in ipairs(site.engines) do
    if engine.entity.electric_network_id ~= pole.electric_network_id then fail(spec.name .. ": an engine on another network") end
  end
  site.pole = pole
  return site
end

local WARM = 7200 -- ticks before a power site is measured
local function sample_power(site)
  local now = 0
  for _, engine in ipairs(site.engines) do now = now + engine.entity.energy_generated_last_tick * 60 / 1e6 end
  local age = game.tick - state.start
  if not site.reached and now > 0.999 * site.capacity then site.reached = age end
  if age < WARM then return end
  site.first = site.first or { tick = game.tick, made = site.pole.electric_network_statistics.get_output_count("steam-engine") }
  site.samples, site.sum = site.samples + 1, site.sum + now
  for _, engine in ipairs(site.engines) do
    local mw = engine.entity.energy_generated_last_tick * 60 / 1e6
    engine.least = math.min(engine.least, mw)
    if mw > 0.899 then engine.full = engine.full + 1 end
  end
end

local function finish_power(site)
  local seconds = (game.tick - site.first.tick) / 60
  local made = (site.pole.electric_network_statistics.get_output_count("steam-engine") - site.first.made) / seconds / 1e6
  local full, least = 0, math.huge
  for _, engine in ipairs(site.engines) do
    if engine.full == site.samples then full = full + 1 end
    least = math.min(least, engine.least)
  end
  local cold = 0
  for _, boiler in ipairs(site.boilers) do if boiler.get_fuel_inventory().is_empty() then cold = cold + 1 end end
  say(string.format("  %d boilers, %d engines: %.2f MW by the network's statistics over %.0f s, %.2f MW by the engines, of %.2f at full output and %.2f asked for",
    #site.boilers, #site.engines, made, seconds, site.sum / site.samples, site.capacity, site.load.power_usage * 60 / 1e6))
  say(string.format("  engines at full output in every one of %d samples: %d; the least any gave %.3f MW; full output first reached after %s s; boilers with no coal at the end %d",
    site.samples, full, least, site.reached and math.floor(site.reached / 60) or "never", cold))
  if full < #site.engines then fail(site.spec.name .. ": not every engine at full output") end
end

local function make_site(spec)
  if spec.tails then return make_power_site(spec) end
  if spec.water then
    for x = spec.water[1], spec.water[3] do for y = spec.water[2], spec.water[4] do Lab.water(spec.x + x, spec.y + y) end end
  end
  if spec.ore then
    local o = spec.ore
    for x = o[2], o[4] do for y = o[3], o[5] do
      Lab.surface().create_entity{ name = o[1], position = { spec.x + x + 0.5, spec.y + y + 0.5 }, amount = 100000 }
    end end
  end
  local blueprint = build(spec)
  if not blueprint then return nil end
  for _, belt in ipairs(spec.belts or {}) do -- the line a rule of the bot would lay
    Lab.surface().create_entity{ name = "transport-belt", force = "player", position = { spec.x + belt[1] + 0.5, spec.y + belt[2] + 0.5 },
      direction = defines.direction[belt[3]] }
  end
  for _, p in ipairs(spec.pipes or {}) do Lab.entity("pipe", { spec.x + p[1] + 0.5, spec.y + p[2] + 0.5 }) end
  if spec.port then -- (a second blueprint beside it, on a shore made for it)
    local at = { name = spec.name, blueprint = spec.port.blueprint, x = spec.x + spec.port.x, y = spec.y + spec.port.y }
    for _, tile in ipairs(BlueprintLibrary.get(at.blueprint).geometry) do
      if tile.tile == "water" then Lab.water(at.x + tile.position.x, at.y + tile.position.y) end
    end
    if not build(at) then return nil end
  end
  pole_beside(spec)
  if spec.pole then
    local source = Lab.entity("electric-energy-interface", { spec.x + spec.pole.x - 2, spec.y + spec.pole.y })
    source.power_production = 5000000 / 60
  elseif not power(blueprint) then fail(spec.name .. ": no place for a power source") return nil end
  local drains = {} -- (one tile, or a list of them)
  for _, at in ipairs(spec.drain and (spec.drain.x and { spec.drain } or spec.drain) or {}) do
    drains[#drains + 1] = belt_at(spec.x + at.x, spec.y + at.y)
        or fail(spec.name .. ": no belt to empty at " .. at.x .. ", " .. at.y)
  end
  local site = { drains = drains, spec = spec, labs = {}, machines = {}, furnaces = {}, smelters = {}, drills = {}, feeds = {}, chests = {}, drained = {} }
  site.sinks, site.taken, site.taken_before, site.made_before, site.log, site.tanks = {}, {}, {}, 0, {}, {}
  for _, s in ipairs(spec.sources or {}) do
    Lab.entity("infinity-pipe", { spec.x + s.x, spec.y + s.y }).set_infinity_pipe_filter{ name = s.fluid, percentage = 1, mode = "exactly" }
  end
  for _, d in ipairs(spec.drains or {}) do
    site.sinks[#site.sinks + 1] = { pipe = Lab.entity("pipe", { spec.x + d.x, spec.y + d.y }), fluid = d.fluid, rate = d.rate }
  end
  for _, building in ipairs(blueprint.buildings) do
    if building.type == "storage-tank" then site.tanks[#site.tanks + 1] = building.entity end
  end
  for _, input in ipairs(blueprint.inputs) do
    if input.slot == "chest" then site.chests[#site.chests + 1] = { entity = blueprint.buildings[input.building].entity, item = input.type } end
  end
  if spec.gas then
    local at = { spec.x + spec.gas.x, spec.y + spec.gas.y }
    site.gas = Lab.surface().find_entities_filtered{ type = { "pipe", "pipe-to-ground" }, position = at }[1]
        or Lab.entity("pipe", at) -- (one of the blueprint's, or the end of a line to its port)
  end
  site.filled = {} -- (the chests the blueprint fills)
  for _, output in ipairs(blueprint.outputs) do
    local entity = blueprint.buildings[output.building].entity
    if entity.type == "container" then site.filled[#site.filled + 1] = entity end
  end
  site.kept = {} -- the chests the bot empties: what lies in them at the end
  for _, output in ipairs(blueprint.outputs) do
    if blueprint.buildings[output.building].type == "iron-chest" then
      site.kept[#site.kept + 1] = { entity = blueprint.buildings[output.building].entity, item = output.type, half = 0 }
    end
  end
  for _, building in ipairs(blueprint.buildings) do
    if building.type == "lab" then
      site.labs[#site.labs + 1] = { entity = building.entity, working = 0, samples = 0, held = 0, statuses = {} }
    elseif building.entity.type == "assembling-machine" then
      site.machines[#site.machines + 1] = { entity = building.entity, recipe = building.recipe, statuses = {} }
    elseif building.entity.type == "mining-drill" then
      site.drills[#site.drills + 1] = building.entity
    elseif building.type == "stone-furnace" then
      local list = spec.furnaces and site.furnaces or site.smelters -- (a column's, held full by the script, or at work here)
      list[#list + 1] = building.entity
    end
  end
  for _, entity in ipairs(blueprint.hosted) do
    if entity.type == "furnace" then site.furnaces[#site.furnaces + 1] = entity end
  end
  for _, feed in ipairs(spec.feeds or {}) do
    local belt = belt_at(spec.x + feed.x, spec.y + feed.y)
    if belt then
      site.feeds[#site.feeds + 1] = { belt = belt, items = feed.items, rate = feed.rate, due = 0, lane = 1 }
    else
      fail(spec.name .. ": no belt to feed at " .. feed.x .. ", " .. feed.y)
    end
  end
  return site
end

local function start_phase(phase)
  Lab.reset()
  state.sites = {}
  local force = game.forces.player
  force.research_all_technologies()
  local tech = force.technologies[phase.research]
  if not tech then fail("no technology " .. phase.research) return false end
  tech.researched = false
  force.add_research(phase.research)
  force.laboratory_speed_modifier = 0
  force.laboratory_productivity_bonus = 0
  if phase.bare_inserters then -- (research_all_technologies gives them a bigger hand, which no stage of the order researches)
    force.inserter_stack_size_bonus = 0
    force.bulk_inserter_capacity_bonus = 0
  end
  say("inserter stack bonus " .. force.inserter_stack_size_bonus)
  say(string.format("--- phase %s: research %s, lab speed modifier %s", phase.name, phase.research, force.laboratory_speed_modifier))
  for _, spec in ipairs(phase.sites) do
    local site = make_site(spec)
    if site then state.sites[#state.sites + 1] = site end
  end
  state.start = game.tick
  if phase.rocket then RocketRun.start(say, fail, state.sites) end
  return true
end

local function top_up(entity, item, count)
  local have = entity.get_item_count(item)
  if have < count then entity.insert{ name = item, count = count - have } end
end

-- the second go of a site (`after`), on the tiles the first kept
local function build_after(site)
  local after = site.spec.after
  local blueprint = build{ name = site.spec.name, blueprint = after.blueprint, x = site.spec.x, y = site.spec.y }
  if not blueprint then return end
  for _, m in ipairs(site.machines) do m.entity.set_recipe(after.recipe) m.recipe = after.recipe end
  for _, building in ipairs(blueprint.buildings) do
    if building.type == "storage-tank" then site.tanks[#site.tanks + 1] = building.entity end
    if building.entity.type == "assembling-machine" then
      site.machines[#site.machines + 1] = { entity = building.entity, recipe = building.recipe, statuses = {} }
    end
  end
end

local function feed(site)
  for _, s in ipairs(site.sinks) do
    local there = s.pipe.get_fluid_segment_fluid(1)
    if there then
      site.taken[there.name] = site.taken[there.name] or 0
      local n = math.min(there.amount, (s.rate or math.huge) * 4 / 60)
      if there.name ~= s.fluid then fail(site.spec.name .. ": " .. there.name .. " at the port of " .. s.fluid) end
      site.taken[there.name] = site.taken[there.name] + (s.pipe.remove_fluid_segment_fluid(1, n) or { amount = 0 }).amount
    end
  end
  for _, f in ipairs(site.feeds) do
    if f.belt.valid and f.rate then -- so many a minute, on one lane and the other in turn
      f.due = f.due + f.rate * 4 / 3600
      if f.due >= 1 and f.belt.get_transport_line(f.lane).insert_at_back({ name = f.items[f.lane], count = 1 }) then
        f.due, f.lane = f.due - 1, 3 - f.lane
      end
    elseif f.belt.valid then
      for lane = 1, 2 do
        local line = f.belt.get_transport_line(lane)
        for _ = 1, 2 do line.insert_at_back({ name = f.items[lane], count = 1 }) end
      end
    end
  end
  for _, m in ipairs(site.machines) do
    local items = site.spec.hand and site.spec.hand[m.recipe]
    if items and m.entity.valid then
      for _, item in ipairs(items) do top_up(m.entity, item, 4) end -- what the bot carries
    end
  end
  for _, chest in ipairs(site.chests) do top_up(chest.entity, chest.item, 50) end -- (rule stock_chests)
  if site.spec.empties then -- (the bot at a chest the blueprint fills)
    for _, chest in ipairs(site.filled) do
      for _, c in ipairs(chest.get_inventory(defines.inventory.chest).get_contents()) do
        local key = c.name .. " out of its chest"
        site.drained[key] = (site.drained[key] or 0) + chest.remove_item({ name = c.name, count = c.count })
      end
    end
  end
  for _, belt in ipairs(site.drains) do
    for lane = 1, 2 do
      local line = belt.get_transport_line(lane)
      for _, c in ipairs(line.get_contents()) do
        site.drained[c.name] = (site.drained[c.name] or 0) + line.remove_item({ name = c.name, count = c.count })
      end
    end
  end
  if site.gas then site.gas.insert_fluid{ name = site.spec.gas.fluid or "petroleum-gas", amount = site.spec.gas.rate * 4 / 60 } end
  for _, furnace in ipairs(site.furnaces) do
    if furnace.valid then
      local result = furnace.get_output_inventory()
      if result.get_item_count("iron-plate") < 5 then result.insert{ name = "iron-plate", count = 5 } end
    end
  end
  if site.spec.east_lab and #site.labs > 0 then
    local east = site.labs[1].entity
    for _, lab in ipairs(site.labs) do if lab.entity.position.x > east.position.x then east = lab.entity end end
    for _, pack in ipairs(site.spec.east_lab) do top_up(east, pack, 5) end
  end
end

-- what a site has made and sent off so far, by item: for the rates of the last minutes (`measure`)
local function totals(site)
  local made, left = {}, {}
  for _, m in ipairs(site.machines) do made[m.recipe] = (made[m.recipe] or 0) + m.entity.products_finished end
  for _, furnace in ipairs(site.smelters) do
    local recipe = furnace.get_recipe() or furnace.previous_recipe and furnace.previous_recipe.name
    local name = recipe and (recipe.name or recipe) or "?"
    name = type(name) == "string" and name or name.name
    made[name] = (made[name] or 0) + furnace.products_finished
  end
  for item, n in pairs(site.drained) do left[item] = n end
  return { made = made, left = left }
end

local function rates(now, before, minutes)
  local out = {}
  for k, n in pairs(now) do out[k] = string.format("%.1f", (n - (before[k] or 0)) / minutes) end
  return fmt(out)
end

local function sample(site)
  if site.engines then return sample_power(site) end
  for _, lab in ipairs(site.labs) do
    local s = status_name(lab.entity)
    lab.samples = lab.samples + 1
    lab.statuses[s] = (lab.statuses[s] or 0) + 1
    if s == "working" then lab.working = lab.working + 1 end
    for pack in pairs(PACKS) do lab.held = math.max(lab.held, lab.entity.get_item_count(pack)) end
  end
  for _, m in ipairs(site.machines) do
    local s = status_name(m.entity)
    m.statuses[s] = (m.statuses[s] or 0) + 1
  end
end

-- (what was made by half time: the second half is the pace once the lines are full)
local function half_time(site)
  site.half = {}
  for _, m in ipairs(site.machines) do m.half = m.entity.products_finished end
  for item, n in pairs(site.drained) do site.half[item] = n end
  for _, chest in ipairs(site.kept) do chest.half = chest.entity.get_item_count(chest.item) end
end

local function lane_contents(belt, lane)
  local out = {}
  for _, c in ipairs(belt.get_transport_line(lane).get_contents()) do out[c.name] = c.count end
  return out
end

local function finish_site(site, minutes)
  local spec = site.spec
  local stages = stages_of(spec.blueprint)
  local where = {}
  for _, s in ipairs(stages) do where[#where + 1] = string.format("%s x%d", s.id, s.n) end
  say("=== " .. spec.name .. ": stage " .. (#where > 0 and table.concat(where, ", ") or "none (not in the order)"))
  if site.engines then return finish_power(site) end
  if site.before then
    local now, minutes = totals(site), state.phase.measure
    say(string.format("  last %d minutes, a minute: crafts %s; left by belt %s", minutes, rates(now.made, site.before.made, minutes),
      rates(now.left, site.before.left, minutes)))
    for _, chest in ipairs(site.filled) do say("  chest at the end: " .. chest.get_item_count() .. " of " .. (chest.get_inventory(defines.inventory.chest).get_bar() - 1) .. " open slots") end
  end
  local per_pack, capacity = {}, {}
  for i, m in ipairs(site.machines) do
    local e = m.entity
    say(string.format("  machine %d %s: made %d (%.2f a minute); %s", i, m.recipe or "?", e.products_finished,
      e.products_finished / minutes, (m.half and string.format("second half %.2f a minute; ", (e.products_finished - m.half) * 2 / minutes) or "") .. fmt(m.statuses)) .. (next(e.get_fluid_contents()) and "; holds " .. fmt(e.get_fluid_contents()) or ""))
    if e.products_finished == 0 then fail(spec.name .. ": machine " .. i .. " (" .. tostring(m.recipe) .. ") made nothing") end
    if PACKS[m.recipe] then
      per_pack[m.recipe] = (per_pack[m.recipe] or 0) + e.products_finished / minutes
      -- what the machine makes with nothing in its way: the pack's own recipe at the machine's speed
      capacity[m.recipe] = (capacity[m.recipe] or 0) + 60 * e.crafting_speed / e.get_recipe().energy
    end
  end
  for i, furnace in ipairs(site.smelters) do
    say(string.format("  furnace %d: made %d (%.2f a minute); at the end %s", i, furnace.products_finished,
      furnace.products_finished / minutes, status_name(furnace)))
    if furnace.products_finished == 0 then fail(spec.name .. ": furnace " .. i .. " made nothing") end
  end
  for _, line in ipairs(site.log) do say(line) end
  local drills = {}
  for _, drill in ipairs(site.drills) do drills[status_name(drill)] = (drills[status_name(drill)] or 0) + 1 end
  if next(drills) then say("  drills at the end: " .. fmt(drills)) end
  for item, n in pairs(site.drained) do say(string.format("  left by belt: %s %.1f a minute, second half %.1f", item, n / minutes,
    (n - (site.half and site.half[item] or 0)) * 2 / minutes)) end
  for _, chest in ipairs(site.kept) do
    local n = chest.entity.get_item_count(chest.item)
    say(string.format("  in a chest: %d %s, %.1f a minute, second half %.1f", n, chest.item, n / minutes, (n - chest.half) * 2 / minutes))
  end
  for i, lab in ipairs(site.labs) do
    say(string.format("  lab %d: working %d of %d samples, most packs held %d; %s", i, lab.working, lab.samples, lab.held, fmt(lab.statuses)))
    if lab.working == 0 and not (spec.packs_only and lab.held > 0) then
      fail(spec.name .. ": lab " .. i .. " never worked")
    end
  end
  -- what the copies of the stage make a minute: at the pace measured here (the labs of the site take what they take,
  -- so a machine whose lab is full waits) and at the machines' own speed
  for pack, rate in pairs(per_pack) do
    for _, s in ipairs(stages) do
      say(string.format("  stage %s: %d x %s: %.1f a minute measured, %.1f at full speed", s.id, s.n, pack,
        s.n * rate, s.n * capacity[pack]))
    end
  end
  for _, lane in ipairs(spec.lanes or {}) do
    local belt = Lab.surface().find_entity("transport-belt", { spec.x + lane.x, spec.y + lane.y })
    if not belt then
      fail(spec.name .. ": no belt at " .. lane.label)
    else
      local one, two = lane_contents(belt, 1), lane_contents(belt, 2)
      say("  " .. lane.label .. ": left lane " .. fmt(one) .. "; right lane " .. fmt(two))
      local function kinds(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
      if kinds(one) > 1 or kinds(two) > 1 then fail(spec.name .. ": " .. lane.label .. " mixes items on a lane") end
      if lane.left and (one[lane.left] == nil or kinds(one) ~= 1) then fail(spec.name .. ": " .. lane.label .. " has no " .. lane.left .. " alone on the left lane") end
      if lane.right and (two[lane.right] == nil or kinds(two) ~= 1) then fail(spec.name .. ": " .. lane.label .. " has no " .. lane.right .. " alone on the right lane") end
      if not lane.left and one[RED] and two[RED] then fail(spec.name .. ": " .. lane.label .. ": red packs on both lanes") end
    end
  end
end

script.on_event(defines.events.on_tick, function(event)
  if state.done then return end
  if state.index == 0 or (state.phase and game.tick - state.start >= state.phase.ticks) then
    if state.phase then
      local minutes = state.phase.ticks / 3600
      for _, site in ipairs(state.sites) do
        if site.spec.sources then watch_oil(site, minutes) end
        finish_site(site, minutes)
      end
    end
    state.index = state.index + 1
    state.phase = PHASES[state.index]
    if not state.phase then
      state.done = true
      if state.failed then
        script.finish_test(false)
      else
        say("COMPLETED")
        script.finish_test(true)
      end
      return
    end
    if not start_phase(state.phase) then
      state.done = true
      script.finish_test(false)
      return
    end
    return
  end
  if game.tick - state.start == state.phase.ticks / 2 then
    for _, site in ipairs(state.sites) do half_time(site) end
  end
  if event.tick % 4 == 0 then
    for _, site in ipairs(state.sites) do feed(site) end
  end
  if state.phase.rocket then RocketRun.tick(event.tick - state.start) end
  local ran = game.tick - state.start
  for _, site in ipairs(state.sites) do
    if site.spec.after and ran == site.spec.after.tick then build_after(site) end
    if site.spec.sources and ran % 18000 == 0 and ran > 0 then watch_oil(site, ran / 3600) end
  end
  if state.phase.measure and game.tick - state.start == state.phase.ticks - state.phase.measure * 3600 then
    for _, site in ipairs(state.sites) do site.before = totals(site) end
  end
  if event.tick % 60 == 0 then
    for _, site in ipairs(state.sites) do sample(site) end
  end
end)
