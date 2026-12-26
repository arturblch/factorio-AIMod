local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'
local LIBRARY = require 'blueprints/library'

local function steam_power()
  return BlueprintString.parse{ name = "SteamPower", blueprint = LIBRARY.blueprints["steam-power"], resource = "water" }
end

-- A lake at x 10..20, y -10..10, land elsewhere.
local function lake()
  local tiles = {}
  for x = 10, 20 do
    for y = -10, 10 do tiles[#tiles + 1] = { name = "water", position = { x, y } } end
  end
  Lab.surface().set_tiles(tiles)
end

-- The blueprint's buildings placed at `location` the way BuildBlueprintTask does.
local function place(blueprint, location)
  local corner = { x = math.floor(location.x), y = math.floor(location.y) }
  local placed = {}
  for i, building in ipairs(blueprint.buildings) do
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

T.describe("A power blueprint from a blueprint", function()
  T.it("needs water in front of its pump, fuels the boiler and makes no items", function()
    local data, problem, checks = steam_power()
    T.truthy(data, tostring(problem))
    T.same(checks.errors, {}, "errors")
    T.same(checks.warnings, {}, "warnings")
    T.truthy(data.power, "a power blueprint")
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
    local blueprint = BlueprintLibrary.get("SteamPower"):instantiate()
    local location = BuildBlueprintTask:new{ blueprint = blueprint }:findLocation(player)
    T.truthy(location, "a spot")
    local placed = place(blueprint, location)
    for _, building in ipairs(blueprint.buildings) do T.truthy(building.entity, building.type .. " placed") end
    T.truthy(neighbour_names(placed["offshore-pump"])["boiler"], "pump -> boiler")
    T.truthy(neighbour_names(placed["boiler"])["steam-engine"], "boiler -> engine")
    local id = placed["small-electric-pole"].electric_network_id
    T.truthy(id, "a network")
    T.eq(placed["steam-engine"].electric_network_id, id, "the engine on it")
    T.eq(placed["lab"].electric_network_id, id, "the lab on it")
  end)

  T.it("looks on round the start when no water is near the character", function()
    -- the lake is 30 tiles east of the start, 330 from the character
    local away = Fakes.player{ surface = Lab.surface(), position = { x = -300, y = 0 } }
    local location = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("SteamPower"):instantiate() }
      :findLocation(away)
    T.truthy(location and location.x > 0, "a spot at the lake")
  end)

  T.it("takes a pump spot by the tile rules alone, a tree on its edge being the bot's to clear", function()
    local blueprint = BlueprintLibrary.get("SteamPower"):instantiate()
    local location = BuildBlueprintTask:new{ blueprint = blueprint }:findLocation(player)
    local pump
    for _, b in ipairs(blueprint.buildings) do if b.type == "offshore-pump" then pump = b end end
    local corner = { x = math.floor(location.x), y = math.floor(location.y) }
    local at = { x = corner.x + pump.position.x, y = corner.y + pump.position.y }
    local dir = pump.direction or defines.direction.north
    T.truthy(BuildBlueprintTask.pump_fits(Lab.surface(), "offshore-pump", at, dir), "the found spot")
    Lab.surface().create_entity{ name = "tree-02-red", position = { at.x - 0.6, at.y } }
    T.falsy(Lab.surface().can_place_entity{ name = "offshore-pump", position = at, direction = dir, force = "player" },
      "the game says no for the tree")
    T.truthy(BuildBlueprintTask.pump_fits(Lab.surface(), "offshore-pump", at, dir), "the tile rules still hold")
    T.falsy(BuildBlueprintTask.pump_fits(Lab.surface(), "offshore-pump", at, (dir + 8) % 16), "facing away from the water: no")
  end)
end)

T.describe("A power row carried on", function()
  local player
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    local tiles = {}
    for x = 30, 38 do
      for y = -12, 12 do tiles[#tiles + 1] = { name = "water", position = { x, y } } end
    end
    Lab.surface().set_tiles(tiles)
    player = Fakes.player{ surface = Lab.surface(), position = { x = 20, y = 0 } }
  end)

  -- The next SteamPowerRow4 (or `name`) of the order: a spot found, built and known to the bot.
  local function build(name)
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get(name or "SteamPowerRow4") }
    local location = task:findLocation(player)
    T.truthy(location, "a spot")
    local blueprint = task.blueprint:instantiate()
    place(blueprint, location)
    for _, building in ipairs(blueprint.buildings) do T.truthy(building.entity, building.type .. " placed") end
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return task.blueprint.name, blueprint
  end

  T.it("is found round the start when no water is near the character", function()
    local away = Fakes.player{ surface = Lab.surface(), position = { x = -300, y = 0 } }
    local location = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("SteamPowerRow4") }:findLocation(away)
    T.truthy(location and location.x > 0, "a spot at the lake")
  end)

  T.it("takes the tail at the free end of a standing row, with no pump, on the same water and wires", function()
    local first, row = build()
    local second, tail = build()
    T.same({ first, second }, { "SteamPowerRow4", "SteamPowerTail4" })
    local pole
    for i, building in ipairs(row.buildings) do
      if building.type == "small-electric-pole" then pole = row:entity(i) end
    end
    for i, building in ipairs(tail.buildings) do
      T.truthy(building.type ~= "offshore-pump", "no pump")
      local entity = tail:entity(i)
      if building.type == "boiler" then
        local fed = false
        for _, box in ipairs(entity.fluidbox_neighbours) do
          for _, other in ipairs(box) do fed = fed or other.name == "boiler" end
        end
        T.truthy(fed, "water from the boiler beside it")
      elseif building.type == "steam-engine" then
        T.eq(entity.electric_network_id, pole.electric_network_id, "on the network of the row")
      end
    end
  end)

  T.it("two engines a boiler: every engine on steam and wires, and either kind of row carried on by either", function()
    for _, pair in ipairs({ { "SteamPowerRow8", "SteamPowerRow8" }, { "SteamPowerRow", "SteamPowerRow8" }, { "SteamPowerRow4", "SteamPowerRow8" }, { "SteamPowerRow8", "SteamPowerRow4" } }) do
      Lab.reset()
      storage.resource_managers[1] = ResourceManager:new()
      local tiles = {}
      for x = 30, 38 do for y = -12, 12 do tiles[#tiles + 1] = { name = "water", position = { x, y } } end end
      Lab.surface().set_tiles(tiles)
      local what = pair[1] .. " then " .. pair[2]
      build(pair[1])
      local second = build(pair[2])
      T.eq(second, BlueprintLibrary.get(pair[2]).tail, what)
      local id
      for _, engine in ipairs(Lab.surface().find_entities_filtered{ name = "steam-engine" }) do
        id = id or engine.electric_network_id
        T.truthy(id, what .. ": an engine on a network")
        T.eq(engine.electric_network_id, id, what .. ": one network")
        local names = neighbour_names(engine)
        T.truthy(names["boiler"] or names["pipe"], what .. ": steam from a boiler or the engine before it")
      end
    end
  end)

  T.it("starts a new row once the row is as long as one may be", function()
    local rows = Floorplan.C.ROW_BOILERS / 4
    local names, expected = {}, { "SteamPowerRow4" }
    for i = 1, rows + 1 do names[i] = (build()) end
    for i = 2, rows do expected[i] = "SteamPowerTail4" end
    expected[rows + 1] = "SteamPowerRow4"
    T.same(names, expected)
  end)

  T.it("is planned so: the second row of the order stands at the end of the first", function()
    local stages = { { key = "A", build = { "SteamPowerRow4" } }, { key = "B", build = { "SteamPowerRow4" } } }
    local map = SiteMap.scan(Lab.surface(), game.forces.player, { x0 = -40, y0 = -40, x1 = 39, y1 = 39 })
    local P = Floorplan.new{ map = map, stages = stages, library = BlueprintLibrary.get, seed = 1, landing = { 0, 0 } }
    local stats = P:place_all()
    T.eq(stats.placed, 2, "both placed")
    local a, b = P.cell["A#1"], P.cell["B#1"]
    T.same({ a.tail or false, b.tail or false, b.bp.name }, { false, true, "SteamPowerTail4" })
  end)

  T.it("is planned away from the base: the nearest shore would send the line back across it", function()
    local stages = { { key = "A", build = { "SteamPowerRow" } }, { key = "B", build = { "SteamPowerRow4" } } }
    -- (the same lake on a map of land only: the lab surface is too small for a whole line)
    local map = SiteMap.new{ x0 = -90, y0 = -90, x1 = 89, y1 = 89 }
    for x = 30, 38 do
      for y = -12, 12 do map.water[SiteMap.key(x, y)] = true end
    end
    local P = Floorplan.new{ map = map, stages = stages, library = BlueprintLibrary.get, seed = 1, landing = { 0, 0 } }
    P:place_all()
    local a, b = P.cell["A#1"], P.cell["B#1"]
    T.truthy(a.at and b.at and b.tail, "both placed, the second as a tail")
    local pump
    for _, p in ipairs(a.shape.parts) do
      if p.water then pump = { x = a.at.x + p.x0 + 0.5, y = a.at.y + p.y0 + 0.5 } end
    end
    for _, cell in ipairs({ a, b }) do
      for _, building in ipairs(cell.bp.buildings) do
        if building.type == "boiler" then
          local dx, dy = cell.at.x + building.position.x - pump.x, cell.at.y + building.position.y - pump.y
          T.truthy(dx * pump.x + dy * pump.y > 0, "boiler beyond the pump: " .. dx .. ", " .. dy)
        end
      end
    end
  end)

  T.it("carries on a row that is turned otherwise than the base", function()
    local turned = BlueprintLibrary.get("SteamPowerRow4", { turns = 1, mirror = false })
    local task = BuildBlueprintTask:new{ blueprint = turned }
    local location = task:findLocation(player)
    T.truthy(location, "a spot for the turned row")
    local row = task.blueprint:instantiate()
    place(row, location)
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = row })
    local name, tail = build()
    T.eq(name, "SteamPowerTail4", "the tail")
    T.eq(tail.buildings[1].direction, row.buildings[1].direction, "turned as the row")
  end)
end)

-- 2026-12-26: a tail's coal belt ran one tile past its last inserter, onto the iron belt of the engine block (seed 4)
T.describe("The end of a power row's coal belt", function()
  local STEP = { [defines.direction.north] = { 0, -1 }, [defines.direction.east] = { 1, 0 },
    [defines.direction.south] = { 0, 1 }, [defines.direction.west] = { -1, 0 } }
  local KEPT = { "SteamPowerRow", "SteamPowerRow4", "SteamPowerRow8", "SteamPowerTail4", "SteamPowerTail8" }

  -- A plan of `rows` (their names in the order) on land with no water but what the first row's pump needs, the first
  -- turned by `orient`, each later one put at its end by Plan:append; more stages after them.
  local function line(rows, orient, more)
    local stages = {}
    for i, name in ipairs(rows) do stages[i] = { key = "R" .. i, build = { name } } end
    for _, stage in ipairs(more or {}) do stages[#stages + 1] = stage end
    local map = SiteMap.new{ x0 = -90, y0 = -90, x1 = 89, y1 = 89 }
    local P = Floorplan.new{ map = map, stages = stages, library = BlueprintLibrary.get, seed = 1, landing = { 0, 0 } }
    local first = P.cell["R1#1"]
    P:turn(first, orient)
    first.at = { x = 0, y = 0 }
    for _, p in ipairs(first.shape.parts) do
      for _, w in ipairs(p.water or {}) do map.water[SiteMap.key(w.x, w.y)] = true end
    end
    P:put(first)
    for i = 2, #rows do
      local cell = P.cell["R" .. i .. "#1"]
      T.truthy(P:append(cell), rows[i] .. " " .. i .. " finds the end, " .. Orientation.key(orient))
      P:put(cell)
      T.truthy(cell.res.ok, "and stands there")
    end
    return P, map
  end
  -- The tile cell `c` keeps past its belt: x, y.
  local function kept(c)
    for _, p in ipairs(c.shape.parts) do if p.kept then return c.at.x + p.x0, c.at.y + p.y0 end end
  end

  T.it("is the belt under the last inserter, and one tile past it is kept, not built", function()
    for _, name in ipairs(KEPT) do
      for _, orient in ipairs(Orientation.all(0)) do
        local what = name .. " " .. Orientation.key(orient)
        local row = BlueprintLibrary.get(name, orient)
        T.eq(#row.reserved, 1, what .. ": one tile kept")
        T.eq(row.reserved[1].type, "transport-belt", what)
        local last = row.buildings[1]
        for _, b in ipairs(row.buildings) do if b.type == "transport-belt" then last = b end end
        local step = STEP[last.direction or defines.direction.north]
        T.same({ last.position.x + step[1], last.position.y + step[2] }, { row.reserved[1].position.x, row.reserved[1].position.y }, what .. ": ahead of the end")
        local taken = false
        for _, input in ipairs(row.inputs) do taken = taken or (input.via and row.buildings[input.via] == last) end
        T.truthy(taken, what .. ": a boiler's inserter takes off the last belt")
      end
    end
  end)

  T.it("goes on through one tail and two with no gap, any way round", function()
    for _, orient in ipairs(Orientation.all(0)) do
      for _, rows in ipairs({ { "SteamPowerRow8", "SteamPowerRow8", "SteamPowerRow8" }, { "SteamPowerRow", "SteamPowerRow4" },
          { "SteamPowerRow4", "SteamPowerRow8", "SteamPowerRow4" }, { "SteamPowerRow", "SteamPowerRow8" } }) do
        local what = table.concat(rows, ", ") .. " " .. Orientation.key(orient)
        local P = line(rows, orient)
        local belts, count, x, y = {}, 0, nil, nil
        for _, c in ipairs(P.cells) do
          for i, b in ipairs(c.bp.buildings) do
            if b.type == "transport-belt" then
              local bx, by = math.floor(c.at.x + b.position.x), math.floor(c.at.y + b.position.y)
              T.falsy(belts[bx .. "," .. by], what .. ": two belts on a tile")
              belts[bx .. "," .. by] = b.direction or defines.direction.north
              count = count + 1
              if c == P.cells[1] and i == c.bp.ports[1].index then x, y = bx, by end
            end
          end
        end
        local walked = 0
        while belts[x .. "," .. y] do
          local step = STEP[belts[x .. "," .. y]]
          walked, x, y = walked + 1, x + step[1], y + step[2]
        end
        T.eq(walked, count, what .. ": from the head over every belt")
        T.same({ x, y }, { kept(P.cells[#P.cells]) }, what .. ": to the tile the last one keeps")
      end
    end
  end)

  T.it("keeps that tile from other blocks and lines, and lets the tail's first belt alone onto it", function()
    local P, map = line({ "SteamPowerRow8" }, { turns = 0, mirror = false },
      { { key = "G", build = { "GearAssembler" } }, { key = "T", build = { "SteamPowerRow8" } } })
    local row, gears, tail = P.cell["R1#1"], P.cell["G#1"], P.cell["T#1"]
    local x, y = kept(row)
    -- (every spot of the gear block with a building on the tile and none on the row's own)
    local part = gears.shape.parts[1]
    local X, Y = x - part.x1, y - part.y0
    T.falsy(P:check(gears, X, Y).ok, "another block")
    T.truthy(map:closed({ o = gears, t = gears, from = 1, till = math.huge }, x, y), "a line")
    P:take(row)
    T.truthy(P:check(gears, X, Y).ok, "free with the row gone")
    P:put(row)
    -- a tail goes on it at the row's end, not where it carries on nothing
    T.truthy(P:append(tail), "the tail")
    T.truthy(P:check(tail, tail.at.x, tail.at.y).ok)
    local tx, ty = tail.at.x, tail.at.y
    row.bp = setmetatable({ buildings = {} }, { __index = row.bp })
    T.falsy(P:check(tail, tx, ty).ok, "no boiler of the row at its anchor: refused")
  end)

  T.it("keeps it in the game too once the row is built, but for a tail", function()
    local saved = storage.floorplan
    local fp = { cells = { row = { from = 1, kept = { SiteMap.key(5, 5) }, x = 0, y = 0 }, tail = { from = 2, tail = true, x = 0, y = 0 } },
      nets = {}, stage_index = {}, reserved = { [SiteMap.key(5, 5)] = { { id = "row", from = 1 } }, [SiteMap.key(4, 5)] = { { id = "row", from = 1 } } } }
    storage.floorplan = { [1] = fp }
    local player = { index = 1 }
    Floorplan.built(player, "row")
    local got = { Floorplan.held_by(player, 4, 5, "other", 3) or false, Floorplan.held_by(player, 5, 5, "other", 3) or false,
      Floorplan.held_by(player, 5, 5, "tail", 2, { joint = "5,5" }) or false, Floorplan.held_by(player, 5, 5, "tail", 2, { joint = "6,5" }) or false,
      Floorplan.avoid(player)(5, 5) }
    storage.floorplan = saved
    T.same(got, { false, "row", false, "row", true })
  end)

  T.it("lets the bot build the planned row, and the planned tail with its first belt on the kept tile", function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    local tiles = {}
    for x = 30, 38 do for y = -12, 12 do tiles[#tiles + 1] = { name = "water", position = { x, y } } end end
    Lab.surface().set_tiles(tiles)
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 20, y = 0 } }
    local stages, chunks, when, plan, order = MilestoneGoalTask.stages, Floorplan.CHUNKS, FloorplanRule.when, storage.floorplan, storage.floorplan_order
    local boilers = Floorplan.C.ROW_BOILERS
    -- (the lab surface is too small for a whole line of 24, but along its edge)
    FloorplanRule.when, Floorplan.CHUNKS, Floorplan.C.ROW_BOILERS = nil, 1, 8
    MilestoneGoalTask.stages = function()
      return { { key = "A", build = { "SteamPowerRow4" } }, { key = "B", build = { "SteamPowerRow4" } } }
    end
    local ok, why = pcall(function()
      storage.floorplan = nil
      Floorplan.compute(player, "test")
      local fp = Floorplan.get(player)
      T.truthy(fp.cells["B#1"] and fp.cells["B#1"].tail, "the second is a tail")
      for _, slot in ipairs({ "A#1", "B#1" }) do
        local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("SteamPowerRow4"), slot = slot }
        local location = task:findLocation(player)
        T.same({ location and math.floor(location.x), location and math.floor(location.y) }, { fp.cells[slot].x, fp.cells[slot].y }, slot .. " where planned")
        T.eq(task.blueprint.name, slot == "A#1" and "SteamPowerRow4" or "SteamPowerTail4")
        local blueprint = task.blueprint:instantiate()
        place(blueprint, location)
        storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
        Floorplan.built(player, slot)
      end
    end)
    MilestoneGoalTask.stages, Floorplan.CHUNKS, FloorplanRule.when, storage.floorplan, storage.floorplan_order = stages, chunks, when, plan, order
    Floorplan.C.ROW_BOILERS = boilers
    if not ok then error(why, 0) end
  end)
end)

T.describe("Placing a turned building", function()
  T.it("takes its collision box turned with it", function()
    local box = PlaceBuildingTask.box(prototypes.entity["boiler"], defines.direction.east)
    T.truthy(box.right_bottom.y - box.left_top.y > box.right_bottom.x - box.left_top.x, "taller than wide")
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
