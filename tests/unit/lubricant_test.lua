local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'
local LIBRARY = require 'blueprints/library'

-- The block and the water port of tools/make-lubricant.js, and the lines of rule connect_pipes to a blueprint with
-- `joins`. What they give in an hour: tests/science_run.lua, phase oil.
T.describe("Lubricant", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.pipes_laid, storage.pipes_broke, storage.bad_spots, storage.pipes_look = nil, nil, nil, nil
  end)

  local function put(name, x, y, direction)
    local entity = Lab.surface().create_entity{ name = name, position = { x, y }, direction = direction, force = "player" }
    T.truthy(entity, name .. " at " .. x .. ", " .. y)
    return entity
  end
  local function stand(name, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    for _, tile in ipairs(blueprint.geometry) do
      if tile.tile == "water" then Lab.water(x + tile.position.x, y + tile.position.y) end
    end
    for _, b in ipairs(blueprint.buildings) do
      b.entity = Lab.surface().create_entity{ name = b.type, position = { x + b.position.x, y + b.position.y },
        direction = b.direction, recipe = b.recipe, force = "player" }
      T.truthy(b.entity, name .. ": " .. b.type)
    end
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return blueprint
  end
  local function segment(entity) return entity.get_fluid_segment_id(1) end
  local function openings(tank) return tank.get_fluid_box_pipe_connections(1) end
  local function free(connection)
    return not connection.target and Lab.surface().can_place_entity{ name = "pipe", position = connection.target_position, force = "player" }
  end

  T.it("reads the port as a shore block without power, the block with what is joined to it", function()
    local port, block = BlueprintLibrary.get("WaterPort"), BlueprintLibrary.get("LubricantRefinery")
    T.truthy(port.power, "placed on the shore")
    T.eq(port.generates, false, "makes no power")
    T.falsy(port.powered, "takes none")
    T.eq(port.fluid_out, "water")
    T.eq(block.fluid_out, "lubricant")
    T.eq(block.buildings[block.fluid_in_at].type, "pipe", "the crude")
    local joins = {}
    for i, building in ipairs(block.buildings) do
      if block.joins[i] then joins[#joins + 1] = building.type .. " " .. block.joins[i] end
    end
    T.same(joins, { "storage-tank petroleum-gas", "pipe water" })
  end)

  T.it("refuses what no line can be laid to, and a shore blueprint that gives nothing", function()
    local function errors(spec)
      local data, problem, check = BlueprintString.parse(spec)
      return problem or table.concat(check.errors, "; ")
    end
    local block, port = LIBRARY.blueprints["lubricant-refinery"], LIBRARY.blueprints["water-port"]
    T.eq(errors{ name = "X", blueprint = block, fluid_in = "crude-oil", fluid_out = "lubricant", joins = { [12] = "water" } }, "")
    for _, i in ipairs({ 2, 13 }) do
      T.truthy(errors{ name = "X", blueprint = block, fluid_in = "crude-oil", fluid_out = "lubricant", joins = { [i] = "water" } }
        :find("no pipe or tank to join to water", 1, true), "building " .. i)
    end
    T.eq(errors{ name = "X", blueprint = port, resource = "water", fluid_out = "water" }, "")
    T.truthy(errors{ name = "X", blueprint = port, resource = "water" }:find("needs a generator", 1, true))
  end)

  T.it("keeps its six fluids apart, every fluid box in use on its own, a way out of every tank", function()
    local block = stand("LubricantRefinery", -10, -10)
    local of, ids, n = {}, {}, 0
    for _, b in ipairs(block.buildings) do
      for box = 1, b.recipe and b.entity.fluids_count or 0 do
        local fluid, joined = b.entity.get_fluid_filter(box).name, false
        for _, connection in ipairs(b.entity.get_fluid_box_pipe_connections(box)) do
          if connection.target then
            joined = true
            local id = connection.target.get_fluid_segment_id(connection.target_fluidbox_index)
            T.eq(of[id] or fluid, fluid, "one fluid on a pipe")
            T.eq(ids[fluid] or id, id, "one pipe for " .. fluid)
            if not ids[fluid] then n = n + 1 end
            of[id], ids[fluid] = fluid, id
          end
        end
        T.truthy(joined, fluid .. " of " .. b.recipe .. " joined")
      end
    end
    T.eq(n, 6)
    local tanks = {}
    for i, b in ipairs(block.buildings) do
      if b.type == "storage-tank" then
        tanks[#tanks + 1] = of[segment(b.entity)]
        local out = 0
        for _, connection in ipairs(openings(b.entity)) do if free(connection) then out = out + 1 end end
        T.truthy(out >= 2, of[segment(b.entity)] .. ": ways out " .. out)
      end
      if block.joins[i] then T.eq(of[segment(b.entity)], block.joins[i], "what is joined at " .. i) end
    end
    T.same(tanks, { "lubricant", "petroleum-gas", "light-oil" }, "its own first (fluid_out)")
    T.eq(of[segment(block.buildings[block.fluid_in_at].entity)], "crude-oil")
  end)

  T.it("gets water and the common gas first, from a tank with no outlet left too, and its crude last", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local function line() -- the next one, laid: its taker
      storage.pipes_look = nil
      local tasks = ConnectPipes:run{ player = player }
      if not tasks then return nil end
      for _, step in ipairs(tasks[1].path) do put(step.type or "pipe", step.position.x, step.position.y, step.direction) end
      return tasks[1].line
    end
    local crude = stand("OilPort", -36, -36).buildings[1].entity
    local first = stand("Refinery", -20, -36)
    local plant = stand("PlasticPlant", 8, -36)
    T.truthy(line() and line(), "the lines of what stands")
    T.eq(line(), nil, "no more of them")
    local gas = ConnectPipes.tank(player, "petroleum-gas")
    for _, connection in ipairs(openings(gas)) do
      if not connection.target then put("stone-wall", connection.target_position.x, connection.target_position.y) end
    end

    local block = stand("LubricantRefinery", -20, 10)
    local own, water, oil = block.buildings[6].entity, block.buildings[12].entity, block.buildings[11].entity
    T.eq(line(), own.unit_number, "its gas tank, by a pipe that is on the first one")
    T.truthy(ConnectPipes.joined(own, gas), "one gas")
    T.eq(line(), nil, "no crude while it has no water")
    local port = stand("WaterPort", 20, 20)
    T.eq(line(), water.unit_number, "its water")
    T.truthy(ConnectPipes.joined(water, port.buildings[1].entity), "from the port")
    T.eq(line(), oil.unit_number, "then its crude")
    T.truthy(ConnectPipes.joined(oil, crude), "one crude")
    T.eq(line(), nil, "and that is all")
    local ids = { segment(crude), segment(gas), segment(port.buildings[1].entity), segment(block.buildings[3].entity), segment(block.buildings[9].entity) }
    for i = 1, #ids do for j = 1, i - 1 do T.truthy(ids[i] ~= ids[j], "fluids " .. j .. " and " .. i .. " apart") end end
    T.eq(segment(plant.buildings[4].entity), segment(gas), "the plastic plants still on the gas")
    local pump = port.buildings[3].entity
    T.eq(openings(pump)[1].target, port.buildings[2].entity, "the pump on its pipe")
    T.truthy(first.buildings[1].entity.valid)
  end)

  T.it("leads no pair over the pipe end of another line that looks the same way", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local tank, taker = put("storage-tank", -12.5, 0.5), put("pipe-to-ground", 14.5, 1.5, defines.direction.west)
    -- (a pair on the row of the tank's opening, right in the way)
    local west = put("pipe-to-ground", -2.5, 1.5, defines.direction.west)
    local east = put("pipe-to-ground", 3.5, 1.5, defines.direction.east)
    T.eq(segment(west), segment(east), "a pair")
    for _, step in ipairs(ConnectPipes.path(player, tank, taker)) do put(step.type or "pipe", step.position.x, step.position.y, step.direction) end
    T.truthy(ConnectPipes.joined(taker, tank), "joined")
    T.eq(segment(west), segment(east), "the pair still one")
    T.truthy(segment(west) ~= segment(tank), "and apart from the line")
  end)
end)
