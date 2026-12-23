local T = require 'tests/lib/testing'

-- The end of the game: rocket fuel, concrete and the silo (blueprints/src, made by tools/make-rocket.js).
T.describe("The rocket blueprints", function()
  local function count(blueprint, key)
    local made = {}
    for _, building in ipairs(blueprint.buildings) do
      if building[key] then made[building[key]] = (made[building[key]] or 0) + 1 end
    end
    return made
  end
  local function stocked(blueprint)
    local items = {}
    for _, input in ipairs(blueprint.inputs) do
      if input.slot == "chest" then items[input.type] = (items[input.type] or 0) + 1 end
    end
    return items
  end

  T.it("are in the library without errors", function()
    for _, name in ipairs({ "RocketFuelLine", "ConcretePlant", "RocketSilo", "RocketSiloChests" }) do
      T.truthy(BlueprintLibrary.get(name), name .. " listed")
      T.same(BlueprintLibrary.checks(name).errors, {}, name .. " errors")
      for _, warning in ipairs(BlueprintLibrary.checks(name).warnings) do
        T.truthy(warning:find("carries nothing"), name .. ": " .. warning)
      end
    end
  end)

  T.it("rocket fuel: two solid fuel plants into four machines, off by a belt, light oil by one pipe", function()
    local unit = BlueprintLibrary.get("RocketFuelLine")
    T.same(count(unit, "recipe"), { ["solid-fuel-from-light-oil"] = 2, ["rocket-fuel"] = 4 })
    T.eq(#unit.ports, 1)
    T.eq(unit.ports[1].kind .. " " .. unit.ports[1].item, "out rocket-fuel")
    T.eq(unit.fluid_in, "light-oil")
    T.eq(unit.buildings[unit.fluid_in_at].type, "pipe")
    T.same(stocked(unit), {})
    -- (the mod knows no rate of what machines put on a belt: the engines' neither)
    T.eq(unit:portRate("out", "rocket-fuel"), BlueprintLibrary.get("EngineLine"):portRate("out", "engine-unit"))
  end)

  T.it("concrete: bricks and ore from a chest each, the 1000 of a silo into a third", function()
    local unit = BlueprintLibrary.get("ConcretePlant")
    T.same(stocked(unit), { ["stone-brick"] = 1, ["iron-ore"] = 1 })
    T.eq(#unit.outputs, 1)
    T.eq(unit.outputs[1].type, "concrete")
    T.eq(unit.buildings[unit.outputs[1].building].bar, 10)
    T.eq(unit.generates, false, "it makes no power")
  end)

  T.it("the silo: a head for each item, or chests; nothing for the bot to take", function()
    local belts, chests = BlueprintLibrary.get("RocketSilo"), BlueprintLibrary.get("RocketSiloChests")
    local ports = {}
    for i, port in ipairs(belts.ports) do ports[i] = port.kind .. " " .. port.item end
    T.same(ports, { "in processing-unit", "in low-density-structure", "in rocket-fuel" })
    T.same(stocked(chests), { ["processing-unit"] = 1, ["low-density-structure"] = 2, ["rocket-fuel"] = 5 })
    T.eq(#belts.outputs + #chests.outputs, 0)
  end)
end)
