local T = require 'tests/lib/testing'
local Lab = require 'tests/lib/lab'

-- The labs in the plan and the line rule (util/floorplan.lua: kind "lab", Plan:place_lab, a stage's `reserve`;
-- Plan:line_hit, Plan:root_across; the planner's chip.js has the same, tools/planner/labs.js and align.js measure them).
T.describe("Labs and plate lines in the plan", function()
  local box = { x0 = -110, y0 = -110, x1 = 109, y1 = 109 }
  local function plan(stages)
    local map = SiteMap.scan(Lab.surface(), game.forces.player, box)
    local P = Floorplan.new{ map = map, stages = stages, library = BlueprintLibrary.get, variants = BlueprintLibrary.variants,
      seed = 1, landing = { 0, 0 } }
    P:place_all()
    return P
  end

  T.before_each(function()
    Lab.reset()
    Lab.patch("iron-ore", -30, -36, -12, -6)
  end)

  T.it("makes a LabRow a cell of the plan, a PackStation stays a net", function()
    T.eq(Floorplan.kind_of(BlueprintLibrary.get("LabRow")), "lab")
    T.eq(Floorplan.kind_of(BlueprintLibrary.get("PackStation")), "net")
  end)

  T.it("places the labs of a stage as a field of columns, and keeps the reserved ones", function()
    local rows = {}
    for i = 1, 8 do rows[i] = "LabRow" end
    local P = plan({ { key = "A", build = { "LabRow" }, reserve = rows } })
    local list = { P.cell["A#1"] }
    for i = 1, 8 do list[#list + 1] = P.cell["A#r" .. i] end
    T.eq(#list, 9, "nine rows in the plan")
    for i, c in ipairs(list) do
      T.truthy(c.at, "row " .. i .. " has a spot")
      T.eq(c.kind, "lab")
      T.eq(c.reserve, i > 1 and true or nil, "only the extra ones are kept, never built")
    end
    -- a column of LAB_COLUMN rows one below the other (a row and a tile between), the rest in the next column across
    local first = list[1]
    local column, other = {}, {}
    for _, c in ipairs(list) do
      if(c.at.x == first.at.x) then column[#column + 1] = c; else other[#other + 1] = c; end
    end
    T.eq(#column, Floorplan.C.LAB_COLUMN, "the first column is full")
    T.eq(#other, 2, "two in the next")
    for i = 2, #column do
      T.eq(column[i].at.y - column[i - 1].at.y, first.shape.h + 1, "the rows follow one another")
    end
    T.eq(math.abs(other[1].at.x - first.at.x), first.shape.w + 1, "the next column is beside the first")
    T.eq(other[1].at.y, other[2].at.y - first.shape.h - 1, "and runs the same way")
    -- the ground is theirs: nothing else is put there
    for _, c in ipairs(list) do
      T.eq(#P.map.bld[SiteMap.key(c.at.x, c.at.y)], 1, "one cell on a tile of a row")
    end
  end)

  T.it("keeps rows for the stages its `serves` names, in the order of the stages, and nobody else takes them", function()
    local keep = { { name = "LabRow", serves = { C = 1, B = 2 } } }
    local P = plan({ { key = "A", build = { "LabRow" }, reserve = keep },
      { key = "B", build = { "GearAssembler" } }, { key = "C", build = { "GearAssembler" } } })
    local owners = {}
    for i = 1, 3 do owners[i] = P.cell["A#r" .. i].serves end
    T.same(owners, { "B", "B", "C" }, "B is before C in the order")
    T.eq(P.cell["A#r4"], nil, "three rows, as `serves` says")
    -- a stage that is not in the order yet still has its rows kept, after those that are
    local later = plan({ { key = "A", build = { "LabRow" }, reserve = { { name = "LabRow", serves = { R158 = 1, R129 = 2 } } } } })
    for i = 1, 3 do T.truthy(later.cell["A#r" .. i] and later.cell["A#r" .. i].reserve, "row " .. i .. " kept") end
  end)

  T.it("lets the stage named in `serves` take its rows where they were planned, and no other stage", function()
    local keep = function() return { { name = "LabRow", serves = { B = 2, C = 1 } } } end
    local kept = plan({ { key = "A", build = { "LabRow" }, reserve = keep() }, { key = "B", build = { "GearAssembler" } },
      { key = "C", build = { "GearAssembler" } } })
    local spot = {}
    for i = 1, 3 do spot[i] = kept.cell["A#r" .. i].at end
    T.truthy(spot[1] and spot[2] and spot[3], "the kept rows have spots")
    -- B builds three rows: the two it is kept for, and a third that has no ground of its own held; D builds one, not named
    local P = plan({ { key = "A", build = { "LabRow" }, reserve = keep() },
      { key = "B", build = { "LabRow", "LabRow", "LabRow" } }, { key = "C", build = { "GearAssembler" } },
      { key = "D", build = { "LabRow" } } })
    T.eq(P.cell["A#r1"], nil, "the first row is B#1 now")
    T.eq(P.cell["A#r2"], nil, "the second is B#2")
    T.truthy(P.cell["A#r3"] and P.cell["A#r3"].reserve, "the third is C's, still kept")
    for i = 1, 2 do
      local c = P.cell["B#" .. i]
      T.eq(c.reserve, nil, "built, no longer kept")
      T.eq(c.from, 1, "its ground is held from the stage that kept it")
      T.same({ c.at.x, c.at.y }, { spot[i].x, spot[i].y }, "on the spot it was planned")
    end
    T.eq(P.cell["B#3"].from, 2, "the third row of B has nothing kept: its own stage")
    T.eq(P.cell["D#1"].from, 4, "D is not named: nothing of the kept rows")
  end)

  T.it("keeps a stage's reserved rows when the stage is through", function()
    local fp = { cells = { ["A#1"] = { name = "LabRow", built = true }, ["A#r1"] = { name = "LabRow", reserve = true },
      ["A#2"] = { name = "GearAssembler" } }, nets = {}, reserved = {} }
    local player = { index = 1 }
    storage.floorplan = { [player.index] = fp }
    Floorplan.release_unbuilt(player, "A")
    T.truthy(fp.cells["A#1"], "built stays")
    T.truthy(fp.cells["A#r1"], "reserved stays")
    T.eq(fp.cells["A#2"], nil, "an unbuilt blueprint is let go")
    storage.floorplan = nil
  end)

  T.it("counts a plate head in the line of its furnace column's output", function()
    local P = plan({ { key = "A", build = { "IronDrills", "IronFurnaces" } }, { key = "B", build = { "GearAssembler" } } })
    local f, g = P.cell["A#2"], P.cell["B#1"]
    T.truthy(f.at and g.at, "placed")
    local out, head = f.shape.ports.out["iron-plate"], g.shape.ports["in"]["iron-plate"]
    local net = P:net(f, g, "iron-plate", 1)
    T.eq(P:root_across(f, "iron-plate"), P:across(f.at.x + out.x, f.at.y + out.y), "the column's own output")
    local was = g.at
    local function hit(dx)
      g.at = { x = f.at.x + out.x - head.x + dx, y = f.at.y + f.shape.h }
      return P:line_hit(g, { net })
    end
    T.eq(hit(0), 1, "straight under the output")
    T.eq(hit(Floorplan.C.LINE_TOL), 1, "two tiles off")
    T.eq(hit(Floorplan.C.LINE_TOL + 1), 0, "three tiles off")
    local bonus = Floorplan.C.LINE_BONUS
    Floorplan.C.LINE_BONUS = 0
    T.eq(hit(0), 0, "off when the bonus is 0")
    Floorplan.C.LINE_BONUS = bonus
    g.at = was
  end)
end)
