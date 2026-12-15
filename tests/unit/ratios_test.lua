local T = require 'tests/lib/testing'
require 'util/ratios'

-- The 2.1 rates the plan of the base counts its flows by (CLAUDE.md "Ratios"). A failure here after
-- a version bump means the table there is out of date too.
T.describe("Ratios", function()
  T.it("rates of single buildings", function()
    T.near(Ratios.belt("transport-belt"), 15, 1e-9, "yellow belt")
    T.near(Ratios.drill("electric-mining-drill", "iron-ore"), 0.5, 1e-9, "electric drill")
    T.near(Ratios.drill("burner-mining-drill", "iron-ore"), 0.25, 1e-9, "burner drill")
    T.near(Ratios.makes("stone-furnace", "iron-plate", "iron-plate"), 0.3125, 1e-9, "stone furnace")
    T.near(Ratios.uses("assembling-machine-1", "automation-science-pack", "iron-gear-wheel"), 0.1, 1e-9, "gears a red machine takes")
  end)
end)
