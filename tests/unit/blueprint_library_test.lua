local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'
local LIBRARY = require 'blueprints/library'

-- BurnerToFurnace needs iron ore on geometry tiles (0..1, 0..1) and any dry
-- land on (2..3, 0..1); the drill sits at corner + (1, 1), the furnace at
-- corner + (3, 1).
local function iron_spot(x, y)
  Lab.patch("iron-ore", x, y, x + 1, y + 1)
  return { x = x + 0.5, y = y + 0.5 }
end

T.describe("BuildBlueprintTask:canBuildAtPosition", function()
  local player, task
  T.before_each(function()
    Lab.reset()
    player = Fakes.player{ surface = Lab.surface() }
    task = BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }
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
-- is everything in its mining area. These blueprints leave drill tiles out of
-- the geometry on purpose, so only the mining area check can catch the mix.
T.describe("BuildBlueprintTask: one resource per drill", function()
  local player
  local loose_burner = Blueprint:new{ name = "LooseBurner", resource = "iron-ore",
    geometry = { { position = { x = 0, y = 0 }, resource = "iron-ore" } },
    buildings = { { type = "burner-mining-drill", position = { x = 1, y = 1 } } },
    inputs = {}, outputs = {} }
  -- an electric drill is 3x3 but mines 5x5
  local loose_electric = Blueprint:new{ name = "LooseElectric", resource = "iron-ore",
    geometry = { { position = { x = 0, y = 0 }, resource = "iron-ore" } },
    buildings = { { type = "electric-mining-drill", position = { x = 1.5, y = 1.5 } } },
    inputs = {}, outputs = {} }
  local function can_build(blueprint)
    return BuildBlueprintTask:new{ blueprint = blueprint }:canBuildAtPosition(player, { x = 10.5, y = 10.5 })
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
    T.truthy(BuildBlueprintTask:new{ blueprint = BurnerToBurnerBlueprint }:canBuildAtPosition(player, { x = 10.5, y = 10.5 }), "all coal")
    Lab.surface().find_entities_filtered{ position = { 13.5, 11.5 }, type = "resource" }[1].destroy()
    Lab.ore("iron-ore", 13, 11)
    T.falsy(BuildBlueprintTask:new{ blueprint = BurnerToBurnerBlueprint }:canBuildAtPosition(player, { x = 10.5, y = 10.5 }), "iron under the 2nd drill")
  end)
end)

T.describe("BuildBlueprintTask:tick", function()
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
    local task = BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.same(task.location, { x = 5.5, y = 0.5 }, "location")
  end)

  T.it("puts only the drills on ore", function()
    -- the column FF|DDDD|FF: furnaces at x 0..1 and 6..7, drills on 2..5
    Lab.patch("iron-ore", 12, 0, 15, 3)
    player = Fakes.player{ surface = Lab.surface(), position = { x = 14, y = 2 } }
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("IronColumn4") }
    T.same(BuildBlueprintTask.anchor(task.blueprint), { x = 2, y = 0 }, "the first drill's ore")
    T.same(task:findLocation(player), { x = 10.5, y = 0.5 }, "furnaces off the 4x4 patch")
  end)

  T.it("builds next to a blueprint on the same ore, not where the player is", function()
    Lab.patch("iron-ore", 0, 0, 29, 1)
    local blueprint = BurnerToFurnaceBlueprint:instantiate()
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.entity(building.type, { 20 + building.position.x, building.position.y })
    end
    manager:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    player = Fakes.player{ surface = Lab.surface(), position = { x = 2, y = 0 } }
    local spot = BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }:findLocation(player)
    T.truthy(spot.x >= 14 and spot.x <= 26, "beside the one at 20..23: " .. spot.x)
  end)

  T.it("builds on the grid, then fuels the blueprint and registers it", function()
    iron_spot(10, 20)
    player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 18 },
      items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local machine = GoalMachine:new()
    local task = BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }
    task:tick{ player = player, machine = machine }

    T.same(Fakes.goal_classes(machine),
      { "BuildBuildingTask", "BuildBuildingTask", "GatherResourceTask", "FuelBuildingTask", "FuelBuildingTask" }, "tasks")
    local goals = Fakes.goals(machine)
    T.same({ goals[1].type, goals[1].position, goals[1].direction },
      { "burner-mining-drill", { x = 11, y = 21 }, defines.direction.east }, "drill")
    T.same({ goals[2].type, goals[2].position }, { "stone-furnace", { x = 13, y = 21 } }, "furnace")
    T.same({ goals[3].type, goals[3].qty }, { "coal", 10 }, "one fuel trip for both buildings")

    T.eq(#manager.sources, 1, "registered sources")
    T.eq(getmetatable(manager.sources[1]), BlueprintResourceSource, "source class")
    T.truthy(manager.sources[1].blueprint ~= BurnerToFurnaceBlueprint, "the blueprint is a private copy")
    T.falsy(task:achieved{ player = player }, "achieved before the buildings stand")
    task.built.buildings[1].entity = Lab.entity("burner-mining-drill", { 11, 21 })
    task.built.buildings[2].entity = Lab.entity("stone-furnace", { 13, 21 })
    T.truthy(task:achieved{ player = player }, "achieved once every building stands")
  end)

  T.it("places what is missing again where the blueprint stands", function()
    iron_spot(5, 0)
    player = Fakes.player{ surface = Lab.surface(), items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local task = BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }
    task:tick{ player = player, machine = GoalMachine:new() }
    task.built.buildings[1].entity = Lab.entity("burner-mining-drill", { 6, 1 })
    player.inventory.remove{ name = "burner-mining-drill", count = 1 }

    local machine = GoalMachine:new()
    task:tick{ player = player, machine = machine }
    T.same(Fakes.goal_classes(machine), { "BuildBuildingTask" }, "only the missing one")
    T.same({ Fakes.goals(machine)[1].type, Fakes.goals(machine)[1].position }, { "stone-furnace", { x = 8, y = 1 } },
      "on its own tile")
    T.eq(#(player.mined or {}), 0, "nothing picked up")
    T.same(task.location, { x = 5.5, y = 0.5 }, "the spot kept")
    task.built.buildings[2].entity = Lab.entity("stone-furnace", { 8, 1 })
    T.truthy(task:achieved{ player = player }, "done")
  end)

  T.it("crafts what a missing building lacks before placing it again", function()
    iron_spot(5, 0)
    player = Fakes.player{ surface = Lab.surface(), items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local task = BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }
    task:tick{ player = player, machine = GoalMachine:new() }
    task.built.buildings[1].entity = Lab.entity("burner-mining-drill", { 6, 1 })
    player.inventory.remove{ name = "burner-mining-drill", count = 1 }
    player.inventory.remove{ name = "stone-furnace", count = 1 }
    local machine = GoalMachine:new()
    task:tick{ player = player, machine = machine }
    T.same(Fakes.goal_classes(machine), { "CraftRecipeTask" }, "tasks")
    T.eq(task.repairs, nil, "not a round yet")
  end)

  T.it("picks up what was built and tries another spot when a building stays missing", function()
    iron_spot(5, 0)
    iron_spot(20, 0)
    player = Fakes.player{ surface = Lab.surface(), items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local task = BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.same(task.location, { x = 5.5, y = 0.5 }, "first spot")
    -- the drill went up, the furnace didn't
    task.built.buildings[1].entity = Lab.entity("burner-mining-drill", { 6, 1 })
    player.inventory.remove{ name = "burner-mining-drill", count = 1 }
    T.falsy(task:achieved{ player = player }, "achieved with a building missing")

    for _ = 1, 2 do task:tick{ player = player, machine = GoalMachine:new() } end -- placed again, twice
    task:tick{ player = player, machine = GoalMachine:new() }
    T.same(player.mined, { "burner-mining-drill" }, "picked up")
    T.eq(player.inventory.get_item_count("burner-mining-drill"), 1, "drill back in the inventory")
    T.eq(#manager.sources, 0, "blueprint source dropped")
    T.falsy(task.failed, "failed")

    task:tick{ player = player, machine = GoalMachine:new() }
    T.same(task.location, { x = 20.5, y = 0.5 }, "second spot, away from the first")
  end)

  T.it("gives up after three spots and says so at the end", function()
    for _, x in ipairs({ 5, 18, 31 }) do iron_spot(x, 0) end
    player = Fakes.player{ surface = Lab.surface(), items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local task = BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }
    for attempt = 1, 3 do
      task:tick{ player = player, machine = GoalMachine:new() } -- queues the build at a new spot
      T.truthy(task.built, "built queued, attempt " .. attempt)
      -- nothing stood up: placed again twice, then another spot
      for _ = 1, 3 do task:tick{ player = player, machine = GoalMachine:new() } end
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
    local task = BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }
    task:tick{ player = player, machine = machine }
    T.same(Fakes.goal_classes(machine), { "CraftRecipeTask" }, "tasks")
    T.eq(Fakes.goals(machine)[1].recipe, "burner-mining-drill", "recipe")
    T.truthy(task.location, "spot kept")
    T.falsy(task:achieved{ player = player }, "achieved")
  end)

  T.it("crafts the drill before the furnace, which the drill would use up", function()
    iron_spot(10, 20)
    player = Fakes.player{ surface = Lab.surface() }
    local machine = GoalMachine:new()
    BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }:tick{ player = player, machine = machine }
    local recipes = {}
    for i, task in ipairs(Fakes.goals(machine)) do recipes[i] = task.recipe end
    T.same(recipes, { "burner-mining-drill", "stone-furnace" })
    T.same(BuildBlueprintTask.craft_order{ ["stone-furnace"] = 1, ["burner-mining-drill"] = 1, ["wooden-chest"] = 1 },
      { "burner-mining-drill", "wooden-chest", "stone-furnace" }, "the ingredient last, the rest by name")
  end)

  T.it("crafts buildings in the background", function()
    iron_spot(10, 20)
    player = Fakes.player{ surface = Lab.surface(), items = { ["stone-furnace"] = 1 } }
    local machine = GoalMachine:new()
    BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }:tick{ player = player, machine = machine }
    T.truthy(Fakes.goals(machine)[1].background, "background")
  end)

  T.it("counts buildings still in the craft queue and goes to build", function()
    iron_spot(10, 20)
    player = Fakes.player{ surface = Lab.surface(), items = { ["stone-furnace"] = 1 },
      crafting_queue = { { recipe = "burner-mining-drill", count = 1, prerequisite = false } } }
    local machine = GoalMachine:new()
    BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }:tick{ player = player, machine = machine }
    T.eq(Fakes.goal_classes(machine)[1], "BuildBuildingTask", "first task")
  end)

  T.it("gives up with a message when there is no spot", function()
    player = Fakes.player{ surface = Lab.surface() }
    local task = BuildBlueprintTask:new{ blueprint = BurnerToFurnaceBlueprint }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task:achieved{ player = player }, "achieved (failed)")
    T.truthy(task.failed, "failed")
    T.eq(#player.printed, 1, "messages")
  end)
end)

T.describe("Blueprint", function()
  T.before_each(function() Lab.reset() end)

  -- BurnerToFurnace with real entities: drill on iron ore, furnace next to it
  local function built_furnace_blueprint()
    iron_spot(0, 0)
    local blueprint = BurnerToFurnaceBlueprint:instantiate()
    blueprint.buildings[1].entity = Lab.entity("burner-mining-drill", { 1, 1 })
    blueprint.buildings[2].entity = Lab.entity("stone-furnace", { 3, 1 })
    return blueprint
  end

  T.it("instantiate makes independent copies", function()
    local a, b = BurnerToFurnaceBlueprint:instantiate(), BurnerToFurnaceBlueprint:instantiate()
    a.buildings[1].entity = "x"
    T.eq(b.buildings[1].entity, nil, "other copy")
    T.eq(BurnerToFurnaceBlueprint.buildings[1].entity, nil, "definition")
    T.eq(getmetatable(a), Blueprint, "class")
  end)

  T.it("is operational only when every building stands", function()
    local blueprint = built_furnace_blueprint()
    T.truthy(blueprint:isOperational(), "all built")
    blueprint.buildings[2].entity.destroy()
    T.falsy(blueprint:isOperational(), "furnace gone")
  end)

  T.it("counts the furnace's output", function()
    local blueprint = built_furnace_blueprint()
    blueprint.buildings[2].entity.get_output_inventory().insert{ name = "iron-plate", count = 7 }
    T.eq(blueprint:outputCount("iron-plate"), 7, "plates")
    T.truthy(blueprint:hasOutputAvailable("iron-plate"), "available")
    T.eq(blueprint:outputCount("copper-plate"), 0, "copper")
  end)

  T.it("only offers surplus fuel from fuel-slot outputs", function()
    Lab.patch("coal", 0, 0, 3, 1)
    local blueprint = BurnerToBurnerBlueprint:instantiate()
    blueprint.buildings[1].entity = Lab.entity("burner-mining-drill", { 1, 1 })
    blueprint.buildings[2].entity = Lab.entity("burner-mining-drill", { 3, 1 })
    blueprint.buildings[1].entity.get_fuel_inventory().insert{ name = "coal", count = 9 }
    blueprint.buildings[2].entity.get_fuel_inventory().insert{ name = "coal", count = 3 }
    T.eq(blueprint:outputCount("coal"), 4, "9 - 5 kept, 3 - 5 kept counts as 0")
  end)

  T.it("is starved without fuel and fine with it", function()
    local blueprint = built_furnace_blueprint()
    T.truthy(blueprint:isStarved(), "no fuel")
    for i = 1, 2 do blueprint.buildings[i].entity.get_fuel_inventory().insert{ name = "coal", count = 5 } end
    T.falsy(blueprint:isStarved(), "fueled")
  end)

  T.it("asks for fuel only where it runs low, gathered in one trip", function()
    local blueprint = built_furnace_blueprint()
    local tasks = blueprint:fuelTasks()
    T.eq(#tasks, 3, "gather + 2 fuel tasks")
    T.same({ tasks[1].type, tasks[1].qty }, { "coal", 10 }, "gather")
    blueprint.buildings[1].entity.get_fuel_inventory().insert{ name = "coal", count = 5 }
    tasks = blueprint:fuelTasks()
    T.eq(#tasks, 2, "gather + 1 fuel task")
    T.eq(tasks[1].qty, 5, "coal for the furnace only")
  end)
end)

-- A belt of a block that runs out into an empty tile gives what it carries to any line laid there later: the
-- furnace blocks' ore went onto the coal lines through them so (2026-12-10).
T.describe("belt ends of the library", function()
  local STEP = {[defines.direction.north]={0, -1}, [defines.direction.east]={1, 0}, [defines.direction.south]={0, 1},
    [defines.direction.west]={-1, 0}}

  T.it("lead into a building or are a port", function()
    local open = {}
    for _, entry in ipairs(LIBRARY.entries) do
      -- (not the tests' own; a power row's coal belt is carried on by its tail)
      local blueprint = not entry.test and entry.resource ~= "water" and BlueprintLibrary.get(entry.name)
      if blueprint then
        local owner, out = {}, {}
        local function tiles(b)
          return BlueprintString.footprint(prototypes.entity[b.type], b.position, b.direction or defines.direction.north)
        end
        for _, b in ipairs(blueprint.buildings) do
          local t = tiles(b)
          for x = t.x0, t.x1 do for y = t.y0, t.y1 do owner[x .. "," .. y] = true end end
        end
        for _, port in ipairs(blueprint.ports or {}) do
          if port.kind == "out" then out[port.index] = true end
        end
        for i, b in ipairs(blueprint.buildings) do
          local kind = prototypes.entity[b.type].type
          if not out[i] and (kind == "transport-belt" or kind == "splitter"
              or (kind == "underground-belt" and b.belt_end ~= "input")) then
            local t, step = tiles(b), STEP[b.direction or defines.direction.north]
            for x = t.x0, t.x1 do
              for y = t.y0, t.y1 do
                if not owner[(x + step[1]) .. "," .. (y + step[2])] then
                  open[#open + 1] = entry.name .. " " .. x .. "," .. y
                end
              end
            end
          end
        end
      end
    end
    T.eq(table.concat(open, "; "), "")
  end)
end)

T.describe("SteelFurnaces", function()
  T.it("takes iron plates and coal off two belts, passes both on, and keeps its steel", function()
    local blueprint = BlueprintLibrary.get("SteelFurnaces")
    local ports = {}
    for _, port in ipairs(blueprint.ports) do ports[#ports + 1] = port.kind .. " " .. port.item end
    table.sort(ports)
    T.eq(table.concat(ports, ", "), "in coal, in iron-plate, out coal, out iron-plate")
    T.eq(blueprint.outputs[1].type, "steel-plate")
    T.eq(blueprint.outputs[1].slot, "output")
    T.truthy(math.abs(blueprint:portRate("in", "iron-plate") - 4 * 5 / 16) < 1e-9, "four furnaces' iron")
    T.eq(blueprint:portRate("out", "iron-plate"), nil, "what it passes on is not made here")
  end)
end)

local function ports_of(blueprint)
  local ports = {}
  for _, port in ipairs(blueprint.ports or {}) do ports[#ports + 1] = port.kind .. " " .. port.item end
  table.sort(ports)
  return table.concat(ports, ", ")
end
local function count(blueprint, type)
  local n = 0
  for _, building in ipairs(blueprint.buildings) do
    if building.type == type then n = n + 1 end
  end
  return n
end

T.describe("SteelSmelter", function()
  T.it("smelts its own ore: six iron furnaces, a belt of plates, six steel furnaces, coal on two belts", function()
    local smelter = BlueprintLibrary.get("SteelSmelter")
    T.truthy(smelter, "listed")
    T.same(BlueprintLibrary.checks("SteelSmelter").errors, {}, "errors")
    -- ore and coal in, coal on (to the next block); no plate leaves it
    T.eq(ports_of(smelter), "in coal, in iron-ore, out coal")
    T.eq(count(smelter, "stone-furnace"), 12, "six of iron, six of steel")
    T.eq(count(smelter, "splitter"), 1, "the coal's one belt made two")
    T.eq(count(smelter, "inserter"), 6 * 4 + 3, "four in each pair, the coal onto the ore belt and onto the plate belt, the chest's")
    T.eq(count(smelter, "wooden-chest"), 1, "the steel ends in a chest")
  end)

  T.it("puts its steel on a belt that ends in a chest, for the bot", function()
    local smelter = BlueprintLibrary.get("SteelSmelter")
    T.eq(#smelter.outputs, 1, "the chest, not the furnaces: their steel goes on the belt")
    local output = smelter.outputs[1]
    T.eq(output.type, "steel-plate")
    T.eq(output.slot, "output")
    T.eq(smelter.buildings[output.building].type, "wooden-chest", "indices follow the buildings")
  end)

  T.it("is built with its own drills; the second iron line is a plain one with no ground kept", function()
    local stage = {}
    for _, section in ipairs(MilestoneGoalTask.ORDERS.base) do
      for _, s in ipairs(section.stages) do
        for _, name in ipairs(s.build or {}) do stage[name] = s.key end
        for _, name in ipairs(s.fill or {}) do stage[name] = s.key end
      end
    end
    T.eq(stage.SteelSmelter, "steel-1")
    T.eq(stage.SteelDrills, "steel-1")
    T.eq(stage.SteelBay, nil, "no steel off the line's plate belt")
    T.eq(stage.IronFurnaceLineBay, nil)
    T.eq(stage.SteelFurnaces, nil, "not the ones on a belt of their own")
  end)
end)

T.describe("Steel and plastic that leave on belts", function()
  local function position_of(blueprint, kind, item)
    for _, port in ipairs(blueprint.ports) do
      local at = blueprint.buildings[port.index].position
      if port.kind == kind and port.item == item then return at.x .. "," .. at.y end
    end
  end
  local function chest_of(blueprint)
    T.eq(#blueprint.outputs, 1, "one chest for the bot, no machine")
    return blueprint.buildings[blueprint.outputs[1].building], blueprint.outputs[1].type
  end

  T.it("SteelSmelter24: 24 iron and 24 steel furnaces, ore and coal in, steel and coal out", function()
    local smelter = BlueprintLibrary.get("SteelSmelter24")
    local checks = BlueprintLibrary.checks("SteelSmelter24")
    T.same(checks.errors, {}, "errors")
    T.same(checks.warnings, {}, "warnings")
    T.eq(ports_of(smelter), "in coal, in iron-ore, out coal, out steel-plate")
    T.eq(position_of(smelter, "in", "iron-ore"), "10.5,0.5")
    T.eq(position_of(smelter, "in", "coal"), "2.5,0.5")
    T.eq(position_of(smelter, "out", "coal"), "18.5,0.5")
    T.eq(position_of(smelter, "out", "steel-plate"), "10.5,27.5")
    T.eq(count(smelter, "stone-furnace"), 48)
    local chest, item = chest_of(smelter)
    T.eq(chest.type .. " " .. item .. " " .. chest.bar, "wooden-chest steel-plate 4")
  end)

  T.it("SteelFurnaceLine: plates in, 90 steel a minute onto its belt, the coal out of a chest", function()
    local line = BlueprintLibrary.get("SteelFurnaceLine")
    local checks = BlueprintLibrary.checks("SteelFurnaceLine")
    T.same(checks.errors, {}, "errors")
    T.same(checks.warnings, {}, "warnings")
    T.eq(ports_of(line), "in iron-plate, out steel-plate")
    T.eq(position_of(line, "in", "iron-plate"), "4.5,0.5")
    T.eq(position_of(line, "out", "steel-plate"), "0.5,25.5")
    T.eq(#line.inputs, 1, "nothing else for the bot to bring, no furnace to fuel")
    local input = line.inputs[1]
    T.same({ input.slot, input.type, line.buildings[input.building].type }, { "chest", "coal", "iron-chest" })
    T.eq(#input.burns, 24, "the chest's coal reaches every furnace")
    T.eq(count(line, "stone-furnace"), 24)
    T.near(line:portRate("in", "iron-plate"), 7.5, 0.001, "plates a second")
    T.near(line:portRate("out", "steel-plate"), 1.5, 0.001, "steel a second")
    T.eq(#line.outputs, 0, "nothing for the bot to fetch: the steel leaves by belt")
  end)

  -- (2026-12-26) a block of the order, its plastic for the low density structures: the bot's chest gets what it got, on the same ground
  T.it("PlasticPlantBelt: PlasticPlant on the same tiles, with a belt of plastic besides the chest", function()
    local old, new = BlueprintLibrary.get("PlasticPlant"), BlueprintLibrary.get("PlasticPlantBelt")
    local checks = BlueprintLibrary.checks("PlasticPlantBelt")
    T.same(checks.errors, {}, "errors")
    T.same(checks.warnings, {}, "warnings")
    T.eq(ports_of(new), "in coal, out plastic-bar")
    T.eq(position_of(new, "in", "coal"), position_of(old, "in", "coal"))
    T.eq(position_of(new, "out", "plastic-bar"), "0.5,0.5")
    T.eq(new.fluid_in_at, old.fluid_in_at)
    for i, building in ipairs(old.buildings) do
      if building.type ~= "small-electric-pole" then
        T.same({ new.buildings[i].type, new.buildings[i].position, new.buildings[i].direction, new.buildings[i].bar },
          { building.type, building.position, building.direction, building.bar }, "building " .. i)
      end
    end
    T.eq(count(new, "fast-inserter"), 0, "nothing researched later than the plastic")
    T.eq(count(new, "inserter"), 1, "50 a minute onto the belt, beside the 72 of the long-handed one: 122 of the plant's 120")
    local output = new.outputs[1]
    T.same({ #new.outputs, output.type, new.buildings[output.building].type }, { 1, "plastic-bar", "wooden-chest" }, "the bot takes it out of the chest")
  end)

  T.it("PlasticLine, PlasticLine2: coal in, coal and plastic out, the gas at the end of the pipe row", function()
    for name, plants in pairs({ PlasticLine = 1, PlasticLine2 = 2 }) do
      local line = BlueprintLibrary.get(name)
      local checks = BlueprintLibrary.checks(name)
      T.same(checks.errors, {}, name .. " errors")
      -- (the first tiles of the plastic's belt are for what a line's plastic before it brings)
      for _, warning in ipairs(checks.warnings) do T.truthy(warning:find("carries nothing", 1, true), warning) end
      T.eq(ports_of(line), "in coal, out coal, out plastic-bar")
      T.eq(position_of(line, "in", "coal"), "0.5,0.5")
      T.eq(position_of(line, "out", "plastic-bar"), (4 * plants - 0.5) .. ",1.5")
      T.eq(count(line, "chemical-plant"), plants)
      T.eq(line.buildings[line.fluid_in_at].type, "pipe")
      local chest, item = chest_of(line)
      T.eq(chest.type .. " " .. item .. " " .. chest.bar, "wooden-chest plastic-bar 2")
    end
  end)
end)

T.describe("The ground a blueprint keeps for another (reserve, bay_of)", function()
  -- (no entry of the library uses it since 2026-12-18, and the tests may not add entries that stay listed:
  -- "has every listed blueprint" counts them; the mechanism itself is in controllers/blueprints/library.lua)
  T.it("is left out when its host keeps no ground", function()
    BlueprintLibrary.add{name = "OrphanBay", blueprint = "furnace-line24-bay", bay_of = "IronFurnaceLine"}
    T.eq(BlueprintLibrary.get("OrphanBay"), nil, "IronFurnaceLine has no reserve: nothing to stand on")
  end)
end)

T.describe("Pumpjack", function()
  T.it("is one pumpjack with a pole, its middle tile on a well", function()
    local blueprint = BlueprintLibrary.get("Pumpjack")
    T.truthy(blueprint, "listed")
    local on = {}
    for _, tile in ipairs(blueprint.geometry) do
      if tile.resource then on[#on + 1] = tile.resource .. " " .. tile.position.x .. "," .. tile.position.y end
    end
    T.same(on, { "crude-oil 1,1" })
    T.eq(#blueprint.buildings, 2)
    T.truthy(blueprint.powered, "on our power")
    T.eq(#blueprint.outputs, 0, "nothing for the bot to take")
  end)
end)

T.describe("Pumpjack on a map", function()
  T.it("stands with its middle on the nearest well", function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    local well = Lab.ore("crude-oil", 10, 10)
    T.truthy(well, "a well")
    local player = Fakes.player{ surface = Lab.surface() }
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("Pumpjack"):instantiate() }
    local at = task:findLocation(player)
    T.truthy(at, "a spot")
    local pump = task.blueprint.buildings[1].position
    T.same({ math.floor(at.x) + pump.x, math.floor(at.y) + pump.y }, { 10.5, 10.5 })
  end)
end)
