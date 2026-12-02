local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

local function per_minute(blueprint, item) return blueprint:productionRate(item) * 60 end

-- A working blueprint of `template` on a 2x2 patch of `ore` at tiles (x..x+1, 0..1),
-- registered with player 1's resource manager.
local function built(template, ore, x)
  Lab.patch(ore, x, 0, x + 1, 1)
  local blueprint = template:instantiate()
  for i, building in ipairs(blueprint.buildings) do
    building.entity = Lab.entity(building.type, { x + building.position.x, building.position.y })
  end
  storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
  return blueprint
end

T.describe("Furnace blueprints", function()
  local cases = {
    { BurnerToFurnaceBlueprint, "iron-ore", "iron-plate" },
    { BurnerToFurnaceCopperBlueprint, "copper-ore", "copper-plate" },
  }

  T.it("share one layout, with their own ore and product", function()
    for _, case in ipairs(cases) do
      local blueprint, ore, product = case[1], case[2], case[3]
      T.eq(blueprint.resource, ore, blueprint.name .. " resource")
      T.same({ blueprint.geometry[1].resource, blueprint.geometry[4].resource, blueprint.geometry[5].resource },
        { ore, ore, nil }, blueprint.name .. " geometry")
      T.same(blueprint.outputs, { { building = 2, type = product, slot = "output" } }, blueprint.name .. " output")
      T.same(blueprint.buildings, BurnerToFurnaceBlueprint.buildings, blueprint.name .. " buildings")
    end
  end)

  T.it("go on their own ore only", function()
    Lab.reset()
    local player = Fakes.player{ surface = Lab.surface() }
    Lab.patch("copper-ore", 10, 10, 11, 11)
    local function can_build(blueprint)
      return BuildBlueprintTask:new{ blueprint = blueprint }:canBuildAtPosition(player, { x = 10.5, y = 10.5 })
    end
    T.truthy(can_build(BurnerToFurnaceCopperBlueprint), "copper blueprint on copper")
    T.falsy(can_build(BurnerToFurnaceBlueprint), "iron blueprint on copper")
  end)
end)

T.describe("Blueprint:productionRate", function()
  T.it("is what the drill mines when the furnace could do more", function()
    -- burner drill: 0.25 ore/s; stone furnace: a plate per 3.2 s = 0.3125/s
    T.near(per_minute(BurnerToFurnaceBlueprint, "iron-plate"), 15, 1e-6, "iron plates")
    T.near(per_minute(BurnerToFurnaceCopperBlueprint, "copper-plate"), 15, 1e-6, "copper plates")
  end)

  T.it("counts what a coal blueprint burns itself", function()
    -- 2 drills x 0.25 coal/s = 30/min, each burns 150 kW of 4 MJ coal = 2.25/min
    T.near(per_minute(BurnerToBurnerBlueprint, "coal"), 25.5, 1e-6, "coal")
  end)

  T.it("is 0 for what the blueprint doesn't make", function()
    T.eq(per_minute(BurnerToFurnaceBlueprint, "copper-plate"), 0, "copper from iron")
    T.eq(per_minute(BurnerToFurnaceBlueprint, "iron-ore"), 0, "ore isn't an output")
    T.eq(per_minute(BurnerToBurnerBlueprint, "iron-plate"), 0, "plates from coal")
  end)
end)

