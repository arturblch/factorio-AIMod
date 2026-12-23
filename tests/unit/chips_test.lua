local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- Processing units, their acid and low density structure (blueprints/src, made by tools/make-chips.js).
T.describe("The processing unit and low density blueprints", function()
  local function recipes(blueprint)
    local made = {}
    for _, building in ipairs(blueprint.buildings) do
      if building.recipe then made[building.recipe] = (made[building.recipe] or 0) + 1 end
    end
    return made
  end
  local function stocked(blueprint)
    local list = {}
    for _, input in ipairs(blueprint.inputs) do
      if input.slot == "chest" then list[#list + 1] = input.building .. " " .. input.type end
    end
    table.sort(list)
    return list
  end

  T.it("are in the library without errors, no chest on the belted ones", function()
    for _, name in ipairs({ "ProcessorLine", "AcidPlant", "LowDensityLine" }) do
      T.truthy(BlueprintLibrary.get(name), name .. " listed")
      T.same(BlueprintLibrary.checks(name).errors, {}, name .. " errors")
      for _, warning in ipairs(BlueprintLibrary.checks(name).warnings) do
        T.truthy(warning:find("carries nothing"), name .. ": " .. warning) -- (the head of a product's belt)
      end
    end
    T.same(recipes(BlueprintLibrary.get("ProcessorLine")), { ["copper-cable"] = 3, ["electronic-circuit"] = 2, ["processing-unit"] = 2 })
    T.same(recipes(BlueprintLibrary.get("LowDensityLine")), { ["low-density-structure"] = 4 })
    for _, name in ipairs({ "ProcessorLine", "LowDensityLine" }) do
      local unit = BlueprintLibrary.get(name)
      T.same(stocked(unit), {}, name .. ": no chest")
      T.same(unit.outputs, {}, name .. ": the product leaves by belt")
    end
  end)

  T.it("every belt that comes in goes on along its row, so copies stack", function()
    for _, name in ipairs({ "ProcessorLine", "LowDensityLine" }) do
      local unit, heads, ends = BlueprintLibrary.get(name), {}, {}
      for _, port in ipairs(unit.ports) do
        (port.kind == "in" and heads or ends)[port.item] = unit.buildings[port.index].position.y
      end
      T.truthy(next(heads), name)
      for item, y in pairs(heads) do T.eq(ends[item], y, name .. " " .. item) end
    end
  end)

  T.it("the acid plant: a shore blueprint, each of its two chests holds what `stocks` says", function()
    local unit = BlueprintLibrary.get("AcidPlant")
    T.truthy(unit.power, "placed on the shore")
    T.eq(unit.generates, false, "makes no power")
    T.eq(unit.fluid_out, "sulfuric-acid")
    T.same(stocked(unit), { "7 iron-plate", "9 sulfur" })
  end)

  T.it("the bot's pipe leads the acid from the tank into the processor machines, and through a copy stacked on", function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.pipes_laid, storage.pipes_broke, storage.bad_spots, storage.pipes_look = nil, nil, nil, nil
    game.forces.player.research_all_technologies()
    local ok, err = pcall(function()
      local function stand(name, x, y)
        local blueprint = BlueprintLibrary.get(name):instantiate()
        for _, building in ipairs(blueprint.buildings) do
          building.entity = Lab.surface().create_entity{ name = building.type, force = "player", recipe = building.recipe,
            position = { x + building.position.x, y + building.position.y }, direction = building.direction, type = building.belt_end }
          T.truthy(building.entity, name .. ": " .. building.type)
        end
        storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
        return blueprint
      end
      for x = 9, 12 do for y = -30, -28 do Lab.water(x, y) end end
      local acid = stand("AcidPlant", 0, -30)
      local one, two = stand("ProcessorLine", -20, 5), stand("ProcessorLine", -11, 5)
      local player = Fakes.player{ surface = Lab.surface() }
      local lines = 0
      for i = 1, 3 do
        storage.pipes_look = nil
        local tasks = ConnectPipes:run{ player = player }
        if not tasks then break end
        lines = lines + 1
        for _, step in ipairs(tasks[1].path) do
          T.truthy(Lab.surface().create_entity{ name = step.type or "pipe", position = { step.position.x, step.position.y },
            direction = step.direction, force = "player" }, "stands")
        end
      end
      T.eq(lines, 1, "one line for both copies")
      local segment = acid.buildings[5].entity.get_fluid_segment_id(1)
      T.eq(acid.buildings[4].entity.get_fluid_segment_id(1), segment, "the plant's outlet on the tank")
      for _, unit in ipairs({ one, two }) do
        for _, building in ipairs(unit.buildings) do
          if building.recipe == "processing-unit" then
            local into = building.entity.get_fluid_box_pipe_connections(1)[1]
            T.truthy(into.target, "an inlet on the pipe")
            T.eq(into.target.get_fluid_segment_id(into.target_fluidbox_index), segment, "the acid at the inlet")
          end
        end
      end
    end)
    game.forces.player.reset()
    if not ok then error(err, 0) end
  end)
end)
