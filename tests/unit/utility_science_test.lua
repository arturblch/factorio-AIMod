local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- Utility science (blueprints/src, made by tools/make-utility-science.js): the battery plant and the line of an electric
-- engine machine, two frame machines and two pack machines. Their pace is seen on the stand (tests/science_run.lua, yellow).
T.describe("The utility science blueprints", function()
  -- each belt's rows at its head and its end, by item
  local function through(unit, item)
    local rows = {}
    for _, p in ipairs(unit.ports) do
      if(p.item == item) then rows[p.kind] = unit.buildings[p.index].position end
    end
    return rows["in"], rows.out
  end

  T.it("are read without errors, powered, every belt on one row", function()
    local crossing = {
      BatteryPlant = {},
      UtilityScienceLine = { "battery", "electronic-circuit", "engine-unit", "processing-unit", "low-density-structure" },
    }
    for name, items in pairs(crossing) do
      local unit = BlueprintLibrary.get(name)
      T.truthy(unit, name .. " listed")
      T.same(BlueprintLibrary.checks(name).errors, {}, name .. " errors")
      for _, warning in ipairs(BlueprintLibrary.checks(name).warnings) do
        T.truthy(warning:find("carries nothing"), name .. ": " .. warning)
      end
      T.truthy(unit.powered, name .. " runs on our power")
      local seen = {}
      for _, item in ipairs(items) do
        local from, to = through(unit, item)
        T.truthy(from and to, name .. " " .. item .. " in and on")
        T.eq(from.y, to.y, name .. " " .. item .. ": one row")
        T.falsy(seen[from.y], name .. " " .. item .. ": a belt of its own")
        seen[from.y] = true
      end
    end
    local _, battery = through(BlueprintLibrary.get("BatteryPlant"), "battery")
    T.truthy(battery, "the batteries leave by belt")
  end)

  T.it("the battery plant: a chest of each plate for the bot to stock, no belt in", function()
    local unit, chests = BlueprintLibrary.get("BatteryPlant"), {}
    for _, input in ipairs(unit.inputs) do
      T.eq(input.slot, "chest", input.type .. ": out of a chest")
      T.eq(unit.buildings[input.building].type, "iron-chest")
      chests[input.type] = (chests[input.type] or 0) + 1
    end
    T.same(chests, { ["iron-plate"] = 1, ["copper-plate"] = 1 })
    for _, port in ipairs(unit.ports) do T.eq(port.kind .. " " .. port.item, "out battery") end
    -- (the plan stands it with its west side along a power row's coal belt on seed 4)
    T.eq(unit.buildings[unit.fluid_in_at].type, "pipe-to-ground", "the acid comes in at the pipe's end")
    T.same(unit.buildings[unit.fluid_in_at].position, { x = 3.5, y = 5.5 }, "the east one")
  end)

  T.it("the science line: steel into one chest, packs out of one", function()
    local unit = BlueprintLibrary.get("UtilityScienceLine")
    local chests = {}
    for _, input in ipairs(unit.inputs) do
      if(input.slot == "chest") then chests[#chests + 1] = input.type end
      T.truthy(input.slot == "chest" or input.line, input.type .. ": by the chest or by a line, not by hand")
    end
    T.same(chests, { "steel-plate" })
    local outputs = {}
    for _, output in ipairs(unit.outputs) do outputs[#outputs + 1] = output.type end
    T.same(outputs, { "utility-science-pack" })
  end)

  -- the port is where the game has the fluid box, and rule connect_pipes finds a way to it
  for _, case in ipairs({ { "BatteryPlant", "sulfuric-acid" }, { "UtilityScienceLine", "lubricant" } }) do
    T.it("a pipe laid to " .. case[1] .. " brings its fluid to the machine, and to a copy beside it", function()
      Lab.reset()
      local unit = BlueprintLibrary.get(case[1])
      T.eq(unit.fluid_in, case[2])
      local width, machines, port = 0, {}, nil
      for _, building in ipairs(unit.buildings) do width = math.max(width, math.ceil(building.position.x)) end
      -- (the copy on the side away from the port)
      local side = unit.buildings[unit.fluid_in_at].position.x < width / 2 and 1 or -1
      for copy = 0, 1 do
        for i, building in ipairs(unit.buildings) do
          local entity = Lab.surface().create_entity{ name = building.type, force = "player", direction = building.direction,
            position = { building.position.x + side * copy * width, building.position.y }, type = building.belt_end, recipe = building.recipe }
          if(building.recipe == "battery" or building.recipe == "electric-engine-unit") then machines[#machines + 1] = entity end
          if(copy == 0 and i == unit.fluid_in_at) then port = entity end
        end
      end
      T.eq(#machines, 2)
      local tank = Lab.entity("storage-tank", { -20.5, 25.5 })
      T.falsy(ConnectPipes.joined(port, tank), "apart before")
      local path = ConnectPipes.path(Fakes.player{ surface = Lab.surface() }, tank, port)
      T.truthy(path, "a way")
      for _, step in ipairs(path) do
        T.truthy(Lab.surface().create_entity{ name = step.type or "pipe", position = step.position, direction = step.direction, force = "player" }, "stands")
      end
      T.truthy(ConnectPipes.joined(port, tank), "joined")
      local segment = tank.get_fluid_segment_id(1)
      for i, machine in ipairs(machines) do
        T.eq(machine.get_fluid_filter(1).name, case[2], "its box")
        -- (a recipe of one fluid: the plant's two inputs are both of its box)
        local fed = false
        for _, connection in ipairs(machine.get_fluid_box_pipe_connections(1)) do
          fed = fed or (connection.target ~= nil and connection.target.get_fluid_segment_id(1) == segment)
        end
        T.truthy(fed, "machine " .. i .. " on the tank's pipe")
      end
    end)
  end
end)
