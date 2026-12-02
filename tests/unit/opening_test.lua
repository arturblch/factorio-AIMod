local T = require 'tests/lib/testing'
local OPENING = require 'tests/opening'

T.describe("The opening order", function()
  local order = BuildOrderTask.ORDERS.opening

  T.it("adds up to the opening test's goal", function()
    local ores = { ["iron-ore"] = "iron", ["copper-ore"] = "copper", coal = "coal", stone = "stone" }
    local count = { iron = 0, copper = 0, coal = 0, stone = 0, furnaces = 0 }
    for _, name in ipairs(order) do
      local module = ModuleLibrary.get(name)
      for _, building in ipairs(module.buildings) do
        if building.type == "stone-furnace" then
          count.furnaces = count.furnaces + 1
        elseif building.type ~= "wooden-chest" then
          T.eq(building.type, "burner-mining-drill", name .. ": burner drills and furnaces only")
          local key = ores[building.resource or module.resource]
          count[key] = count[key] + 1
        end
      end
    end
    -- a chest takes the stone: the only other building
    T.same(count, OPENING.goal)
  end)

  T.it("researches nothing and is judged by the opening checks", function()
    T.eq(order.check, "opening")
    T.same(BuildOrderTask.roadmap(game.forces.player, order.research), {})
    for _, key in ipairs(OPENING.keys) do
      T.truthy(OPENING.goal[key] > 0 and OPENING.reached[key], key)
    end
  end)
end)
