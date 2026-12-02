local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

local function per_minute(module, item) return module:productionRate(item) * 60 end

-- A working module of `template` on a 2x2 patch of `ore` at tiles (x..x+1, 0..1),
-- registered with player 1's resource manager.
local function built(template, ore, x)
  Lab.patch(ore, x, 0, x + 1, 1)
  local module = template:instantiate()
  for i, building in ipairs(module.buildings) do
    building.entity = Lab.entity(building.type, { x + building.position.x, building.position.y })
  end
  storage.resource_managers[1]:register_source(ModuleResourceSource:new{ module = module })
  return module
end

T.describe("Furnace modules", function()
  local cases = {
    { BurnerToFurnaceModule, "iron-ore", "iron-plate" },
    { BurnerToFurnaceCopperModule, "copper-ore", "copper-plate" },
  }

  T.it("share one layout, with their own ore and product", function()
    for _, case in ipairs(cases) do
      local module, ore, product = case[1], case[2], case[3]
      T.eq(module.resource, ore, module.name .. " resource")
      T.same({ module.geometry[1].resource, module.geometry[4].resource, module.geometry[5].resource },
        { ore, ore, nil }, module.name .. " geometry")
      T.same(module.outputs, { { building = 2, type = product, slot = "output" } }, module.name .. " output")
      T.same(module.buildings, BurnerToFurnaceModule.buildings, module.name .. " buildings")
    end
  end)

  T.it("go on their own ore only", function()
    Lab.reset()
    local player = Fakes.player{ surface = Lab.surface() }
    Lab.patch("copper-ore", 10, 10, 11, 11)
    local function can_build(module)
      return BuildModuleTask:new{ module = module }:canBuildAtPosition(player, { x = 10.5, y = 10.5 })
    end
    T.truthy(can_build(BurnerToFurnaceCopperModule), "copper module on copper")
    T.falsy(can_build(BurnerToFurnaceModule), "iron module on copper")
  end)
end)

T.describe("BaseModule:productionRate", function()
  T.it("is what the drill mines when the furnace could do more", function()
    -- burner drill: 0.25 ore/s; stone furnace: a plate per 3.2 s = 0.3125/s
    T.near(per_minute(BurnerToFurnaceModule, "iron-plate"), 15, 1e-6, "iron plates")
    T.near(per_minute(BurnerToFurnaceCopperModule, "copper-plate"), 15, 1e-6, "copper plates")
  end)

  T.it("counts what a coal module burns itself", function()
    -- 2 drills x 0.25 coal/s = 30/min, each burns 150 kW of 4 MJ coal = 2.25/min
    T.near(per_minute(BurnerToBurnerModule, "coal"), 25.5, 1e-6, "coal")
  end)

  T.it("is 0 for what the module doesn't make", function()
    T.eq(per_minute(BurnerToFurnaceModule, "copper-plate"), 0, "copper from iron")
    T.eq(per_minute(BurnerToFurnaceModule, "iron-ore"), 0, "ore isn't an output")
    T.eq(per_minute(BurnerToBurnerModule, "iron-plate"), 0, "plates from coal")
  end)
end)

