local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- BurnerToFurnace needs iron ore on geometry tiles (0..1, 0..1) and any dry
-- land on (2..3, 0..1); the drill sits at corner + (1, 1), the furnace at
-- corner + (3, 1).
local function iron_spot(x, y)
  Lab.patch("iron-ore", x, y, x + 1, y + 1)
  return { x = x + 0.5, y = y + 0.5 }
end

T.describe("BuildProductionBlockTask:canBuildAtPosition", function()
  local player, task
  T.before_each(function()
    Lab.reset()
    player = Fakes.player{ surface = Lab.surface() }
    task = BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }
  end)

  T.it("accepts a full ore patch on dry land", function()
    T.truthy(task:canBuildAtPosition(player, iron_spot(10, 10)), "can build")
  end)

  T.it("rejects a spot with a required ore tile missing", function()
    Lab.patch("iron-ore", 10, 10, 11, 10) -- only the top row
    T.falsy(task:canBuildAtPosition(player, { x = 10.5, y = 10.5 }), "can build")
  end)

  T.it("rejects water", function()
    local spot = iron_spot(10, 10)
    Lab.water(13, 11)
    T.falsy(task:canBuildAtPosition(player, spot), "can build")
  end)

  T.it("rejects a spot taken by our buildings", function()
    local spot = iron_spot(10, 10)
    Lab.entity("wooden-chest", { 12.5, 10.5 })
    T.falsy(task:canBuildAtPosition(player, spot), "can build")
  end)

  T.it("rejects a spot with a cliff in it", function()
    local spot = iron_spot(10, 10)
    Lab.surface().create_entity{ name = "cliff", position = { 13, 10 }, cliff_orientation = "west-to-east" }
    T.falsy(task:canBuildAtPosition(player, spot), "can build")
  end)

  T.it("doesn't mind other ore next to the drill, under the furnace", function()
    local spot = iron_spot(10, 10)
    Lab.patch("stone", 12, 10, 13, 11)
    T.truthy(task:canBuildAtPosition(player, spot), "can build")
  end)
end)

-- The geometry lists the ore each tile needs, but what a drill really mines
-- is everything in its mining area. These production blocks leave drill tiles out of
-- the geometry on purpose, so only the mining area check can catch the mix.
T.describe("BuildProductionBlockTask: one resource per drill", function()
  local player
  local loose_burner = ProductionBlock:new{ name = "LooseBurner", resource = "iron-ore",
    geometry = { { position = { x = 0, y = 0 }, resource = "iron-ore" } },
    buildings = { { type = "burner-mining-drill", position = { x = 1, y = 1 } } },
    inputs = {}, outputs = {} }
  -- an electric drill is 3x3 but mines 5x5
  local loose_electric = ProductionBlock:new{ name = "LooseElectric", resource = "iron-ore",
    geometry = { { position = { x = 0, y = 0 }, resource = "iron-ore" } },
    buildings = { { type = "electric-mining-drill", position = { x = 1.5, y = 1.5 } } },
    inputs = {}, outputs = {} }
  local function can_build(production_block)
    return BuildProductionBlockTask:new{ production_block = production_block }:canBuildAtPosition(player, { x = 10.5, y = 10.5 })
  end
  T.before_each(function()
    Lab.reset()
    player = Fakes.player{ surface = Lab.surface() }
  end)

  T.it("accepts a drill on its own ore only", function()
    Lab.patch("iron-ore", 10, 10, 11, 11)
    T.truthy(can_build(loose_burner), "can build")
  end)

  T.it("rejects a drill that would also mine another ore", function()
    Lab.patch("iron-ore", 10, 10, 11, 10)
    Lab.ore("stone", 11, 11)
    T.falsy(can_build(loose_burner), "can build")
  end)

  T.it("looks at the whole mining area, not just under the drill", function()
    Lab.patch("iron-ore", 10, 10, 12, 12)
    Lab.ore("copper-ore", 13, 11) -- next to the drill, inside its 5x5 area
    T.falsy(can_build(loose_electric), "copper inside the area")
  end)

  T.it("ignores ore just outside the mining area", function()
    Lab.patch("iron-ore", 10, 10, 12, 12)
    Lab.ore("copper-ore", 14, 11)
    T.truthy(can_build(loose_electric), "copper outside the area")
  end)

  T.it("checks each drill against its own resource", function()
    Lab.patch("coal", 10, 10, 13, 11)
    T.truthy(BuildProductionBlockTask:new{ production_block = BurnerToBurnerBlock }:canBuildAtPosition(player, { x = 10.5, y = 10.5 }), "all coal")
    Lab.surface().find_entities_filtered{ position = { 13.5, 11.5 }, type = "resource" }[1].destroy()
    Lab.ore("iron-ore", 13, 11)
    T.falsy(BuildProductionBlockTask:new{ production_block = BurnerToBurnerBlock }:canBuildAtPosition(player, { x = 10.5, y = 10.5 }), "iron under the 2nd drill")
  end)
end)

T.describe("BuildProductionBlockTask:tick", function()
  local player, manager
  T.before_each(function()
    Lab.reset()
    manager = ResourceManager:new()
    storage.resource_managers[1] = manager
  end)

  T.it("picks the nearest spot", function()
    iron_spot(20, 0)
    iron_spot(5, 0)
    player = Fakes.player{ surface = Lab.surface(), items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local task = BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.same(task.location, { x = 5.5, y = 0.5 }, "location")
  end)

  T.it("puts only the drills on ore", function()
    -- the column FF|DDDD|FF: furnaces at x 0..1 and 6..7, drills on 2..5
    Lab.patch("iron-ore", 12, 0, 15, 3)
    player = Fakes.player{ surface = Lab.surface(), position = { x = 14, y = 2 } }
    local task = BuildProductionBlockTask:new{ production_block = ProductionBlockLibrary.get("IronColumn4") }
    T.same(BuildProductionBlockTask.anchor(task.production_block), { x = 2, y = 0 }, "the first drill's ore")
    T.same(task:findLocation(player), { x = 10.5, y = 0.5 }, "furnaces off the 4x4 patch")
  end)

  T.it("builds next to a production block on the same ore, not where the player is", function()
    Lab.patch("iron-ore", 0, 0, 29, 1)
    local production_block = BurnerToFurnaceBlock:instantiate()
    for _, building in ipairs(production_block.buildings) do
      building.entity = Lab.entity(building.type, { 20 + building.position.x, building.position.y })
    end
    manager:register_source(ProductionBlockResourceSource:new{ production_block = production_block })
    player = Fakes.player{ surface = Lab.surface(), position = { x = 2, y = 0 } }
    local spot = BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }:findLocation(player)
    T.truthy(spot.x >= 14 and spot.x <= 26, "beside the one at 20..23: " .. spot.x)
  end)

  T.it("builds on the grid, then fuels the production block and registers it", function()
    iron_spot(10, 20)
    player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 18 },
      items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local machine = GoalMachine:new()
    local task = BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }
    task:tick{ player = player, machine = machine }

    T.same(Fakes.goal_classes(machine),
      { "BuildBuildingTask", "BuildBuildingTask", "GatherResourceTask", "FuelBuildingTask", "FuelBuildingTask" }, "tasks")
    local goals = Fakes.goals(machine)
    T.same({ goals[1].type, goals[1].position, goals[1].direction },
      { "burner-mining-drill", { x = 11, y = 21 }, defines.direction.east }, "drill")
    T.same({ goals[2].type, goals[2].position }, { "stone-furnace", { x = 13, y = 21 } }, "furnace")
    T.same({ goals[3].type, goals[3].qty }, { "coal", 10 }, "one fuel trip for both buildings")

    T.eq(#manager.sources, 1, "registered sources")
    T.eq(getmetatable(manager.sources[1]), ProductionBlockResourceSource, "source class")
    T.truthy(manager.sources[1].production_block ~= BurnerToFurnaceBlock, "the production block is a private copy")
    T.falsy(task:achieved{ player = player }, "achieved before the buildings stand")
    task.built.buildings[1].entity = Lab.entity("burner-mining-drill", { 11, 21 })
    task.built.buildings[2].entity = Lab.entity("stone-furnace", { 13, 21 })
    T.truthy(task:achieved{ player = player }, "achieved once every building stands")
  end)

  T.it("picks up what was built and tries another spot when a building is missing", function()
    iron_spot(5, 0)
    iron_spot(20, 0)
    player = Fakes.player{ surface = Lab.surface(), items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local task = BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.same(task.location, { x = 5.5, y = 0.5 }, "first spot")
    -- the drill went up, the furnace didn't
    task.built.buildings[1].entity = Lab.entity("burner-mining-drill", { 6, 1 })
    player.inventory.remove{ name = "burner-mining-drill", count = 1 }
    T.falsy(task:achieved{ player = player }, "achieved with a building missing")

    task:tick{ player = player, machine = GoalMachine:new() }
    T.same(player.mined, { "burner-mining-drill" }, "picked up")
    T.eq(player.inventory.get_item_count("burner-mining-drill"), 1, "drill back in the inventory")
    T.eq(#manager.sources, 0, "production block source dropped")
    T.falsy(task.failed, "failed")

    task:tick{ player = player, machine = GoalMachine:new() }
    T.same(task.location, { x = 20.5, y = 0.5 }, "second spot, away from the first")
  end)

  T.it("gives up after three spots and says so at the end", function()
    for _, x in ipairs({ 5, 18, 31 }) do iron_spot(x, 0) end
    player = Fakes.player{ surface = Lab.surface(), items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local task = BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }
    for attempt = 1, 3 do
      task:tick{ player = player, machine = GoalMachine:new() } -- queues the build at a new spot
      T.truthy(task.built, "built queued, attempt " .. attempt)
      task:tick{ player = player, machine = GoalMachine:new() } -- nothing stood up: retry
    end
    T.truthy(task.failed, "failed")
    T.truthy(task:achieved{ player = player }, "achieved (gave up)")
    T.same(storage.failed_goals[1], { "BurnerToFurnace" }, "recorded for the final message")
    T.eq(#player.printed, 1, "one message")
  end)

  T.it("crafts missing buildings first and keeps the spot", function()
    iron_spot(10, 20)
    player = Fakes.player{ surface = Lab.surface(), items = { ["stone-furnace"] = 1 } }
    local machine = GoalMachine:new()
    local task = BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }
    task:tick{ player = player, machine = machine }
    T.same(Fakes.goal_classes(machine), { "CraftRecipeTask" }, "tasks")
    T.eq(Fakes.goals(machine)[1].recipe, "burner-mining-drill", "recipe")
    T.truthy(task.location, "spot kept")
    T.falsy(task:achieved{ player = player }, "achieved")
  end)

  T.it("crafts buildings in the background", function()
    iron_spot(10, 20)
    player = Fakes.player{ surface = Lab.surface(), items = { ["stone-furnace"] = 1 } }
    local machine = GoalMachine:new()
    BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }:tick{ player = player, machine = machine }
    T.truthy(Fakes.goals(machine)[1].background, "background")
  end)

  T.it("counts buildings still in the craft queue and goes to build", function()
    iron_spot(10, 20)
    player = Fakes.player{ surface = Lab.surface(), items = { ["stone-furnace"] = 1 },
      crafting_queue = { { recipe = "burner-mining-drill", count = 1, prerequisite = false } } }
    local machine = GoalMachine:new()
    BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }:tick{ player = player, machine = machine }
    T.eq(Fakes.goal_classes(machine)[1], "BuildBuildingTask", "first task")
  end)

  T.it("gives up with a message when there is no spot", function()
    player = Fakes.player{ surface = Lab.surface() }
    local task = BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task:achieved{ player = player }, "achieved (failed)")
    T.truthy(task.failed, "failed")
    T.eq(#player.printed, 1, "messages")
  end)
end)

T.describe("ProductionBlock", function()
  T.before_each(function() Lab.reset() end)

  -- BurnerToFurnace with real entities: drill on iron ore, furnace next to it
  local function built_furnace_production_block()
    iron_spot(0, 0)
    local production_block = BurnerToFurnaceBlock:instantiate()
    production_block.buildings[1].entity = Lab.entity("burner-mining-drill", { 1, 1 })
    production_block.buildings[2].entity = Lab.entity("stone-furnace", { 3, 1 })
    return production_block
  end

  T.it("instantiate makes independent copies", function()
    local a, b = BurnerToFurnaceBlock:instantiate(), BurnerToFurnaceBlock:instantiate()
    a.buildings[1].entity = "x"
    T.eq(b.buildings[1].entity, nil, "other copy")
    T.eq(BurnerToFurnaceBlock.buildings[1].entity, nil, "definition")
    T.eq(getmetatable(a), ProductionBlock, "class")
  end)

  T.it("is operational only when every building stands", function()
    local production_block = built_furnace_production_block()
    T.truthy(production_block:isOperational(), "all built")
    production_block.buildings[2].entity.destroy()
    T.falsy(production_block:isOperational(), "furnace gone")
  end)

  T.it("counts the furnace's output", function()
    local production_block = built_furnace_production_block()
    production_block.buildings[2].entity.get_output_inventory().insert{ name = "iron-plate", count = 7 }
    T.eq(production_block:outputCount("iron-plate"), 7, "plates")
    T.truthy(production_block:hasOutputAvailable("iron-plate"), "available")
    T.eq(production_block:outputCount("copper-plate"), 0, "copper")
  end)

  T.it("only offers surplus fuel from fuel-slot outputs", function()
    Lab.patch("coal", 0, 0, 3, 1)
    local production_block = BurnerToBurnerBlock:instantiate()
    production_block.buildings[1].entity = Lab.entity("burner-mining-drill", { 1, 1 })
    production_block.buildings[2].entity = Lab.entity("burner-mining-drill", { 3, 1 })
    production_block.buildings[1].entity.get_fuel_inventory().insert{ name = "coal", count = 9 }
    production_block.buildings[2].entity.get_fuel_inventory().insert{ name = "coal", count = 3 }
    T.eq(production_block:outputCount("coal"), 4, "9 - 5 kept, 3 - 5 kept counts as 0")
  end)

  T.it("is starved without fuel and fine with it", function()
    local production_block = built_furnace_production_block()
    T.truthy(production_block:isStarved(), "no fuel")
    for i = 1, 2 do production_block.buildings[i].entity.get_fuel_inventory().insert{ name = "coal", count = 5 } end
    T.falsy(production_block:isStarved(), "fueled")
  end)

  T.it("asks for fuel only where it runs low, gathered in one trip", function()
    local production_block = built_furnace_production_block()
    local tasks = production_block:fuelTasks()
    T.eq(#tasks, 3, "gather + 2 fuel tasks")
    T.same({ tasks[1].type, tasks[1].qty }, { "coal", 10 }, "gather")
    production_block.buildings[1].entity.get_fuel_inventory().insert{ name = "coal", count = 5 }
    tasks = production_block:fuelTasks()
    T.eq(#tasks, 2, "gather + 1 fuel task")
    T.eq(tasks[1].qty, 5, "coal for the furnace only")
  end)
end)
