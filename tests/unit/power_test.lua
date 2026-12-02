local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'
local LIBRARY = require 'blueprints/library'

local function steam_power()
  return Blueprint.parse{ name = "SteamPower", blueprint = LIBRARY.blueprints["steam-power"], resource = "water" }
end

-- A lake at x 10..20, y -10..10, land elsewhere.
local function lake()
  local tiles = {}
  for x = 10, 20 do
    for y = -10, 10 do tiles[#tiles + 1] = { name = "water", position = { x, y } } end
  end
  Lab.surface().set_tiles(tiles)
end

-- The production block's buildings placed at `location` the way BuildProductionBlockTask does.
local function place(production_block, location)
  local corner = { x = math.floor(location.x), y = math.floor(location.y) }
  local placed = {}
  for i, building in ipairs(production_block.buildings) do
    local entity = Lab.surface().create_entity{ name = building.type, force = game.forces.player,
      position = { corner.x + building.position.x, corner.y + building.position.y },
      direction = building.direction or defines.direction.north }
    building.entity = entity
    placed[building.type] = entity
  end
  return placed
end

local function neighbour_names(entity)
  local names = {}
  for _, box in ipairs(entity.fluidbox_neighbours or {}) do
    for _, other in ipairs(box) do names[other.name] = true end
  end
  return names
end

T.describe("A power production block from a blueprint", function()
  T.it("needs water in front of its pump, fuels the boiler and makes no items", function()
    local data, problem, checks = steam_power()
    T.truthy(data, tostring(problem))
    T.same(checks.errors, {}, "errors")
    T.same(checks.warnings, {}, "warnings")
    T.truthy(data.power, "a power production block")
    T.same(data.outputs, {}, "no outputs")
    T.same(data.inputs, { { building = 1, type = "coal", slot = "fuel", ongoing = true } }, "the boiler's coal")
    local water, shore = 0, 0
    for _, tile in ipairs(data.geometry) do
      if tile.tile == "water" then water = water + 1 end
      if tile.shore then shore = shore + 1 end
    end
    T.truthy(water >= 1, "water tiles: " .. water)
    T.truthy(shore >= 1, "the pump's tiles: " .. shore)
  end)
end)

T.describe("Building power by the water", function()
  local player
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    lake()
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
  end)

  T.it("finds a spot on the shore, and the game connects pump, boiler and engine", function()
    local production_block = ProductionBlockLibrary.get("SteamPower"):instantiate()
    local location = BuildProductionBlockTask:new{ production_block = production_block }:findLocation(player)
    T.truthy(location, "a spot")
    local placed = place(production_block, location)
    for _, building in ipairs(production_block.buildings) do T.truthy(building.entity, building.type .. " placed") end
    T.truthy(neighbour_names(placed["offshore-pump"])["boiler"], "pump -> boiler")
    T.truthy(neighbour_names(placed["boiler"])["steam-engine"], "boiler -> engine")
    local id = placed["small-electric-pole"].electric_network_id
    T.truthy(id, "a network")
    T.eq(placed["steam-engine"].electric_network_id, id, "the engine on it")
    T.eq(placed["lab"].electric_network_id, id, "the lab on it")
  end)
end)

T.describe("ResearchTask", function()
  local force, saved
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    force = game.forces.player
    saved = {}
    for _, name in ipairs({ "steam-power", "electronics", "automation-science-pack" }) do
      saved[name] = force.technologies[name].researched
      force.technologies[name].researched = true
    end
  end)
  local function restore()
    force.cancel_current_research()
    force.research_queue = {}
    for name, researched in pairs(saved) do force.technologies[name].researched = researched end
  end

  T.it("knows the packs the electric mining drill takes", function()
    T.same(ResearchTask.packs_left(force, force.technologies["electric-mining-drill"]),
      { ["automation-science-pack"] = 25 }, "packs")
    restore()
  end)

  T.it("queues the research and carries packs into the lab", function()
    local lab = Lab.entity("lab", { 3, 3 })
    local player = Fakes.player{ surface = Lab.surface(), items = { ["automation-science-pack"] = 10 } }
    local machine = GoalMachine:new()
    local task = ResearchTask:new{ tech = "electric-mining-drill" }
    machine:pushSingle(task)
    task:tick{ player = player, machine = machine }
    local queued = force.current_research and force.current_research.name
    T.eq(queued, "electric-mining-drill", "being researched")
    T.eq(lab.get_inventory(defines.inventory.lab_input).get_item_count("automation-science-pack"), 10, "in the lab")
    T.eq(player.get_main_inventory().get_item_count("automation-science-pack"), 0, "out of the inventory")
    T.falsy(task:achieved{ player = player }, "15 more to bring")
    restore()
  end)

  T.it("crafts packs when it has too few", function()
    Lab.entity("lab", { 3, 3 })
    local player = Fakes.player{ surface = Lab.surface() }
    local machine = GoalMachine:new()
    local task = ResearchTask:new{ tech = "electric-mining-drill" }
    machine:pushSingle(task)
    task:tick{ player = player, machine = machine }
    local top = Fakes.goals(machine)[1]
    T.same({ getmetatable(top) == GatherResourceTask, top.type, top.qty }, { true, "automation-science-pack", 10 }, "a batch")
    restore()
  end)
end)
