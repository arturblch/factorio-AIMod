local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

local function per_minute(production_block, item) return production_block:productionRate(item) * 60 end

-- A working production block of `template` on a 2x2 patch of `ore` at tiles (x..x+1, 0..1),
-- registered with player 1's resource manager.
local function built(template, ore, x)
  Lab.patch(ore, x, 0, x + 1, 1)
  local production_block = template:instantiate()
  for i, building in ipairs(production_block.buildings) do
    building.entity = Lab.entity(building.type, { x + building.position.x, building.position.y })
  end
  storage.resource_managers[1]:register_source(ProductionBlockResourceSource:new{ production_block = production_block })
  return production_block
end

T.describe("Furnace production blocks", function()
  local cases = {
    { BurnerToFurnaceBlock, "iron-ore", "iron-plate" },
    { BurnerToFurnaceCopperBlock, "copper-ore", "copper-plate" },
  }

  T.it("share one layout, with their own ore and product", function()
    for _, case in ipairs(cases) do
      local production_block, ore, product = case[1], case[2], case[3]
      T.eq(production_block.resource, ore, production_block.name .. " resource")
      T.same({ production_block.geometry[1].resource, production_block.geometry[4].resource, production_block.geometry[5].resource },
        { ore, ore, nil }, production_block.name .. " geometry")
      T.same(production_block.outputs, { { building = 2, type = product, slot = "output" } }, production_block.name .. " output")
      T.same(production_block.buildings, BurnerToFurnaceBlock.buildings, production_block.name .. " buildings")
    end
  end)

  T.it("go on their own ore only", function()
    Lab.reset()
    local player = Fakes.player{ surface = Lab.surface() }
    Lab.patch("copper-ore", 10, 10, 11, 11)
    local function can_build(production_block)
      return BuildProductionBlockTask:new{ production_block = production_block }:canBuildAtPosition(player, { x = 10.5, y = 10.5 })
    end
    T.truthy(can_build(BurnerToFurnaceCopperBlock), "copper production block on copper")
    T.falsy(can_build(BurnerToFurnaceBlock), "iron production block on copper")
  end)
end)

T.describe("ProductionBlock:productionRate", function()
  T.it("is what the drill mines when the furnace could do more", function()
    -- burner drill: 0.25 ore/s; stone furnace: a plate per 3.2 s = 0.3125/s
    T.near(per_minute(BurnerToFurnaceBlock, "iron-plate"), 15, 1e-6, "iron plates")
    T.near(per_minute(BurnerToFurnaceCopperBlock, "copper-plate"), 15, 1e-6, "copper plates")
  end)

  T.it("counts what a coal production block burns itself", function()
    -- 2 drills x 0.25 coal/s = 30/min, each burns 150 kW of 4 MJ coal = 2.25/min
    T.near(per_minute(BurnerToBurnerBlock, "coal"), 25.5, 1e-6, "coal")
  end)

  T.it("is 0 for what the production block doesn't make", function()
    T.eq(per_minute(BurnerToFurnaceBlock, "copper-plate"), 0, "copper from iron")
    T.eq(per_minute(BurnerToFurnaceBlock, "iron-ore"), 0, "ore isn't an output")
    T.eq(per_minute(BurnerToBurnerBlock, "iron-plate"), 0, "plates from coal")
  end)
end)

