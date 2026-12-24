local T = require 'tests/lib/testing'
local Lab = require 'tests/lib/lab'
local Recorder = require 'tests/recorder'

T.describe("The run record", function()
  T.it("counts what the force has made since the start, for the checkpoints", function()
    local force, surface = game.forces.player, Lab.surface()
    local before = Recorder.made(force, surface)
    for _, name in ipairs(Recorder.MADE) do T.truthy(before[name], name .. " is told, made or not") end
    local statistics = force.get_item_production_statistics(surface)
    statistics.set_input_count("steel-plate", before["steel-plate"] + 7)
    local after = Recorder.made(force, surface)
    statistics.set_input_count("steel-plate", before["steel-plate"])
    T.eq(after["steel-plate"] - before["steel-plate"], 7, "steel")
    T.eq(after["advanced-circuit"] - before["advanced-circuit"], 0, "nothing else")
  end)
end)
