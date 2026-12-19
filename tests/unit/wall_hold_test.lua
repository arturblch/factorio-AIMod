local T = require 'tests/lib/testing'
local Lab = require 'tests/lib/lab'

-- The ground held for the furnace wall (Plan:wall_rect, Plan:set_hold in util/floorplan.lua; the planner's chip.js
-- has the same): a free rectangle found before anything is placed, where only furnace blocks (and the belts that
-- join them) may stand.
T.describe("Furnace wall hold", function()
  local box = { x0 = -110, y0 = -110, x1 = 109, y1 = 109 }
  local ORDER = {
    { key = "A", build = { "IronDrills", "IronFurnaces" } },
    { key = "B", build = { "GearAssembler" } },
  }
  local function plan()
    local map = SiteMap.scan(Lab.surface(), game.forces.player, box)
    local P = Floorplan.new{ map = map, stages = ORDER, library = BlueprintLibrary.get, variants = BlueprintLibrary.variants,
      seed = 1, landing = { 0, 0 } }
    P:place_all()
    return P
  end

  T.before_each(function()
    Lab.reset()
    Lab.patch("iron-ore", -30, -36, -12, -6)
  end)

  T.it("finds a rectangle of whole lines, off the ore by the gap, with the wall standing in it", function()
    local P = plan()
    local h = P.hold
    T.truthy(h, "a rectangle is held")
    local lines = (h.x1 - h.x0 + 1) / Floorplan.C.HOLD_LINE_W
    T.eq(lines, math.floor(lines), "a whole number of lines")
    T.truthy(lines >= Floorplan.C.HOLD_MIN and lines <= Floorplan.C.HOLD_LINES, "between the most and the least")
    local g = Floorplan.C.HOLD_ORE
    for k in pairs(P.map.ore) do
      local x, y = SiteMap.unkey(k)
      T.falsy(x >= h.x0 - g and x <= h.x1 + g and y >= h.y0 - g and y <= h.y1 + g, "no ore within the gap of the held ground")
    end
    local furnaces = P.cell["A#2"]
    T.truthy(furnaces.at, "the furnace block is placed")
    T.eq(furnaces.at.y, h.y0, "on the row the rectangle begins at")
    T.truthy(furnaces.at.x >= h.x0 and furnaces.at.x + furnaces.shape.w - 1 <= h.x1, "inside it")
  end)

  T.it("keeps everything else out of it", function()
    local P = plan()
    local h = P.hold
    T.truthy(P.map.hold[SiteMap.key(h.x0, h.y0)], "a corner is held")
    T.falsy(P.map.hold[SiteMap.key(h.x0 - 1, h.y0)], "and not the tile outside")
    local gear = P.cell["B#1"]
    T.truthy(gear.at, "the assembler is placed")
    for _, k in ipairs(gear.bld_keys) do T.falsy(P.map.hold[k], "no assembler tile on held ground") end
    -- a spot inside the rectangle is closed to a cell that is not a furnace block, open to one that is
    local free = P:check(gear, h.x0 + 40, h.y0 + 2)
    T.falsy(free.ok, "an assembler may not stand there")
    local belt = { o = gear, t = gear, from = 1, till = math.huge }
    T.truthy(P.map:closed(belt, h.x0 + 40, h.y0 + 2), "nor a belt of its")
    belt.wall = true
    T.falsy(P.map:closed(belt, h.x0 + 40, h.y0 + 2), "a belt that joins a furnace block may")
  end)

  -- Plan:wall_slots (C.SLOTS, user 2026-12-18): the blocks in the order of C.SLOT_ORDER (copper west of iron; turned round where
  -- the iron patch is the west one), SLOT_GAP between.
  T.it("lays the furnace blocks in the order of the slots, each a gap from the next", function()
    Lab.patch("copper-ore", 20, -36, 36, -6)
    local order = { { key = "A", needs = { researched = { "logistics" } },
      build = { "IronDrillPair", "IronFurnaceLine", "CopperDrillPair", "CopperFurnaceLine" } } }
    local map = SiteMap.scan(Lab.surface(), game.forces.player, box)
    local P = Floorplan.new{ map = map, stages = order, library = BlueprintLibrary.get, variants = BlueprintLibrary.variants,
      seed = 1, landing = { 0, 0 } }
    P:place_all()
    local iron, copper = P.cell["A#2"], P.cell["A#4"]
    T.truthy(iron.at and copper.at, "both placed")
    T.eq(iron.at.y, P.row_y, "on the row")
    T.eq(copper.at.y, P.row_y, "on the row")
    T.eq(iron.at.x + iron.shape.w + Floorplan.C.SLOT_GAP, copper.at.x, "iron straight west of copper (the iron patch is the west one: the order turned round), one gap between")
    local slots = P:wall_slots()
    T.eq(#slots, 2, "a slot for each block the order has")
    T.eq(slots[1].kind, "iron")
    T.eq(slots[2].kind, "copper")
  end)

  T.it("falls back to the first placing where the map has no room for even the least", function()
    local tiny = { x0 = -30, y0 = -40, x1 = 29, y1 = 39 }   -- 60 wide: no room for six lines of 12
    local map = SiteMap.scan(Lab.surface(), game.forces.player, tiny)
    local P = Floorplan.new{ map = map, stages = ORDER, library = BlueprintLibrary.get, variants = BlueprintLibrary.variants,
      seed = 1, landing = { 0, 0 } }
    P:place_all()
    T.eq(P.hold, nil, "nothing held")
    T.truthy(P.cell["A#2"].at, "the furnaces are placed all the same")
  end)
end)
