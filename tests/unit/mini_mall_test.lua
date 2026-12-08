local T = require 'tests/lib/testing'

-- The two small malls of the replay at 12 min, each on a belt of iron plates of its own.
T.describe("The mini malls", function()
  local function count(blueprint, type)
    local n = 0
    for _, building in ipairs(blueprint.buildings) do if building.type == type then n = n + 1 end end
    return n
  end
  local function outputs(blueprint)
    local found = {}
    for _, entry in ipairs(blueprint.outputs) do found[entry.type] = (found[entry.type] or 0) + 1 end
    return found
  end

  T.it("each takes iron plates at one head and sends the rest on", function()
    for _, name in ipairs({ "MiniMallGears", "MiniMallBelts" }) do
      local mall = BlueprintLibrary.get(name)
      T.truthy(mall, name .. " is in the library")
      T.eq(#mall.ports, 2, name)
      T.same({ mall.ports[1].kind, mall.ports[2].kind }, { "in", "out" }, name)
      T.same({ mall.ports[1].item, mall.ports[2].item }, { "iron-plate", "iron-plate" }, name)
      T.eq(mall.buildings[mall.ports[1].index].type, "transport-belt", name .. ": a belt head")
    end
  end)

  T.it("makes gears in two machines, each into a chest", function()
    local mall = BlueprintLibrary.get("MiniMallGears")
    T.eq(count(mall, "assembling-machine-1"), 2)
    T.eq(outputs(mall)["iron-gear-wheel"], 2, "two chests of gears")
  end)

  T.it("makes belts from gears of its own machine, the belts into a chest", function()
    local mall = BlueprintLibrary.get("MiniMallBelts")
    T.eq(count(mall, "assembling-machine-1"), 2)
    T.eq(outputs(mall)["transport-belt"], 1, "one chest of belts")
    T.falsy(outputs(mall)["iron-gear-wheel"], "the gears only go on into the belt machine")
  end)
end)
