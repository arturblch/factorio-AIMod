local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

T.describe("Milestone", function()
  T.it("lists the solver's milestones in order, up to a technology", function()
    local all = Milestone.list()
    T.eq(all[1].tech, "automation")
    local upto = Milestone.upto("electric-mining-drill")
    T.same({ #upto, upto[#upto].tech }, { 2, "electric-mining-drill" })
    T.eq(Milestone.get("automation"), all[1])
    T.eq(Milestone.get("no-such-tech"), nil)
  end)

  T.it("is reached once its technology is researched, and nothing else", function()
    local milestone = Milestone.get("automation")
    local force = { technologies = { automation = { researched = false } } }
    T.falsy(milestone:reached(force))
    force.technologies.automation.researched = true
    T.truthy(milestone:reached(force))
  end)

  T.it("counts the buildings that stand against what the milestone needs", function()
    Lab.reset()
    Lab.patch("iron-ore", 0, 0, 1, 1)
    Lab.entity("burner-mining-drill", { 0, 0 })
    Lab.entity("stone-furnace", { 3, 0 })
    local player = Fakes.player{ surface = Lab.surface() }
    local standing = Milestone.standing(player)
    T.same({ standing.iron, standing.furnaces, standing.labs }, { 1, 1, 0 })
  end)
end)
