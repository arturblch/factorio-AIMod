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
