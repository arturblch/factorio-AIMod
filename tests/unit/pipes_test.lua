local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

T.describe("Pipes from a well to the port", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.pipes_laid, storage.pipes_broke, storage.bad_spots, storage.pipes_look = nil, nil, nil, nil
  end)

  local function put(name, x, y, direction)
    return Lab.surface().create_entity{ name = name, position = { x, y }, direction = direction, force = "player" }
  end
  local function laid(path)
    for _, step in ipairs(path) do
      local made = put(step.type or "pipe", step.position.x, step.position.y, step.direction)
      T.truthy(made, "stands at " .. step.position.x .. ", " .. step.position.y)
    end
  end
  local function count(path)
    local n = {}
    for _, step in ipairs(path) do
      local type = step.type or "pipe"
      n[type] = (n[type] or 0) + 1
    end
    return n
  end

  T.it("joins a pumpjack to a tank, mostly underground", function()
    Lab.ore("crude-oil", -30, -20)
    local pumpjack = put("pumpjack", -29.5, -19.5)
    local tank = put("storage-tank", 25.5, 15.5)
    local path = ConnectPipes.path(Fakes.player{ surface = Lab.surface() }, pumpjack, tank)
    T.truthy(path, "a way")
    T.falsy(ConnectPipes.joined(pumpjack, tank), "apart before")
    laid(path)
    T.truthy(ConnectPipes.joined(pumpjack, tank), "joined")
    local n = count(path)
    T.truthy((n["pipe-to-ground"] or 0) >= 12, "pairs: " .. (n["pipe-to-ground"] or 0))
    T.truthy((n.pipe or 0) <= 7, "plain pipes: " .. (n.pipe or 0))
  end)

  T.it("turns a pumpjack to run its pipe, and joins the next one into the line", function()
    Lab.ore("crude-oil", -30, -20)
    Lab.ore("crude-oil", -30, -17)
    local player = Fakes.player{ surface = Lab.surface() }
    local first = put("pumpjack", -29.5, -19.5)
    local tank = put("storage-tank", 25.5, 15.5)
    -- (its output is under the second well's pumpjack unless turned)
    local line = ConnectPipes.path(player, first, tank)
    T.truthy(line, "a way")
    local second = put("pumpjack", -29.5, -16.5)
    T.truthy(second, "the next well is left free")
    laid(line)
    T.truthy(ConnectPipes.joined(first, tank), "joined")
    local into = ConnectPipes.path(player, second, tank)
    T.truthy(into, "a way for the second")
    T.truthy(#into < #line / 2, "into the line, not to the tank: " .. #into .. " of " .. #line)
    laid(into)
    T.truthy(ConnectPipes.joined(second, tank), "joined too")
  end)

  T.it("takes up a line that broke off, round the tile it broke at", function()
    Lab.ore("crude-oil", -30, -20)
    local pumpjack = put("pumpjack", -29.5, -19.5)
    local tank = put("storage-tank", 25.5, 15.5)
    local player = Fakes.player{ surface = Lab.surface() }
    local context = { player = player }
    local first = ConnectPipes:run(context)[1]
    local broke = math.floor(#first.path / 2)
    local half = {}
    for i = 1, broke - 1 do half[i] = first.path[i] end
    laid(half)
    -- the piece after them cannot be put down, three times
    first.tries = { [broke] = 3 }
    first:tick({ player = player })
    T.truthy(first.failed, "given up")
    local spot = first.path[broke].position
    T.truthy(LayBeltTask.bad(spot.x, spot.y), "kept off")
    storage.pipes_look = nil
    T.falsy(ConnectPipes:run(context), "not at once")
    storage.pipes_laid[pumpjack.unit_number].again = game.tick
    storage.pipes_look = nil
    local rest = ConnectPipes:run(context)
    T.truthy(rest, "taken up")
    T.truthy(#rest[1].path < #first.path, "from where it got to: " .. #rest[1].path .. " of " .. #first.path)
    for _, step in ipairs(rest[1].path) do
      T.falsy(step.position.x == spot.x and step.position.y == spot.y, "round the spot")
    end
    laid(rest[1].path)
    T.truthy(ConnectPipes.joined(pumpjack, tank), "joined")
    storage.pipes_look, storage.pipes_broke, storage.bad_spots = nil, nil, nil
  end)

  T.it("gives a second taker its fluid from the first one's line, when the tank has no outlet left", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local tank = put("storage-tank", 0.5, 0.5)
    local first, second = put("pipe-to-ground", 30.5, -20.5, defines.direction.west), put("pipe-to-ground", 30.5, 20.5, defines.direction.west)
    -- (its outlets: two in the north-west corner, two in the south-east one)
    put("stone-wall", -0.5, -1.5); put("stone-wall", -1.5, -0.5); put("stone-wall", 1.5, 2.5)
    local line = ConnectPipes.path(player, tank, first)
    T.truthy(line, "the last outlet free")
    T.falsy(ConnectPipes.branch(player, tank, first), "no pipe on the tank yet")
    laid(line)
    T.truthy(ConnectPipes.joined(first, tank), "the first joined")
    T.falsy(ConnectPipes.path(player, tank, second), "no way leaves the tank")
    local path, pipe = ConnectPipes.branch(player, tank, second)
    T.truthy(path, "a way from the line")
    T.eq(pipe.get_fluid_segment_id(1), tank.get_fluid_segment_id(1), "which is on the tank")
    laid(path)
    T.truthy(ConnectPipes.joined(second, tank), "the second joined")
    T.truthy(ConnectPipes.joined(first, tank), "the first still")
  end)

  T.it("leads a line round a nest", function()
    Lab.ore("crude-oil", -30, 0)
    local pumpjack = put("pumpjack", -29.5, 0.5)
    local tank = put("storage-tank", 25.5, 0.5)
    local nest = Lab.surface().create_entity{ name = "biter-spawner", position = { 0.5, 0.5 }, force = "enemy" }
    local path = ConnectPipes.path(Fakes.player{ surface = Lab.surface() }, pumpjack, tank)
    T.truthy(path, "a way")
    local box = nest.bounding_box
    for _, step in ipairs(path) do
      local x, y = step.position.x, step.position.y
      T.falsy(x > box.left_top.x - 2 and x < box.right_bottom.x + 2 and y > box.left_top.y - 2 and
        y < box.right_bottom.y + 2, "by the nest at " .. x .. ", " .. y)
    end
    laid(path)
    T.truthy(ConnectPipes.joined(pumpjack, tank), "joined")
  end)

  T.it("puts no blueprint where a nest stands", function()
    Lab.ore("crude-oil", -30, -20)
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("Pumpjack"):instantiate() }
    local player = Fakes.player{ surface = Lab.surface() }
    T.falsy(task:onNest(player, { x = -31, y = -21 }), "free ground")
    Lab.surface().create_entity{ name = "biter-spawner", position = { -25.5, -19.5 }, force = "enemy" }
    T.truthy(task:onNest(player, { x = -31, y = -21 }), "its pole on the nest")
  end)

  T.it("lays a line that joins through broken ground", function()
    local player = Fakes.player{ surface = Lab.surface() }
    for seed = 1, 6 do
      Lab.reset()
      Lab.ore("crude-oil", -30, -20)
      local pumpjack = put("pumpjack", -29.5, -19.5)
      local tank = put("storage-tank", 25.5, 15.5)
      -- scattered water, the same each run
      local n = seed
      for x = -22, 19 do
        for y = -34, 29 do
          n = (n * 1103515245 + 12345) % 2147483648
          if math.floor(n / 65536) % 100 < 28 then Lab.water(x, y) end
        end
      end
      local path = ConnectPipes.path(player, pumpjack, tank)
      if path then
        laid(path)
        T.truthy(ConnectPipes.joined(pumpjack, tank), "joined, ground " .. seed)
      end
    end
  end)

  T.it("goes under water and round nothing it can jump", function()
    Lab.ore("crude-oil", -30, 0)
    for y = -40, 39 do Lab.water(0, y) end
    local pumpjack = put("pumpjack", -29.5, 0.5)
    local tank = put("storage-tank", 25.5, 0.5)
    local path = ConnectPipes.path(Fakes.player{ surface = Lab.surface() }, pumpjack, tank)
    T.truthy(path, "a way over the water")
    laid(path)
    T.truthy(ConnectPipes.joined(pumpjack, tank), "joined")
  end)
end)

-- (rule 7 of the root CLAUDE.md; the ground is measured as tools/why-room.js --grow does it)
T.describe("Pipes and the open end of a row", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.pipes_laid, storage.pipes_broke, storage.bad_spots, storage.pipes_look = nil, nil, nil, nil
  end)

  -- The bot at a stage of a phase the order has all labs and power for (`sized`), or of one whose goal has no rate.
  local function at_stage(sized)
    local order, phase = AIMod.DEFAULT_ORDER, {}
    for _, section in ipairs(MilestoneGoalTask.ORDERS[order]) do phase[section.milestone] = section.power ~= nil end
    storage.floorplan_order = order
    storage.floorplan = { { cells = {}, nets = {}, reserved = {}, stage_index = {} } }
    for i, stage in ipairs(MilestoneGoalTask.stages(order)) do
      if phase[stage.milestone] == sized then storage.floorplan_stage = { i } end
    end
  end
  local function it(name, test)
    T.it(name, function()
      local ok, err = pcall(test)
      storage.floorplan, storage.floorplan_order, storage.floorplan_stage = nil, nil, nil
      if not ok then error(err, 0) end
    end)
  end

  local function put(name, x, y, direction)
    local made = Lab.surface().create_entity{ name = name, position = { x + 0.5, y + 0.5 }, direction = direction, force = "player" }
    T.truthy(made, name .. " at " .. x .. ", " .. y)
    return made
  end
  -- eight labs, tiles -4 to 4 across and -36 to -25 along: it ends at y -25 and goes on from -24
  local function row()
    for y = -35, -26, 3 do put("lab", -3, y); put("lab", 3, y) end
  end
  -- a pumpjack west of the row's way on and a tank for its crude, by the tile of its middle; the line the rule lays
  local function line(x, y)
    Lab.ore("crude-oil", -21, 0)
    local pumpjack, tank = put("pumpjack", -21, 0), put("storage-tank", x, y)
    local tasks = ConnectPipes:run{ player = Fakes.player{ surface = Lab.surface() } }
    T.truthy(tasks, "a line")
    return tasks[1].path, pumpjack, tank
  end
  -- the pieces of `path` past the end of the row, as wide as it is
  local function in_way(path)
    local n = 0
    for _, step in ipairs(path) do
      if math.abs(step.position.x - 0.5) < 5 and step.position.y > -24 then n = n + 1 end
    end
    return n
  end

  it("is the free ground past it, as wide as the row, to what stands more than 12 tiles off", function()
    row()
    for x = -8, 8 do put("transport-belt", x, -20, defines.direction.east); put("transport-belt", x, -5, defines.direction.east) end
    put("small-electric-pole", 0, -10)
    for x = -30, -21, 3 do put("steam-engine", x, 30) end -- (tiles -31 to -20 and 28 to 32: a row that runs east-west)
    put("stone-wall", 10, 30)
    for x = 24, 30, 3 do put("lab", x, -30) end -- (three are no row)
    at_stage(true)
    local player = Fakes.player{ surface = Lab.surface() }
    T.eq(next(ConnectPipes.open_ends(player)), nil, "kept while the plan holds what is to come")
    at_stage(false)
    local ends = ConnectPipes.open_ends(player)
    local function kept(x0, y0, x1, y1)
      local n = 0
      for x = x0, x1 do
        for y = y0, y1 do if ends[SiteMap.key(x, y)] then n = n + 1 end end
      end
      return n
    end
    T.eq(kept(-4, -24, 4, -21), 9 * 4, "to the first belt")
    T.eq(kept(-4, -20, 4, -20), 0, "on it")
    T.eq(kept(-4, -19, 4, -6), 9 * 14, "from it to the second, the pole in it")
    T.eq(kept(-4, -5, 4, 27), 0, "past that")
    T.eq(kept(-19, 28, 9, 32), 29 * 5, "past the engines, to the wall")
    T.eq(kept(10, 28, 40, 32), 0, "past the wall")
    T.eq(kept(-40, -24, 40, 27), 9 * 18, "nowhere else between the two rows")
  end)

  it("is kept from a line that can go round or under it", function()
    row()
    at_stage(true)
    local path = line(21, 0)
    T.truthy(in_way(path) > 0, "taken while the plan holds what is to come")
    storage.pipes_laid, storage.pipes_look = nil, nil
    Lab.reset()
    row()
    at_stage(false)
    local pumpjack, tank
    path, pumpjack, tank = line(21, 0)
    T.eq(in_way(path), 0, "pieces in the row's way")
    for _, step in ipairs(path) do
      T.truthy(Lab.surface().create_entity{ name = step.type or "pipe", position = step.position, direction = step.direction, force = "player" }, "stands")
    end
    T.truthy(ConnectPipes.joined(pumpjack, tank), "joined")
  end)

  it("is taken by a line that has no other way", function()
    row()
    at_stage(false)
    -- the tank below it, walled in on the other sides further than a pair reaches
    for y = 2, 28 do
      for x = -14, 14 do
        if math.abs(x) > 4 or y > 18 then put("stone-wall", x, y) end
      end
    end
    local path, pumpjack, tank = line(0, 15)
    T.truthy(in_way(path) > 0, "through it")
    for _, step in ipairs(path) do
      T.truthy(Lab.surface().create_entity{ name = step.type or "pipe", position = step.position, direction = step.direction, force = "player" }, "stands")
    end
    T.truthy(ConnectPipes.joined(pumpjack, tank), "joined")
  end)
end)

T.describe("Oil port", function()
  T.it("stands at the building of the base nearest the pumpjack", function()
    Lab.reset()
    local manager = ResourceManager:new()
    storage.resource_managers[1] = manager
    local function put(name, x, y)
    return Lab.surface().create_entity{ name = name, position = { x, y }, force = "player" }
  end
  local function stand(name, x, y)
      local blueprint = BlueprintLibrary.get(name):instantiate()
      for _, building in ipairs(blueprint.buildings) do
        building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
          position = { x + building.position.x, y + building.position.y }, direction = building.direction }
        T.truthy(building.entity, building.type)
      end
      manager:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    end
    stand("LabRow", -30, -30)
    stand("LabRow", 0, 0)
    Lab.ore("crude-oil", 30, 30)
    stand("Pumpjack", 29, 29)
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("OilPort"):instantiate() }
    local at = task:findLocation(Fakes.player{ surface = Lab.surface(), position = { x = -35, y = -35 } })
    T.truthy(at, "a spot")
    T.truthy(at.x > -2 and at.x < 20 and at.y > -2 and at.y < 20, "by the labs toward the pumpjack, not at " .. at.x .. ", " .. at.y)
  end)
end)

T.describe("Oil processing", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.pipes_laid, storage.pipes_look = nil, nil
  end)

  local function stand(name, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    local by_type = {}
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
        position = { x + building.position.x, y + building.position.y }, direction = building.direction }
      T.truthy(building.entity, name .. ": " .. building.type)
      if building.recipe then building.entity.set_recipe(building.recipe) end
      by_type[building.type] = building.entity
    end
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return by_type
  end
  local function laid(task)
    for _, step in ipairs(task.path) do
      T.truthy(Lab.surface().create_entity{ name = step.type or "pipe", position = { step.position.x, step.position.y },
        direction = step.direction, force = "player" }, "stands at " .. step.position.x .. ", " .. step.position.y)
    end
  end

  -- (the chemical plant and the recipes are locked in a new game)
  local function it(name, test)
    T.it(name, function()
      game.forces.player.research_all_technologies()
      local ok, err = pcall(test)
      game.forces.player.reset()
      if not ok then error(err, 0) end
    end)
  end

  local function put(name, x, y)
    return Lab.surface().create_entity{ name = name, position = { x, y }, force = "player" }
  end
  local function building(blueprint, at)
    return BlueprintLibrary.get(blueprint).buildings[at]
  end
  local function run(player)
    local lines = 0
    for i = 1, 4 do
      storage.pipes_look = nil
      local tasks = ConnectPipes:run{ player = player }
      if not tasks then break end
      lines = lines + 1
      laid(tasks[1])
    end
    return lines
  end

  it("puts the petroleum of the refinery into its tank, and parses", function()
    local refinery = stand("Refinery", -10, -10)
    local out = refinery["oil-refinery"].get_fluid_box_pipe_connections(2)[1]
    T.truthy(out.target, "the output on the pipe")
    T.eq(building("Refinery", BlueprintLibrary.get("Refinery").fluid_in_at).type, "pipe")
    local plant = BlueprintLibrary.get("PlasticPlant")
    local coal, plastic = false, false
    for _, input in ipairs(plant.inputs) do coal = coal or input.type == "coal" end
    for _, output in ipairs(plant.outputs) do plastic = plastic or output.type == "plastic-bar" end
    T.truthy(coal and plastic, "takes coal, gives plastic")
  end)

  it("pipes the oil port to the refinery and its tank to the plastic plant, each once and apart", function()
    local port = stand("OilPort", -30, -30)
    local refinery = stand("Refinery", -10, -15)
    local plant = stand("PlasticPlant", 12, 8)
    T.eq(run(Fakes.player{ surface = Lab.surface() }), 2, "two lines")
    T.truthy(refinery["oil-refinery"].get_fluid_count("crude-oil") >= 0)
    local crude = port["storage-tank"].get_fluid_segment_id(1)
    local gas = refinery["storage-tank"].get_fluid_segment_id(1)
    T.truthy(crude ~= gas, "the two fluids apart")
    local function segment_at(x, y)
      return Lab.surface().find_entities_filtered{ position = { x, y }, type = "pipe" }[1].get_fluid_segment_id(1)
    end
    -- the refinery: crude into it, its petroleum into the tank
    local refineries = Lab.surface().find_entities_filtered{ name = "oil-refinery" }
    T.eq(#refineries, 1)
    for _, each in ipairs(refineries) do
      for box, segment in pairs({ crude, gas }) do
        local into = each.get_fluid_box_pipe_connections(box)[1]
        T.truthy(into.target, "joined at " .. each.position.y)
        T.eq(into.target.get_fluid_segment_id(into.target_fluidbox_index), segment, box .. " at " .. each.position.y)
      end
    end
    T.eq(segment_at(-3.5, -13.5), crude, "the refinery's crude pipe")
    T.eq(segment_at(18.5, 8.5), gas, "the plant's gas pipe")
  end)

  it("joins the tank of a second refinery to the first one's, once", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local first = stand("Refinery", -10, -15)
    T.eq(run(player), 0, "none for a single refinery")
    local second = stand("Refinery", 12, 8)
    local one, other = first["storage-tank"], second["storage-tank"]
    T.truthy(one.get_fluid_segment_id(1) ~= other.get_fluid_segment_id(1), "apart before")
    storage.pipes_look = nil
    local tasks = ConnectPipes:run{ player = player }
    T.truthy(tasks, "a line wanted")
    T.eq(tasks[1].line, other.unit_number, "of the second tank")
    laid(tasks[1])
    T.eq(one.get_fluid_segment_id(1), other.get_fluid_segment_id(1), "one segment")
    T.eq(run(player), 0, "none once joined")
  end)

  it("pipes the refinery's tank to a plastic line, whose pipe row holds every plant", function()
    local refinery = stand("Refinery", -10, -15)
    local line = stand("PlasticLine2", 12, 8)
    T.eq(run(Fakes.player{ surface = Lab.surface() }), 1, "the gas line")
    local gas = refinery["storage-tank"].get_fluid_segment_id(1)
    for _, plant in ipairs(Lab.surface().find_entities_filtered{ name = "chemical-plant" }) do
      local into = plant.get_fluid_box_pipe_connections(1)[1]
      T.truthy(into.target, "joined")
      T.eq(into.target.get_fluid_segment_id(into.target_fluidbox_index), gas)
    end
    T.truthy(line["wooden-chest"])
  end)

  it("leads a pipe round another fluid's, and puts no block against one", function()
    local refinery = stand("Refinery", -10, -15)
    local plant = stand("PlasticPlant", 12, 8)
    -- a crude pipe across the way, ending beside the plant
    for x = 14, 22 do put("pipe", x + 0.5, 24.5) end
    T.eq(run(Fakes.player{ surface = Lab.surface() }), 1, "the gas line")
    local other = Lab.surface().find_entities_filtered{ position = { 18.5, 24.5 }, type = "pipe" }[1]
    T.truthy(other.get_fluid_segment_id(1) ~= refinery["storage-tank"].get_fluid_segment_id(1), "not joined to the other")
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("PlasticPlant") }
    local player = Fakes.player{ surface = Lab.surface() }
    T.truthy(task:touchesPipes(player, { x = 12, y = 25 }), "against the pipe")
    T.truthy(task:touchesPipes(player, { x = 12, y = 26 }), "one free tile is not enough")
    T.falsy(task:touchesPipes(player, { x = -30, y = 20 }), "clear of it")
  end)
end)

T.describe("The pipeline extent", function()
  local EXTENT = ConnectPipes.EXTENT

  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.pipes_laid, storage.pipes_look, storage.bad_spots, storage.fill_full = nil, nil, nil, nil
  end)

  -- (the recipes are locked in a new game; what a test changes is put back whatever comes of it)
  local function it(name, test)
    T.it(name, function()
      game.forces.player.research_all_technologies()
      local ok, err = pcall(test)
      game.forces.player.reset()
      ConnectPipes.EXTENT = EXTENT
      storage.fill_full = nil
      Expedition.set({ index = 1 }, nil)
      if not ok then error(err, 0) end
    end)
  end

  local function stand(name, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
        position = { x + building.position.x, y + building.position.y }, direction = building.direction }
      T.truthy(building.entity, name .. ": " .. building.type)
      if building.recipe then building.entity.set_recipe(building.recipe) end
    end
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
  end

  it("stops a network over 320 tiles, in the game", function()
    local settings = Lab.surface().map_gen_settings
    settings.width, settings.height = 480, 64
    local surface = game.create_surface("aimod-wide", settings)
    local ok, err = pcall(function()
      surface.request_to_generate_chunks({ 0, 0 }, 8)
      surface.force_generate_chunk_requests()
      local tiles = {}
      for x = -200, 199 do
        for y = -20, 19 do tiles[#tiles + 1] = { name = "grass-1", position = { x, y } } end
      end
      surface.set_tiles(tiles)
      -- a tank at x -180 and pairs of pipe ends from it, `length` tiles in all
      local function line(y, length)
        local function put(name, at_x, at_y, direction)
          local made = surface.create_entity{ name = name, position = { at_x, at_y }, direction = direction, force = "player" }
          T.truthy(made, name .. " at " .. at_x .. ", " .. at_y)
          return made
        end
        local tank = put("storage-tank", -178.5, y + 0.5)
        local at
        for _, connection in ipairs(tank.get_fluid_box_pipe_connections(1)) do
          if connection.target_position.x > -177 then at = connection.target_position end
        end
        T.truthy(at, "a joint of the tank on the east")
        local x, last = at.x, -180 + length - 0.5
        while x <= last do
          local far = math.min(x + 10, last)
          if far > x then
            put("pipe-to-ground", x, at.y, defines.direction.west)
            put("pipe-to-ground", far, at.y, defines.direction.east)
          else
            put("pipe", x, at.y)
          end
          x = far + 1
        end
        tank.set_fluid_segment_fluid(1, { name = "crude-oil", amount = 3000 })
        local box = tank.get_fluid_segment_extent_bounding_box(1)
        T.near(box.right_bottom.x - box.left_top.x, length, 1, "the extent box is the line's length")
        return tank
      end
      local over = defines.entity_status.pipeline_overextended
      T.falsy(line(-10, ConnectPipes.EXTENT - ConnectPipes.SLACK).status == over, "300 tiles")
      T.falsy(line(0, 319).status == over, "319 tiles")
      local long = line(10, 325)
      T.eq(long.status, over, "325 tiles")
      T.truthy(long.get_fluid_count("crude-oil") > 0, "with crude in it all the same")
    end)
    game.delete_surface(surface)
    if not ok then error(err, 0) end
  end)

  it("keeps the wells the network can reach (those of seed 4), and any while there is none", function()
    local box = { left_top = { x = 6.5, y = 116.5 }, right_bottom = { x = 33.5, y = 279.5 } }
    T.truthy(ConnectPipes.in_extent(box, { x = 291.5, y = 166.5 }), "287 wide")
    T.falsy(ConnectPipes.in_extent(box, { x = 407.5, y = -72.5 }), "402 wide")
    T.falsy(ConnectPipes.in_extent(box, { x = 20.5, y = -72.5 }), "353 high")
    T.truthy(ConnectPipes.in_extent(nil, { x = 407.5, y = -72.5 }), "no tank")
    T.eq(ConnectPipes.extent(Fakes.player{ surface = Lab.surface() }, "crude-oil"), nil, "no tank, no box")
  end)

  it("a well out of it is not built at, and the stage of the wells ends", function()
    local player = Fakes.player{ surface = Lab.surface() }
    Lab.ore("crude-oil", 30, 30)
    local function spot()
      return BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("Pumpjack") }:searchLocation(player)
    end
    T.truthy(spot(), "no tank yet")
    stand("OilPort", -30, -30)
    stand("Refinery", -10, -10)
    T.truthy(spot(), "within the extent")
    ConnectPipes.EXTENT = 60
    T.eq(spot(), nil, "out of it")

    local stage = StageTask:new{ id = "wells", key = "wells", build = { "Pumpjack", "Pumpjack", "Pumpjack" },
      optional_from = 1, stocked = true, expedition = { needed = "crude-oil", items = {} } }
    local upkeep = MilestoneGoalTask.upkeep
    MilestoneGoalTask.upkeep = function() return nil end
    local tries = 0
    local ok, err = pcall(function()
      for _ = 1, 10 do
        if stage:through{ player = player } then break end
        local machine = GoalMachine:new()
        stage:tick{ player = player, machine = machine }
        local task = machine.goals and machine.goals.current
        if task then
          T.eq(getmetatable(task), BuildBlueprintTask)
          tries = tries + 1
          task:tick{ player = player, machine = machine }
          T.truthy(task.failed, "no spot: given up")
        end
      end
    end)
    MilestoneGoalTask.upkeep = upkeep
    if not ok then error(err, 0) end
    T.truthy(stage:through{ player = player }, "through")
    T.eq(tries, 3, "each entry asked for once")
    T.truthy(storage.fill_full[1].Pumpjack, "no more of them")
    T.falsy(MilestoneGoalTask.given_up(player, "Pumpjack"), "no failure: the game is not lost for it")
  end)
end)
