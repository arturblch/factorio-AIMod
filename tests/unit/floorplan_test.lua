local T = require 'tests/lib/testing'
local Lab = require 'tests/lib/lab'

-- util/floorplan.lua on the lab surface: a drill column with its furnace block
-- and an assembler after it, laid out as a chip.
T.describe("Floorplan", function()
  local INF = math.huge
  local box = { x0 = -40, y0 = -40, x1 = 39, y1 = 39 }

  local function plan(stages, seed)
    local map = SiteMap.scan(Lab.surface(), game.forces.player, box)
    local P = Floorplan.new{ map = map, stages = stages, library = BlueprintLibrary.get, variants = BlueprintLibrary.variants,
      seed = seed or 1, landing = { 0, 0 } }
    return P, P:place_all()
  end
  local ORDER = {
    { key = "A", build = { "IronDrills", "IronFurnaces" } },
    { key = "B", build = { "GearAssembler" } },
  }

  T.before_each(function()
    Lab.reset()
    Lab.patch("iron-ore", -30, -36, -12, -6)
  end)

  T.it("places every cell with no two buildings on one tile and feeds every head", function()
    local P, stats = plan(ORDER)
    T.eq(stats.placed, 3, "all placed")
    T.eq(stats.no_way, 0, "every belt has a way")
    for k, list in pairs(P.map.bld) do
      T.truthy(#list <= 1, "one building a tile")
    end
    for _, n in ipairs(P.nets) do
      for _, t in ipairs(n.path.tiles) do
        T.falsy(P.map.bld[SiteMap.key(t[1], t[2])], "no belt under a building")
      end
    end
    local items = {}
    for _, n in ipairs(P.nets) do items[n.t.name .. "|" .. n.item] = n.o.name end
    T.eq(items["IronFurnaces|iron-ore"], "IronDrills", "the furnaces fed by the column")
    T.eq(items["GearAssembler|iron-plate"], "IronFurnaces", "the gears by the furnaces")
  end)

  T.it("keeps off the far ore in the first stages: of each ore only the patch nearest the landing", function()
    Lab.patch("iron-ore", 26, 26, 38, 38) -- a second iron patch, further from (0, 0)
    local stages = {
      { key = "A", milestone = "electric-mining-drill", build = { "IronDrills" } },
      { key = "B", milestone = "steel-processing", build = { "IronDrills" } },
    }
    local P = plan(stages)
    T.eq(P.far_upto, 1, "closed up to the last stage of the milestone")
    local rects = P:far_rects()
    T.eq(#rects, 1, "one far patch")
    T.eq(rects[1].ore, "iron-ore")
    T.truthy(rects[1].x0 <= 26 - Floorplan.C.FAR_MARGIN and rects[1].x1 >= 38, "round the second patch")
    T.falsy(rects[1].x0 <= -12 and rects[1].x1 >= -30, "not the near one")
    local first = P.cell["A#1"]
    T.truthy(first.at, "the first column is placed")
    for _, part in ipairs(first.shape.parts) do
      for x = first.at.x + part.x0, first.at.x + part.x1 do
        for y = first.at.y + part.y0, first.at.y + part.y1 do
          T.falsy(x >= rects[1].x0 and x <= rects[1].x1 and y >= rects[1].y0 and y <= rects[1].y1, "off the far patch")
        end
      end
    end
  end)

  T.it("closes nothing when the stages name no milestone to close until", function()
    Lab.patch("iron-ore", 26, 26, 38, 38)
    local P = plan(ORDER)
    T.eq(P.far_upto, 0)
    T.eq(P:far_set(), nil)
  end)

  T.it("keeps ten tiles of belt between a drill column and its furnaces", function()
    local P = plan(ORDER)
    for _, n in ipairs(P.nets) do
      if n.item == "iron-ore" then T.truthy(#n.path.tiles >= Floorplan.C.ORE_GAP, "at least ORE_GAP tiles") end
    end
  end)

  T.it("keeps the drills on their ore and everything else off it", function()
    local P = plan(ORDER)
    for _, c in ipairs(P.cells) do
      T.truthy(c.at and c.res.ok, c.id .. " fitted where it was put")
      for _, p in ipairs(c.shape.parts) do
        for x = c.at.x + p.x0, c.at.x + p.x1 do
          for y = c.at.y + p.y0, c.at.y + p.y1 do
            if not c.bp.resource then T.falsy(P.map.ore[SiteMap.key(x, y)], c.id .. " off the ore") end
          end
        end
        if p.mines and not c.res.skip[p.index] then
          T.eq(P.map.ore[SiteMap.key(c.at.x + p.mines.x0, c.at.y + p.mines.y0)], "iron-ore", "a drill on its ore")
        end
      end
    end
  end)

  T.it("puts a red science at each burner column, the next column leaving it room", function()
    local P = plan({
      { key = "A", build = { "IronColumn4", "IronColumn4", "IronColumn4" } },
      { key = "B", build = { "RedScienceAtColumn", "RedScienceAtColumn", "RedScienceAtColumn" } },
    })
    for k = 1, 3 do
      local c = P.cell["B#" .. k]
      T.truthy(c.at, c.id .. " placed")
      T.truthy(c.layout, c.id .. " in one of its layouts")
    end
    for k, list in pairs(P.map.bld) do
      T.truthy(#list <= 1, "one building a tile")
    end
  end)

  T.it("gives the same plan for the same map and seed", function()
    local P1 = plan(ORDER, 7)
    local P2 = plan(ORDER, 7)
    for i, c in ipairs(P1.cells) do T.same(P2.cells[i].at, c.at, c.id) end
  end)

  T.it("places one cell anew where its spot is taken, the rest where they were", function()
    local P = plan(ORDER)
    local block = P.cell["A#2"]
    local was = { x = block.at.x, y = block.at.y }
    -- something of ours stands on its spot now
    local head = block.shape.ports["in"]["iron-ore"]
    Lab.entity("wooden-chest", { block.at.x + head.x + 0.5, block.at.y + head.y + 0.5 })
    local map = SiteMap.scan(Lab.surface(), game.forces.player, box)
    local Q = Floorplan.new{ map = map, stages = ORDER, library = BlueprintLibrary.get, seed = 1, landing = { 0, 0 } }
    for _, c in ipairs(P.cells) do
      if c.id ~= "A#2" then Q.cell[c.id].at = { x = c.at.x, y = c.at.y }; Q:put(Q.cell[c.id]) end
    end
    local s = Q.cell["A#2"]
    local n = Q:net(Q.cell["A#1"], s, "iron-ore", 5)
    local cands = Q:candidates(s, { n })
    T.truthy(#cands > 0, "a spot")
    T.falsy(cands[1].x == was.x and cands[1].y == was.y, "not the old one")
  end)
end)

-- A power line by a lake, the landing to one side of it: the rows' coal belt faces the landing.
T.describe("Floorplan.far", function()
  local Fakes = require 'tests/lib/fakes'
  T.it("closes the far ore until the stages of its milestone are past", function()
    local player = Fakes.player{}
    storage.floorplan = { [player.index] = { stage_index = {}, far = { upto = 3, rects = { { ore = "iron-ore", x0 = 10, y0 = 10, x1 = 20, y1 = 20 } } } } }
    storage.floorplan_stage = { [player.index] = 2 }
    T.truthy(Floorplan.far(player, 15.5, 12.5), "on the far patch, stage 2")
    T.truthy(Floorplan.far(player, 20.5, 20.5), "its last tile")
    T.falsy(Floorplan.far(player, 21.5, 15.5), "beside it")
    storage.floorplan_stage[player.index] = 3
    T.truthy(Floorplan.far(player, 15.5, 12.5), "still closed in the last stage")
    storage.floorplan_stage[player.index] = 4
    T.falsy(Floorplan.far(player, 15.5, 12.5), "open once past it")
    storage.floorplan = nil
    T.falsy(Floorplan.far(player, 15.5, 12.5), "no plan, nothing closed")
  end)
end)
