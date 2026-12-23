local T = require 'tests/lib/testing'
local Lab = require 'tests/lib/lab'

-- Blue science: engines, advanced circuits and the machine that takes both (blueprints/src, made by
-- tools/make-blue-science.js). Belts go on past each machine, so copies stack; what no belt brings comes from a chest
-- the bot keeps stocked, one item a chest.
T.describe("The blue science blueprints", function()
  local function port(blueprint, kind, item)
    for _, p in ipairs(blueprint.ports or {}) do
      if p.kind == kind and p.item == item then return p end
    end
  end

  -- the recipes the machines of a blueprint make, as a set
  local function recipes(blueprint)
    local made = {}
    for _, building in ipairs(blueprint.buildings) do
      if building.recipe then made[building.recipe] = (made[building.recipe] or 0) + 1 end
    end
    return made
  end

  -- what the bot is to stock into chests, "building:item:slot"
  local function stocked(blueprint)
    local list = {}
    for _, input in ipairs(blueprint.inputs) do
      local building = blueprint.buildings[input.building]
      if(input.slot == "chest") then
        list[#list + 1] = building.type .. ":" .. input.type .. ":" .. input.slot
      end
    end
    table.sort(list)
    return list
  end

  T.it("are in the library without errors, powered", function()
    for _, name in ipairs({ "EngineLine", "AdvCircuitLine", "BlueScienceLine", "BlueScienceLine2", "BlueScienceBlock", "SulfurPlant" }) do
      local unit = BlueprintLibrary.get(name)
      T.truthy(unit, name .. " listed")
      T.same(BlueprintLibrary.checks(name).errors, {}, name .. " errors")
      if(name == "SulfurPlant") then goto continue end
      -- (the head of a product belt carries nothing until the machine's inserter, or a copy before it, drops on it)
      local warnings = {}
      for _, warning in ipairs(BlueprintLibrary.checks(name).warnings) do
        if(not warning:find("carries nothing")) then warnings[#warnings + 1] = warning end
      end
      T.same(warnings, {}, name .. " warnings")
      T.truthy(unit.powered, name .. " runs on our power")
      ::continue::
    end
  end)

  T.it("the blue science line on both sides: two machines on one pair of belts, a chest of sulfur each", function()
    local unit = BlueprintLibrary.get("BlueScienceLine2")
    T.same(recipes(unit), { ["chemical-science-pack"] = 2 }, "machines")
    T.eq(#unit.ports, 4, "two heads, two ends")
    T.same(stocked(unit), { "iron-chest:sulfur:chest", "iron-chest:sulfur:chest" }, "sulfur into two chests")
    local packs = {}
    for _, output in ipairs(unit.outputs) do packs[#packs + 1] = output.type end
    T.same(packs, { "chemical-science-pack", "chemical-science-pack" }, "the bot takes the packs from two chests")
  end)

  T.it("the blue science block: iron and circuits in and on, engines handed on inside; steel and sulfur by chest", function()
    local unit = BlueprintLibrary.get("BlueScienceBlock")
    T.same(recipes(unit), { ["iron-gear-wheel"] = 1, pipe = 1, ["engine-unit"] = 2, ["chemical-science-pack"] = 2 }, "machines")
    T.eq(#unit.ports, 4, "two heads, two ends")
    for _, item in ipairs({ "iron-plate", "advanced-circuit" }) do
      T.eq(unit.buildings[port(unit, "in", item).index].position.y, unit.buildings[port(unit, "out", item).index].position.y,
        item .. ": one belt, straight through")
    end
    T.same(stocked(unit), { "iron-chest:steel-plate:chest", "iron-chest:steel-plate:chest", "iron-chest:sulfur:chest",
      "iron-chest:sulfur:chest" }, "one item a chest")
    local out = {}
    for _, output in ipairs(unit.outputs) do out[#out + 1] = output.type end
    T.same(out, { "chemical-science-pack", "chemical-science-pack" }, "the bot takes packs from two chests and nothing else")
  end)

  T.it("the sulfur plant: a shore blueprint with its own pump, gas by pipe, sulfur left in a chest", function()
    local unit = BlueprintLibrary.get("SulfurPlant")
    T.truthy(unit, "listed")
    T.same(BlueprintLibrary.checks("SulfurPlant").errors, {}, "errors")
    T.truthy(unit.power, "placed on the shore like a power row")
    T.eq(unit.generates, false, "but it makes no power")
    T.eq(unit.fluid_in, "petroleum-gas")
    T.eq(unit.buildings[unit.fluid_in_at].type, "pipe", "the gas joins at the last piece of the stub")
    T.same(recipes(unit), { sulfur = 1 }, "machines")
    local items = {}
    for _, output in ipairs(unit.outputs) do items[#items + 1] = output.type end
    T.same(items, { "sulfur" }, "the bot takes the sulfur from the chest")
  end)

  -- the water goes in the plant's first box, the gas in its second (what the recipe lists them as), and with the
  -- plant facing east the first is the north input: the pump's pipe must stand there and the gas pipe at the south one
  T.it("the sulfur plant's two pipes stand on its water and gas inputs", function()
    Lab.reset()
    local unit = BlueprintLibrary.get("SulfurPlant")
    local plant, water, stub
    for i, building in ipairs(unit.buildings) do
      if(building.type == "chemical-plant") then plant = building; end
      if(i == 3) then stub = building; end
      if(building.type == "pipe" and i > 5) then water = building; end
    end
    T.eq(plant.direction, defines.direction.east, "the plant faces east")
    local entity = Lab.surface().create_entity{name="chemical-plant", position=plant.position, direction=plant.direction,
      force=game.forces.player}
    entity.set_recipe("sulfur")
    local function target(box)
      local connection = entity.get_fluid_box_pipe_connections(box)[1]
      return {x=connection.target_position.x, y=connection.target_position.y}
    end
    T.eq(entity.get_fluid_filter(1).name, "water", "box 1")
    T.eq(entity.get_fluid_filter(2).name, "petroleum-gas", "box 2")
    -- (a pump right against the plant gives it no water: tests/science_run.lua, phase blue, 2026-12-22)
    T.same(target(1), {x=water.position.x, y=water.position.y}, "a pipe on the water input, between it and the pump")
    T.same(target(2), {x=stub.position.x, y=stub.position.y}, "the stub on the gas input")
    entity.destroy()
  end)

  T.it("the engine line: iron in and on, engines out; gears and pipes made beside the engine machine, steel by chest", function()
    local unit = BlueprintLibrary.get("EngineLine")
    T.same(recipes(unit), { ["iron-gear-wheel"] = 1, ["engine-unit"] = 1, ["pipe"] = 1 }, "machines")
    T.eq(#unit.ports, 3, "iron head, iron end, engine end")
    T.truthy(port(unit, "in", "iron-plate"), "iron head")
    T.truthy(port(unit, "out", "iron-plate"), "iron end")
    T.truthy(port(unit, "out", "engine-unit"), "engine end")
    T.same(stocked(unit), { "iron-chest:steel-plate:chest" }, "the bot brings steel and nothing else")
    T.same(unit.outputs, {}, "the engines leave by belt")
    -- the engine belt runs the whole width, so a copy stacked after this one carries its engines on
    local belt = {}
    for _, building in ipairs(unit.buildings) do
      if(building.type == "transport-belt" and building.position.y == unit.buildings[port(unit, "out", "engine-unit").index].position.y) then
        belt[#belt + 1] = building.position.x
      end
    end
    T.eq(#belt, 12, "the engine belt's tiles")
  end)

  T.it("the advanced circuit line: iron and copper in and on, circuits out; plastic by chest", function()
    local unit = BlueprintLibrary.get("AdvCircuitLine")
    T.same(recipes(unit), { ["electronic-circuit"] = 2, ["copper-cable"] = 1, ["advanced-circuit"] = 2 }, "machines")
    T.eq(#unit.ports, 5, "two heads, two ends, the circuits' end")
    for _, item in ipairs({ "iron-plate", "copper-plate" }) do
      local head, tail = port(unit, "in", item), port(unit, "out", item)
      T.truthy(head and tail, item .. " head and end")
      T.truthy(head.index ~= tail.index, item .. ": two belts")
    end
    T.truthy(port(unit, "out", "advanced-circuit"), "advanced circuit end")
    T.same(stocked(unit), { "iron-chest:plastic-bar:chest", "iron-chest:plastic-bar:chest" }, "the bot brings plastic and nothing else")
  end)

  T.it("the blue science line: engines and circuits in and on; sulfur by chest, packs left in a chest", function()
    local unit = BlueprintLibrary.get("BlueScienceLine")
    T.same(recipes(unit), { ["chemical-science-pack"] = 1 }, "machines")
    T.eq(#unit.ports, 4, "two heads, two ends")
    for _, item in ipairs({ "engine-unit", "advanced-circuit" }) do
      local head, tail = port(unit, "in", item), port(unit, "out", item)
      T.truthy(head and tail, item .. " head and end")
      T.eq(unit.buildings[head.index].position.y, unit.buildings[tail.index].position.y, item .. ": one belt")
    end
    T.same(stocked(unit), { "iron-chest:sulfur:chest" }, "the bot brings sulfur and nothing else")
    local packs = {}
    for _, output in ipairs(unit.outputs) do packs[#packs + 1] = output.type end
    T.same(packs, { "chemical-science-pack" }, "the bot takes the packs from the chest")
  end)

  T.it("belts of each line enter and leave on the same rows, so copies stack", function()
    for _, name in ipairs({ "EngineLine", "AdvCircuitLine", "BlueScienceLine", "BlueScienceLine2", "BlueScienceBlock" }) do
      local unit = BlueprintLibrary.get(name)
      local heads, ends = {}, {}
      for _, p in ipairs(unit.ports) do
        local belt = unit.buildings[p.index]
        local row = belt.position.y
        if p.kind == "in" then heads[row] = true else ends[row] = true end
      end
      for row in pairs(heads) do
        T.truthy(ends[row], name .. ": a belt that comes in at row " .. row .. " goes on")
      end
      for _, p in ipairs(unit.ports) do
        T.eq(unit.buildings[p.index].type, "transport-belt", name .. " " .. p.item .. ": a belt")
      end
    end
  end)
end)
