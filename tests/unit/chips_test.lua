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

  T.it("are in the library without errors, no chest on the belted ones but the iron of the processor line and the steel of the low density line", function()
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
      T.same(stocked(unit), { name == "LowDensityLine" and "18 steel-plate" or "74 iron-plate" }, name .. ": its chests")
      T.same(unit.outputs, {}, name .. ": the product leaves by belt")
    end
  end)

  -- (2026-12-26) one head for steel and plastic would take one sender of both, and no block is: the steel is the bot's, by a chest whose
  -- inserter puts it on the belt (`stocks` says what it holds), the plastic has a head of its own and joins that belt from the side
  T.it("the low density line: copper and plastic at a head each, steel out of a chest onto the lane plastic does not take", function()
    local unit, ports = BlueprintLibrary.get("LowDensityLine"), {}
    for _, port in ipairs(unit.ports) do
      T.eq(port.lane, nil, port.item .. ": a head or an end of its own")
      local at = unit.buildings[port.index].position
      ports[#ports + 1] = port.kind .. " " .. port.item .. " " .. at.x .. "," .. at.y
    end
    table.sort(ports)
    T.same(ports, { "in copper-plate 0.5,4.5", "in plastic-bar 0.5,9.5", "out copper-plate 8.5,4.5", "out low-density-structure 8.5,11.5" })
    local by_bot = {}
    for _, input in ipairs(unit.inputs) do
      if StockChests.serves(input) then by_bot[#by_bot + 1] = input.type
      else T.eq(input.line, true, input.type .. " comes by belt") end
    end
    T.same(by_bot, { "steel-plate" }, "what rule stock_chests brings")
    T.falsy(FeedAssemblers.worth(unit), "nothing is put into its machines by hand while the belts are empty")
    local function at(x, y)
      for _, b in ipairs(unit.buildings) do if b.position.x == x and b.position.y == y then return b end end
    end
    local direction = defines.direction
    -- (an inserter puts things on the far lane of a belt across it: from the south that is the north one, the left of a belt east)
    T.same({ at(0.5, 7.5).type, at(0.5, 6.5).type, at(0.5, 6.5).direction }, { "iron-chest", "inserter", direction.south })
    T.same({ at(0.5, 5.5).direction, at(1.5, 5.5).direction }, { direction.east, direction.east })
    -- (a belt from the south onto one that runs straight on fills its south lane alone)
    T.eq(at(1.5, 6.5).type .. " " .. (at(1.5, 6.5).direction or 0), "transport-belt " .. direction.north)
  end)

  -- (2026-12-26) no iron belt of the base has a free end to give it: the bot stocks a chest, whose inserter fills the iron belt
  T.it("the processor line: copper and advanced circuits at a head each, iron out of a chest onto a belt that ends in the block", function()
    local unit, ports = BlueprintLibrary.get("ProcessorLine"), {}
    for _, port in ipairs(unit.ports) do
      local at = unit.buildings[port.index].position
      ports[#ports + 1] = port.kind .. " " .. port.item .. " " .. at.x .. "," .. at.y
    end
    table.sort(ports)
    T.same(ports, { "in advanced-circuit 0.5,15.5", "in copper-plate 0.5,0.5", "out advanced-circuit 8.5,15.5", "out copper-plate 8.5,0.5",
      "out processing-unit 8.5,16.5" }, "no head for iron, and no end")
    local by_bot = {}
    for _, input in ipairs(unit.inputs) do
      if StockChests.serves(input) then by_bot[#by_bot + 1] = input.type
      else T.eq(input.line, true, input.type .. " comes by belt") end
    end
    T.same(by_bot, { "iron-plate" }, "what rule stock_chests brings")
    T.falsy(FeedAssemblers.worth(unit), "nothing is put into its machines by hand while the belts are empty")
    local at, last = {}, 0
    for _, b in ipairs(unit.buildings) do
      at[b.position.x .. "," .. b.position.y] = b
      if b.position.y == 10.5 then last = math.max(last, b.position.x) end
    end
    T.same({ at["0.5,8.5"].type, at["0.5,9.5"].type, at["0.5,10.5"].type }, { "iron-chest", "fast-inserter", "transport-belt" },
      "an ordinary inserter gives 50 a minute, which the first circuit machine takes alone")
    T.eq(at["0.5,9.5"].direction or 0, defines.direction.north, "out of the chest onto the belt")
    T.eq(last, 6.5, "the iron belt ends at its last taker, two tiles short of the edge")
    T.eq(unit.buildings[unit.fluid_in_at].type, "pipe-to-ground", "the pipe's end")
    T.same(unit.buildings[unit.fluid_in_at].position, { x = 0.5, y = 14.5 })
  end)

  T.it("every belt that comes in goes on along its row, so copies stack", function()
    for _, name in ipairs({ "ProcessorLine", "LowDensityLine" }) do
      local unit, heads, ends = BlueprintLibrary.get(name), {}, {}
      for _, port in ipairs(unit.ports) do
        (port.kind == "in" and heads or ends)[port.item] = unit.buildings[port.index].position.y
      end
      T.truthy(next(heads), name)
      if name == "LowDensityLine" then heads["plastic-bar"] = nil end -- (it ends in the block, each copy has plastic of its own)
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
