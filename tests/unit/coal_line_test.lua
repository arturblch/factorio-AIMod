local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- The blueprint's buildings placed with its tile (0, 0) at `corner`.
local function place(blueprint, corner)
  for _, building in ipairs(blueprint.buildings) do
    building.entity = Lab.surface().create_entity{ name = building.type, force = game.forces.player,
      position = { corner.x + building.position.x, corner.y + building.position.y },
      direction = building.direction or defines.direction.north }
  end
end

-- The fuel inputs of a blueprint, and those of them a line brings.
local function fuel_inputs(blueprint)
  local all, lined = 0, 0
  for _, input in ipairs(blueprint.inputs) do
    if input.slot == "fuel" then
      all = all + 1
      if input.line and input.via then lined = lined + 1 end
      T.eq(blueprint.buildings[input.building].type, "boiler", "only boilers are the bot's to fuel")
    end
  end
  return all, lined
end

T.describe("Coal to the boilers by belt", function()
  local player
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 12 } }
  end)

  T.it("takes it at a head by the pump; the boilers are fed off the belt, the inserters need nothing", function()
    local row = BlueprintLibrary.get("SteamPowerRow4")
    T.eq(#row.ports, 1, "one port")
    local head = row.buildings[row.ports[1].index]
    T.same({ row.ports[1].kind, row.ports[1].item, head.type }, { "in", "coal", "transport-belt" })
    T.eq(head.position.x, 11.5, "the east end, beside the pump")
    T.same({ fuel_inputs(row) }, { 4, 4 })
    local tail = BlueprintLibrary.get("SteamPowerTail4")
    T.eq(#(tail.ports or {}), 0, "no line to lay: its belt goes on from the row's")
    T.same({ fuel_inputs(tail) }, { 4, 4 })
  end)

  T.it("leaves a boiler to its line while its belt has coal", function()
    local row = BlueprintLibrary.get("SteamPowerRow4"):instantiate()
    place(row, { x = -6, y = -5 })
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = row })
    local function fuelled()
      local count = 0
      for _, task in ipairs(Refuel:run{ player = player } or {}) do
        if task.fuel then count = count + 1 end
      end
      return count
    end
    T.eq(fuelled(), 4, "no coal on the belt: every boiler is the bot's")
    local via
    for _, input in ipairs(row.inputs) do
      if input.slot == "fuel" then via = via or input.via end
    end
    local belt = row:entity(via)
    T.eq(belt.type, "transport-belt", "the belt under the boiler's inserter")
    belt.get_transport_line(1).insert_at_back{ name = "coal" }
    T.eq(fuelled(), 3, "that one is the line's")
  end)

  T.it("plans the belt from a coal column to the row's head", function()
    local stages = { { key = "A", build = { "SteamPowerRow4" } }, { key = "B", build = { "CoalBeltColumn" } } }
    local map = SiteMap.new{ x0 = -90, y0 = -90, x1 = 89, y1 = 89 }
    for x = 30, 38 do
      for y = -12, 12 do map.water[SiteMap.key(x, y)] = true end
    end
    -- (two patches: one nearer the row's head, one nearer the landing)
    for x = -30, -10 do
      for y = -10, 20 do map.ore[SiteMap.key(x, y)] = "coal" end
    end
    for x = -85, -65 do
      for y = -10, 20 do map.ore[SiteMap.key(x, y)] = "coal" end
    end
    local P = Floorplan.new{ map = map, stages = stages, library = BlueprintLibrary.get, seed = 1, landing = { -60, 0 } }
    P:place_all()
    local row, column = P.cell["A#1"], P.cell["B#1"]
    T.truthy(row.at and column.at, "both placed")
    T.truthy(column.at.x > -45, "on the patch nearer the head: " .. column.at.x)
    T.eq(#P.nets, 1, "one belt")
    local net = P.nets[1]
    T.same({ net.o.id, net.t.id, net.item }, { "B#1", "A#1", "coal" })
    T.truthy(net.path and #net.path.tiles > 0, "with a way")
    T.eq(net.w, 4.5, "what nine drills mine")
  end)
end)
