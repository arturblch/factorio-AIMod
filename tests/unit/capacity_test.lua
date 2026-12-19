local T = require 'tests/lib/testing'
local Lab = require 'tests/lib/lab'

-- util/capacity.lua: what the ground can be made to mine. The drills a patch holds are counted as the planner's
-- `capacity()` counts them (tools/planner/planner.js); the numbers below were worked out by that count on the same
-- rectangles, apart from the code under test.
T.describe("Capacity", function()
  local box = { x0 = -60, y0 = -60, x1 = 59, y1 = 59 }

  local function plan()
    local map = SiteMap.scan(Lab.surface(), game.forces.player, box)
    return Floorplan.new{ map = map, stages = {}, library = BlueprintLibrary.get, variants = BlueprintLibrary.variants,
      seed = 1, landing = { 0, 0 } }
  end

  T.before_each(function()
    Lab.reset()
    Lab.patch("iron-ore", -30, -36, -12, -6)   -- 19 x 31 tiles: 66 drills, 45 on clean ore
    Lab.patch("iron-ore", 26, 26, 38, 38)      -- 13 x 13: 20, 9
    Lab.patch("copper-ore", 0, 0, 6, 2)        -- 7 x 3: 2, 0
  end)

  T.it("counts the drills a patch holds, near patches first", function()
    local list = plan():capacity()
    T.eq(#list, 3, "three patches")
    T.eq(list[1].ore, "copper-ore", "the nearest to the landing first")
    T.eq(list[1].fit, 2, "copper fit")
    T.eq(list[1].strict, 0, "no drill with its whole area on a patch 3 tiles high")
    T.eq(list[2].ore, "iron-ore")
    T.eq(list[2].fit, 66, "the near iron fit")
    T.eq(list[2].strict, 45, "the near iron strict")
    T.eq(list[3].fit, 20, "the far iron fit")
    T.eq(list[3].strict, 9, "the far iron strict")
    T.truthy(list[2].dist < list[3].dist, "nearest first")
  end)

  T.it("gives the ore a second from the drill's rate and sums the patches of an ore nearest first", function()
    local list = plan():capacity()
    T.near(list[2].ore_s, 33, 1e-9, "66 drills at 0.5")
    local by = Capacity.by_ore(list)
    T.eq(#by["iron-ore"].patches, 2)
    T.eq(by["iron-ore"].fit[1], 66, "the first patch")
    T.eq(by["iron-ore"].fit[2], 86, "both")
    T.near(by["iron-ore"].ore_s[2], 43, 1e-9, "ore a second of both")
  end)

  T.it("says what an ore keeps busy: furnaces, lines of 24, plates", function()
    local s = Capacity.smelting("iron-ore", 7.5, "stone-furnace")
    T.eq(s.furnaces, 24, "24 stone furnaces on a lane of ore")
    T.eq(s.lines, 1)
    local steel = Capacity.smelting("iron-ore", 7.5, "steel-furnace")
    T.eq(steel.furnaces, 12, "steel furnaces work twice as fast")
    T.near(Capacity.line_plates("iron-ore", 3, "stone-furnace"), 22.5, 1e-9, "three lines of stone furnaces")
    T.near(Capacity.line_plates("iron-ore", 3, "steel-furnace"), 45, 1e-9, "and of steel")
    T.eq(Capacity.smelting("stone", 1, "stone-furnace"), nil, "nothing here smelts stone")
  end)

  T.it("checks the ore against the replay's drills at a milestone", function()
    local by = Capacity.by_ore(plan():capacity())
    local rows = Capacity.check(by, "logistic-science-pack")
    local iron, copper, coal
    for _, r in ipairs(rows) do
      if r.ore == "iron-ore" then iron = r elseif r.ore == "copper-ore" then copper = r elseif r.ore == "coal" then coal = r end
    end
    T.eq(iron.need, 60); T.eq(iron.fit, 86); T.truthy(iron.ok, "86 drills of room for the replay's 60")
    T.eq(iron.near, 1, "the nearest patch holds the 60 alone")
    local more = Capacity.check(by, "oil-gathering")[3]
    T.eq(more.ore, "iron-ore"); T.eq(more.need, 161); T.falsy(more.ok, "86 of the 161 at oil")
    T.falsy(copper.ok, "two copper drills of 52")
    T.eq(copper.near, nil, "never")
    T.eq(coal.fit, 0, "no coal on the map")
    T.eq(Capacity.check(by, "no-such-milestone")[1], nil, "nothing needed")
    local text = table.concat(Capacity.report(plan():capacity()), "\n")
    T.truthy(text:find("short for logistic%-science%-pack"), "the report names the shortfall")
  end)
end)
