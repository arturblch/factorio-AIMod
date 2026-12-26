local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

T.describe("Drill columns and furnace blocks", function()
  local manager

  T.before_each(function()
    Lab.reset()
    manager = ResourceManager:new()
    storage.resource_managers[1] = manager
    storage.belt_tries, storage.connect_belts_check = nil, nil
  end)

  -- a blueprint of the library standing with its tile (0, 0) at (x, y)
  local function stand(name, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    for _, building in ipairs(blueprint.buildings) do
      if building.type == "electric-mining-drill" then
        building.skipped = true
      else
        building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
          position = { x + building.position.x, y + building.position.y }, direction = building.direction,
          type = building.belt_end }
      end
    end
    manager:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return blueprint
  end

  T.it("read the ports of the two", function()
    local column, furnaces = BlueprintLibrary.get("IronDrills"), BlueprintLibrary.get("IronFurnaces")
    T.eq(column.buildings[column.port_out].type, "transport-belt")
    T.eq(furnaces.buildings[furnaces.port_in].type, "transport-belt")
    T.truthy(furnaces:productionRate("iron-plate") > 0, "furnaces, fed by their line")
  end)

  T.it("put every plate of the merged block on the one belt", function()
    local plain, merged = BlueprintLibrary.get("IronFurnaces"), BlueprintLibrary.get("IronFurnacesMerged")
    local function count(blueprint, type)
      local n = 0
      for _, building in ipairs(blueprint.buildings) do if building.type == type then n = n + 1 end end
      return n
    end
    T.eq(count(plain, "wooden-chest"), 3, "the plain block fills chests with the west plates")
    T.eq(count(merged, "wooden-chest"), 0, "the merged one has none")
    T.eq(count(merged, "stone-furnace"), 12, "twelve, six rows of two")
    T.eq(merged.buildings[merged.port_in].type, "transport-belt", "the ore comes in at the head")
    local head = merged.buildings[merged.port_in]
    T.same({ head.position.x, head.position.y }, { 6.5, 0.5 }, "the ore feeder, east of the belt: its west lane stays for coal")
    T.eq(#merged.ports, 2, "ore in, plates out; the fixture takes no coal")
    local out = merged.buildings[merged.port_out]
    T.eq(out.type, "transport-belt", "the plates leave by a belt end")
    T.same({ out.position.x, out.position.y }, { 10.5, 13.5 }, "the south end of the plate belt, below where the second belt joins it (block-local tiles)")
    T.eq(#merged.outputs, 0, "nothing for the bot to take, all plates go on the belt")
    T.truthy(merged.port_out ~= merged.port_in, "the plates leave elsewhere than the ore comes in")
  end)

  -- a plan kept in a save may hold a path from before the router stopped crossing itself
  T.it("take no planned path that comes to a tile twice", function()
    local player = Fakes.player{ surface = Lab.surface() }
    T.truthy(ConnectBelts.planned_path(player, { tiles = { { 0, 0, 1, "b" }, { 1, 0, 1, "b" } } }), "a plain one")
    T.eq(ConnectBelts.planned_path(player, { tiles = { { 0, 0, 1, "b" }, { 1, 0, 1, "b" }, { 0, 0, 2, "b" } } }), nil)
  end)

  T.it("are joined by a belt where none runs between them", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local column = stand("IronDrills", -20, -20)
    local furnaces = stand("IronFurnaces", 0, 8)
    T.truthy(ConnectBelts.when(player), "apart")
    local tasks = ConnectBelts:run{ player = player }
    T.eq(getmetatable(tasks[1]), LayBeltTask)
    local head = furnaces:entity(furnaces.port_in)
    T.eq(tasks[1].path[#tasks[1].path].direction, head.direction, "into the head")
    for _, step in ipairs(tasks[1].path) do
      Lab.surface().create_entity{ name = "transport-belt", force = "player", position = step.position,
        direction = step.direction }
    end
    T.truthy(ConnectBelts.reaches(column:entity(column.port_out), head), "the items get there")
    storage.connect_belts_check = nil
    T.falsy(ConnectBelts.when(player), "joined")
  end)
end)

T.describe("Plates from the furnace blocks to the assemblers", function()
  local manager

  T.before_each(function()
    Lab.reset()
    manager = ResourceManager:new()
    storage.resource_managers[1] = manager
    storage.belt_tries, storage.connect_belts_check = nil, nil
  end)

  local function stand(name, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
        position = { x + building.position.x, y + building.position.y }, direction = building.direction }
    end
    manager:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return blueprint
  end

  local function lay(tasks)
    for _, step in ipairs(tasks[1].path) do
      Lab.surface().create_entity{ name = "transport-belt", force = "player", position = step.position,
        direction = step.direction }
    end
    storage.connect_belts_check = nil
  end

  T.it("joins an item of takes_from to that blueprint's end only, the other items to any", function()
    local pack = BlueprintLibrary.get("ProductionScienceLine")
    T.same(pack.takes_from, { ["advanced-circuit"] = "ModuleLine" })
    local function fits(name, item) return ConnectBelts.fits({ name = name }, { blueprint = pack, item = item }) end
    T.eq(fits("AdvCircuitLine", "advanced-circuit"), false)
    T.eq(fits("BlueScienceLine2", "advanced-circuit"), false)
    T.eq(fits("ModuleLine", "advanced-circuit"), true)
    T.eq(fits("SteelFurnaceLine", "steel-plate"), true)
  end)

  T.it("a furnace block takes ore at one belt and sends plates from another", function()
    local furnaces = BlueprintLibrary.get("IronFurnaces")
    T.truthy(furnaces.port_in ~= furnaces.port_out, "two belts")
    T.eq(furnaces.buildings[furnaces.port_in].position.x, furnaces.buildings[1].position.x, "the ore belt's head")
    T.truthy(furnaces.buildings[furnaces.port_out].position.x > furnaces.buildings[furnaces.port_in].position.x,
      "the plate belt's end, east")
    local chests = 0
    for _, output in ipairs(furnaces.outputs) do
      if output.type == "iron-plate" then chests = chests + 1 end
    end
    T.eq(chests, 3, "the west furnaces' plates still go into chests")
  end)

  T.it("an assembler takes plates from a belt past it and sends the rest on", function()
    local gears = BlueprintLibrary.get("GearAssembler")
    T.eq(gears.takes, "iron-plate")
    T.truthy(gears.port_in and gears.port_out and gears.port_in ~= gears.port_out, "head and end")
    T.same(gears.inputs, { { building = 1, type = "iron-plate", slot = "input", line = true } },
      "carried by hand only while no line brings them")
  end)

  T.it("puts an assembler at the end of the plate belt, in line with it", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
    local furnaces = stand("IronFurnaces", 0, 0)
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("GearAssembler") }
    local position = task:findLocation(player)
    T.truthy(position, "a spot")
    local corner = { x = math.floor(position.x), y = math.floor(position.y) }
    local head = task.blueprint.buildings[task.blueprint.port_in]
    local tile = ConnectBelts.beside(furnaces:entity(furnaces.port_out), 1)
    T.same({ corner.x + head.position.x, corner.y + head.position.y }, { tile.x + 0.5, tile.y + 0.5 },
      "its head right after the furnaces' end")
    stand("GearAssembler", corner.x, corner.y)
    T.eq(ConnectBelts.pair(player), nil, "joined with no line to lay")
  end)

  T.it("builds nothing on the tile a line is to run from", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
    local furnaces = stand("IronFurnaces", 0, 0)
    local tile = ConnectBelts.beside(furnaces:entity(furnaces.port_out), 1)
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("LabRow") }
    T.truthy(task:onPortTile(player, { x = tile.x + 0.5, y = tile.y + 0.5 }), "the plate belt's way on")
    T.falsy(task:onPortTile(player, { x = tile.x + 5.5, y = tile.y + 0.5 }), "elsewhere")
  end)

  T.it("joins no assemblers until plates come from a furnace block, then in a chain from it", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local near = stand("GearAssembler", 0, -30)
    local far = stand("GearAssembler", 0, -50)
    T.eq(ConnectBelts.pair(player), nil, "two machines and no plates: no ring of belts")
    T.falsy(ConnectBelts.fed(player, near), "the bot feeds it")
    stand("IronFurnaces", 0, 0)
    local tasks = ConnectBelts:run{ player = player }
    T.eq(tasks[1].path[#tasks[1].path].direction, near:entity(near.port_in).direction, "into the nearer one's head")
    lay(tasks)
    T.truthy(ConnectBelts.fed(player, near), "a line brings its plates")
    local sender, taker = ConnectBelts.pair(player)
    T.same({ sender.blueprint == near, taker.blueprint == far }, { true, true }, "then on to the next")
    lay({ ConnectBelts:run{ player = player }[1] })
    T.truthy(ConnectBelts.fed(player, far), "fed through the first")
    -- one round of questions shares what it looked up (`seen`), and answers as without
    local seen = {}
    T.same({ ConnectBelts.fed(player, near, nil, seen), ConnectBelts.fed(player, far, nil, seen),
      ConnectBelts.fed(player, near, "iron-plate", seen) }, { true, true, true })
    T.falsy(ConnectBelts.fed(player, far, "copper-plate", seen), "no head takes that")
    T.eq(ConnectBelts.pair(player), nil, "nothing left to join")
  end)
end)

T.describe("Red science at the furnaces of a burner iron column", function()
  local manager

  T.before_each(function()
    Lab.reset()
    manager = ResourceManager:new()
    storage.resource_managers[1] = manager
    storage.belt_tries, storage.connect_belts_check = nil, nil
  end)

  -- an IronColumn4 with its tile (0, 0) at (0, 0), on iron ore
  local function column()
    Lab.patch("iron-ore", 0, 0, 7, 3)
    local blueprint = BlueprintLibrary.get("IronColumn4"):instantiate()
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
        position = { building.position.x, building.position.y }, direction = building.direction }
    end
    manager:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
  end

  T.it("leaves the column's furnaces to it: only copper is carried", function()
    local unit = BlueprintLibrary.get("RedScienceAtColumn")
    T.eq(#BlueprintLibrary.variants("RedScienceAtColumn"), 2, "west and east of the column")
    for _, building in ipairs(unit.buildings) do
      T.truthy(building.type ~= "stone-furnace", "no furnace of its own")
    end
    T.eq(#unit.shared_buildings, 2, "the column's two furnaces")
    local inputs = {}
    for _, input in ipairs(unit.inputs) do
      inputs[#inputs + 1] = unit.buildings[input.building].recipe .. " " .. input.type
    end
    T.same(inputs, { "automation-science-pack copper-plate" }, "the gears from the plates of the furnaces")
    T.same(unit.packs, { "automation-science-pack" })
  end)

  T.it("stands west of the column's west furnaces, on its ore", function()
    column()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = -10, y = 1 } }
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("RedScienceAtColumn") }
    T.same(task:findLocation(player), { x = -11.5, y = 0.5 }, "its furnaces on the column's")
    T.eq(task.blueprint, BlueprintLibrary.variants("RedScienceAtColumn")[1], "the west layout")
  end)

  T.it("goes east of the column when the west is taken", function()
    column()
    Lab.entity("wooden-chest", { -5.5, 1.5 })
    local player = Fakes.player{ surface = Lab.surface(), position = { x = -10, y = 1 } }
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("RedScienceAtColumn") }
    T.same(task:findLocation(player), { x = 6.5, y = 0.5 }, "its furnaces on the east ones")
    T.eq(task.blueprint, BlueprintLibrary.variants("RedScienceAtColumn")[2], "the east layout")
  end)

  T.it("finds no spot with no column", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = -10, y = 1 } }
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("RedScienceAtColumn") }
    T.eq(task:findLocation(player), nil)
  end)
end)
