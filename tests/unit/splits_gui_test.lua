local T = require 'tests/lib/testing'

T.describe("SplitsGui", function()
  T.it("tells ticks as m:ss, from an hour on as h:mm:ss", function()
    T.same({ SplitsGui.clock(0), SplitsGui.clock(59), SplitsGui.clock(8.4 * 3600), SplitsGui.clock(3600 * 61 + 60 * 5) },
      { "0:00", "0:00", "8:24", "1:01:05" })
    T.same({ SplitsGui.delta(90 * 60), SplitsGui.delta(-30 * 60) }, { "+1:30", "-0:30" })
  end)

  T.it("keeps the first tick a milestone's research finished, nothing else", function()
    SplitsGui.research_finished("automation", 600)
    SplitsGui.research_finished("automation", 900)
    SplitsGui.research_finished("logistics", 700)
    T.same(storage.milestone_ticks, { automation = 600 })
  end)

  T.it("shows the time, the seed and a row per milestone", function()
    local player = game.get_player(1)
    if player.gui.left.aimod_splits then player.gui.left.aimod_splits.destroy() end
    storage.milestone_ticks = { automation = 10 * 3600 }
    SplitsGui.update(player)
    local frame = player.gui.left.aimod_splits
    local splits = frame.splits
    T.same({ splits["automation/time"].caption, splits["automation/delta"].caption },
      { "10:00", "+1:36" })
    T.eq(#splits.children, 4 * (#Milestone.list() + 1))
    T.eq(frame.seed.caption, "Seed " .. player.surface.map_gen_settings.seed)
    frame.destroy()
  end)
end)
