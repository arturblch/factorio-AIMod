local T = require 'tests/lib/testing'
local Lab = require 'tests/lib/lab'
local Fakes = require 'tests/lib/fakes'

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

  T.it("stands the copies a stage builds one after another as one block, each on the end of the one before", function()
    local P, stats = plan({ ORDER[1], { key = "B", build = { "RedScienceLine", "RedScienceLine", "RedScienceLine" } } })
    T.eq(stats.no_way, 0, "every belt has a way")
    local first = P.cell["B#1"]
    for k = 2, 3 do
      local c = P.cell["B#" .. k]
      T.truthy(c and c.at, c.id .. " a cell of its own again")
      T.same({ c.at.x, c.at.y }, { first.at.x, first.at.y + 11 * (k - 1) }, c.id .. " straight under the one before")
      T.eq(c.at.after, Floorplan.ALL, c.id .. ": both heads in line")
      T.truthy(c.res.ok, c.id .. " fits")
    end
    local joined = 0
    for _, n in ipairs(P.nets) do
      if n.o.name == "RedScienceLine" then
        joined = joined + 1
        T.eq(#n.path.tiles, 0, n.id .. ": no belt to lay")
      end
    end
    T.eq(joined, 4, "iron and copper, from the first to the second and on to the third")
    for i, c in ipairs(P.cells) do T.eq(c.n, i, "numbered in the order of building") end
  end)

  T.it("stacks only what passes on all it takes, straight", function()
    local function step(name) return Floorplan.stack_step(Floorplan.shape(BlueprintLibrary.get(name))) end
    T.same(step("GearAssembler"), { 0, 3 })
    T.same(step("PackStation"), { 0, 16 })
    T.eq(step("PreGreenScience"), nil, "keeps its copper")
    T.eq(step("SteelFurnaces"), nil, "coal goes by the bus")
    T.eq(step("IronFurnaceLine"), nil, "sends plates, not ore")
  end)

  T.it("keeps the copies as cells of their own in a plan taken up again (sections)", function()
    local map = SiteMap.scan(Lab.surface(), game.forces.player, box)
    local Q = Floorplan.new{ map = map, stages = { { key = "B", build = { "GearAssembler", "GearAssembler" } } },
      library = BlueprintLibrary.get, seed = 1, landing = { 0, 0 }, sections = true }
    T.eq(#Q.cells, 2)
    T.truthy(Q.cell["B#2"], "the slot the bot asks for")
  end)

  T.it("stands the furnace blocks against one another, one wall", function()
    Lab.patch("iron-ore", 8, -36, 26, -6)
    local P = plan({ { key = "A", build = { "IronDrills", "IronFurnaces" } }, { key = "B", build = { "IronDrills", "IronFurnaces" } } })
    local a, b = P.cell["A#2"], P.cell["B#2"]
    T.truthy(a.at and b.at, "both placed")
    T.eq(a.at.y, b.at.y, "level")
    local gap = math.max(a.at.x, b.at.x) - math.min(a.at.x, b.at.x) - a.shape.w
    T.truthy(gap >= Floorplan.C.WALL_GAP and gap <= Floorplan.C.WALL_GAPS, "side by side, " .. gap .. " tiles between")
  end)

  T.it("the game takes a copy right on the end of the one before, all its heads in line", function()
    local unit = BlueprintLibrary.get("RedScienceLine")
    for _, b in ipairs(unit.buildings) do
      Lab.surface().create_entity{ name = b.type, position = { b.position.x, b.position.y }, direction = b.direction, force = "player" }
    end
    local player = Fakes.player{ surface = Lab.surface() }
    local task = BuildBlueprintTask:new{ blueprint = unit }
    task.in_plan, task.port_tiles = true, {}
    local heads = {}
    for _, p in ipairs(unit.ports) do
      if p.kind == "in" then
        local at = unit.buildings[p.index].position
        heads[math.floor(at.x) .. "," .. math.floor(11 + at.y)] = p.index
      end
    end
    T.falsy(task:canBuildAtPosition(player, { x = 0.5, y = 11.5 }), "not as a blueprint of its own: its heads are against the ends")
    task.in_line = heads
    T.truthy(task:canBuildAtPosition(player, { x = 0.5, y = 11.5 }), "in line with both ends")
  end)

  T.it("the game takes a block right before one that stands already, its end straight on that one's head", function()
    local engines, circuits = BlueprintLibrary.get("EngineLine"):instantiate(), BlueprintLibrary.get("AdvCircuitLine")
    for _, b in ipairs(engines.buildings) do
      b.entity = Lab.surface().create_entity{ name = b.type, position = { b.position.x, b.position.y }, direction = b.direction, force = "player" }
    end
    storage.resource_managers = { [1] = ResourceManager:new() }
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = engines })
    local function port(bp, kind)
      for _, p in ipairs(bp.ports) do
        if p.kind == kind and p.item == "iron-plate" then return bp.buildings[p.index].position end
      end
    end
    local head, tail = port(engines, "in"), port(circuits, "out")
    local corner = { x = math.floor(head.x) - 1 - math.floor(tail.x), y = math.floor(head.y) - math.floor(tail.y) }
    local player = Fakes.player{ surface = Lab.surface() }
    local task = BuildBlueprintTask:new{ blueprint = circuits }
    task.in_plan = true
    local at = { x = corner.x + 0.5, y = corner.y + 0.5 }
    T.falsy(task:canBuildAtPosition(player, at), "the tile behind the head is kept for its line")
    task.in_line = Floorplan.in_line_of(circuits, corner, nil, "iron-plate")
    T.truthy(task:canBuildAtPosition(player, at), "but for the block whose end the plan puts there")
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

-- controllers/floorplan.lua: a stacked copy of a science segment may stand with its belt of packs on the tile after
-- the end of the copy before (it is no head, and the spot check kept that tile free: the red column broke apart in
-- a game, 2026-12-17)
T.describe("Floorplan.carry_tiles", function()
  T.it("gives a segment the top tile of its pack belt, under the end of the copy before", function()
    local bp = BlueprintLibrary.get("RedScienceColumn")
    local out
    for _, port in ipairs(bp.ports) do
      if port.kind == "out" and port.item == "automation-science-pack" then out = bp.buildings[port.index] end
    end
    T.truthy(out, "the pack belt sends")
    local min_y = math.huge
    for _, g in pairs(bp.geometry) do min_y = math.min(min_y, g.position.y) end
    local tiles = Floorplan.carry_tiles(bp, { x = 0, y = 0 }, {})
    local keys = 0
    for key in pairs(tiles) do keys = keys + 1 end
    T.eq(keys, 3, "the pack belt and the copper and gear belts (heads already)")
    T.truthy(tiles[math.floor(out.position.x) .. "," .. math.floor(min_y)], "the pack belt top")
  end)
end)

-- Plan:total: plans compare in a fixed order, first by the nets with no way, then by the belts (user, 2026-12-18)
T.describe("Floorplan plan score", function()
  local function total(nets) return setmetatable({ nets = nets }, Floorplan.Plan):total() end
  local function laid(w, tiles)
    local path = { tiles = {}, ug = 0 }
    for i = 1, tiles do path.tiles[i] = { i, 0, 1, "b" } end
    return { w = w, path = path }
  end

  T.it("puts a plan with every net laid before one with shorter belts and a net with no way", function()
    local long, short = { laid(15, 400), laid(1, 10) }, { laid(15, 20), { w = 1 } }
    T.truthy(Floorplan.routed(long[1]) > Floorplan.routed(short[1]) + Floorplan.routed(short[2]), "the belts alone would say the other")
    T.truthy(total(long) < total(short), "one net with no way is worse than any belts")
    T.truthy(total({ { w = 1 }, laid(15, 400) }) < total({ { w = 1 }, { w = 1 } }), "two are worse than one")
  end)

  T.it("compares by the belts where as many nets have no way", function()
    T.truthy(total({ laid(15, 20), { w = 1 } }) < total({ laid(15, 21), { w = 1 } }), "the shorter belts")
  end)
end)

-- Plan:pick_sender while Plan:reseat runs: of two free ends of an item the maker's goes first, not that of a block that
-- only passes the item on (the second blue block hung on the first one's ends while its own engine and circuit lines stood full, 2026-12-23)
T.describe("Floorplan.Plan pick_sender", function()
  -- A cell standing from stage `from` on, with the shape of the blueprint.
  local function cell(id, name, from)
    local bp = BlueprintLibrary.get(name)
    return { id = id, name = name, bp = bp, shape = Floorplan.shape(bp), from = from, till = math.huge, at = { x = 0, y = from * 30 } }
  end

  for _, case in ipairs{ { "engine-unit", "EngineLine" }, { "advanced-circuit", "AdvCircuitLine" } } do
    local item, line = case[1], case[2]
    T.it("gives a block the " .. item .. " of the line that makes it, not of a fed block that passes it on", function()
      local first, blue = cell("first", line, 1), cell("blue", "BlueScienceLine2", 2)
      local second, blue2 = cell("second", line, 3), cell("blue2", "BlueScienceLine2", 4)
      local plan = setmetatable({ cells = { first, blue, second, blue2 }, nets = { { o = first, t = blue, item = item, w = 1 } } }, Floorplan.Plan)
      T.eq(plan:sends(blue, item), plan:sends(second, item), "the flow does not tell them apart")
      T.eq(plan:pick_sender(blue2, item).o.id, "blue", "while placing: the older")
      plan.reseating = true
      T.eq(plan:pick_sender(blue2, item).o.id, "second", "the later line, free")
      second.at = nil
      T.eq(plan:pick_sender(blue2, item).o.id, "blue", "with no such line the block that passes it on")
    end)
  end

  T.it("gives an item of takes_from that blueprint's end only, however free the others are", function()
    local item, circuits, blue = "advanced-circuit", cell("circuits", "AdvCircuitLine", 1), cell("blue", "BlueScienceLine2", 2)
    local second, blue2 = cell("second", "AdvCircuitLine", 3), cell("blue2", "BlueScienceLine2", 4)
    local modules, pack = cell("modules", "ModuleLine", 5), cell("pack", "ProductionScienceLine", 6)
    local plan = setmetatable({ cells = { circuits, blue, second, blue2, modules, pack }, nets = { { o = circuits, t = blue, item = item, w = 1 },
      { o = second, t = modules, item = item, w = 1 } } }, Floorplan.Plan)
    for _, reseating in ipairs{ false, true } do
      plan.reseating = reseating
      T.eq(plan:pick_sender(pack, item).o.id, "modules")
    end
    modules.at = nil
    T.eq(plan:pick_sender(pack, item), nil, "rather none than the circuits blue science is to have")
  end)

  local STAGES = {
    { key = "A", build = { "EngineLine" } }, { key = "B", build = { "BlueScienceLine2" } },
    { key = "C", build = { "EngineLine" } }, { key = "D", build = { "BlueScienceLine2" } },
  }
  local function plan()
    Lab.reset()
    local P = Floorplan.new{ map = SiteMap.scan(Lab.surface(), game.forces.player, { x0 = -40, y0 = -40, x1 = 39, y1 = 39 }),
      stages = STAGES, library = BlueprintLibrary.get, variants = BlueprintLibrary.variants, seed = 1, landing = { 0, 0 } }
    P:place_all()
    return P
  end
  -- "sender>taker|item" of each belt, with its tiles, and where each cell stands
  local function picture(P)
    local out = {}
    for _, n in ipairs(P.nets) do
      out[#out + 1] = n.id
      for _, t in ipairs(n.path and n.path.tiles or {}) do out[#out + 1] = t[1] .. "," .. t[2] end
    end
    for _, c in ipairs(P.cells) do out[#out + 1] = c.id .. " " .. (c.at and c.at.x .. "," .. c.at.y or "-") end
    return table.concat(out, " ")
  end
  local function feeder(P, id, item)
    for _, n in ipairs(P.nets) do if n.t.id == id and n.item == item then return n.o.id, n.path end end
  end

  T.it("reseat puts the second blue block by the line that makes its engines, with a way", function()
    local P = plan()
    T.eq(feeder(P, "B#1", "engine-unit"), "A#1", "the first keeps its line")
    local from, path = feeder(P, "D#1", "engine-unit")
    T.eq(from, "C#1", "the second has its own")
    T.truthy(path, "and the belt a way")
  end)

  T.it("reseat leaves the plan as it was where a line would have no way", function()
    local reseat, before = Floorplan.Plan.reseat, nil
    Floorplan.Plan.reseat = function(self)
      before = picture(self)
      self.try_at = function(p, s, c, nets) return 0, { nets[1] } end
      reseat(self)
      self.try_at = nil
      T.eq(picture(self), before, "nothing moved")
    end
    local ok, err = pcall(plan)
    Floorplan.Plan.reseat = reseat
    if not ok then error(err, 0) end
    T.truthy(before and before:find("B#1>D#1|engine-unit", 1, true), "it was fed by the block that passes the engines on")
  end)
end)

-- The end of a block no line goes on from, against a laid belt of another item (user, 2026-12-26).
T.describe("Floorplan.Plan turn_ends", function()
  local INF = math.huge
  local DXY = Router.DXY
  -- the pack block alone at (0, 0), and a line of `item` over the tile its end of stone and bricks points at
  local function against(item, way)
    Lab.reset()
    local unit = BlueprintLibrary.get("ProductionScienceLine")
    local map = SiteMap.scan(Lab.surface(), game.forces.player, { x0 = -30, y0 = -30, x1 = 39, y1 = 39 })
    local P = Floorplan.new{ map = map, stages = { { key = "A", build = { "ProductionScienceLine" } } },
      library = BlueprintLibrary.get, variants = BlueprintLibrary.variants, seed = 1, landing = { 0, 0 } }
    local c = P.cell["A#1"]
    c.at = { x = 0, y = 0 }
    P:put(c)
    local e = c.shape.ports.out.stone
    local d = (e.d + way) % 4
    local out = { [item] = { x = 0, y = 0, d = 0 } }
    if item == "stone" then out["stone-brick"] = out.stone end -- (a line of both, a lane each)
    local from = { id = "other", from = 0, till = INF, shape = { ports = { out = out } } }
    local n = { id = "other>A#1|" .. item, o = from, t = c, item = item, w = 1, from = 0, till = INF,
      path = { tiles = { { e.x + DXY[e.d][1], e.y + DXY[e.d][2], d, "b" } }, ug = 0, ug_at = {} } }
    P.nets = { n }
    Router.put(map, n)
    return P, c, e, unit
  end

  T.it("turns the last belt aside onto an empty tile, which it then holds", function()
    local P, c, e, unit = against("steel-plate", 1)
    P:turn_ends()
    T.eq(#(c.turned or {}), 1, "one end, of stone and bricks")
    local turned = c.turned[1]
    local at = unit.buildings[turned.index].position
    T.eq(math.floor(at.x) .. "," .. math.floor(at.y), e.x .. "," .. e.y, "the end's last belt")
    T.eq((turned.d - e.d) % 2, 1, "to a side")
    local k = SiteMap.key(e.x + DXY[turned.d][1], e.y + DXY[turned.d][2])
    T.falsy(P.map.bld[k], "no building there")
    T.falsy(P.map.use[k], "no belt")
    T.eq(P.map.prt[k][1].cell, c, "kept as the end's own")
    T.eq(c.prt_keys[#c.prt_keys], k, "in the stored plan too")
  end)

  T.it("leaves it where nothing foreign would get on, or a line goes on from it", function()
    for _, case in ipairs{ { "stone", 1, "its own items" }, { "steel-plate", 2, "a belt coming head on" } } do
      local P, c = against(case[1], case[2])
      P:turn_ends()
      T.eq(c.turned, nil, case[3])
    end
    local P, c = against("steel-plate", 1)
    P.nets[2] = { id = "A#1>B#1|stone-brick", o = c, t = P.nets[1].o, item = "stone-brick", from = 0, till = INF }
    P:turn_ends()
    T.eq(c.turned, nil, "the line on from the end, by its other lane")
  end)

  T.it("leaves it with neither side empty", function()
    local P, c, e = against("steel-plate", 1)
    for _, side in ipairs{ 1, 3 } do
      local d = (e.d + side) % 4
      P.map.blocked[SiteMap.key(e.x + DXY[d][1], e.y + DXY[d][2])] = true
    end
    P:turn_ends()
    T.eq(c.turned, nil)
  end)

  T.it("the game builds the block with that belt turned, the library's own as it was", function()
    local unit = BlueprintLibrary.get("ProductionScienceLine")
    local index
    for _, port in ipairs(unit.ports) do if port.kind == "out" and port.item == "stone" then index = port.index end end
    local was = unit.buildings[index].direction
    Lab.reset()
    local player = Fakes.player{ surface = Lab.surface() }
    storage.floorplan = { [player.index] = { cells = { ["A#1"] = { x = 0, y = 0, name = unit.name, from = 1,
      turned = { { index = index, d = 2 } } } }, nets = {}, fills = {}, stage_index = { A = 1 }, reserved = {} } }
    local task = BuildBlueprintTask:new{ blueprint = unit, slot = "A#1" }
    T.truthy(Floorplan.spot(player, task), "its spot")
    storage.floorplan = nil
    T.eq(task.blueprint.buildings[index].direction, defines.direction.south)
    T.eq(task.blueprint:instantiate().buildings[index].direction, defines.direction.south, "in the copy that is built")
    T.eq(unit.buildings[index].direction, was)
    for i, b in ipairs(unit.buildings) do
      if i ~= index then T.eq(task.blueprint.buildings[i].direction, b.direction) end
    end
  end)
end)

T.describe("Floorplan.Plan lay_wide", function()
  T.it("finds a way round what is wider than the router's window, and leaves the laid belts", function()
    Lab.reset()
    local map = SiteMap.scan(Lab.surface(), game.forces.player, { x0 = -60, y0 = -60, x1 = 60, y1 = 60 })
    for y = -50, 50 do for x = 0, 5 do map.blocked[SiteMap.key(x, y)] = true end end -- (past an underground's reach)
    local function cell(id, x, d) return { id = id, at = { x = x, y = 0 }, from = 0, till = math.huge,
      shape = { ports = { out = { coal = { x = 0, y = 0, d = d } }, ["in"] = { coal = { x = 0, y = 0, d = d } } } } } end
    local a, b = cell("a", -10, 1), cell("b", 15, 1)
    local n = { id = "a>b|coal", o = a, t = b, item = "coal", w = 1, from = 0, till = math.huge, ug = true }
    local laid = { id = "laid", path = { tiles = {}, ug = 0, ug_at = {} } }
    local P = setmetatable({ map = map, nets = { laid, n } }, Floorplan.Plan)
    T.eq(Router.route(map, n, Floorplan.ends(n), math.huge), nil, "none in the usual window")
    local path = laid.path
    P:lay_wide()
    T.truthy(n.path, "a way")
    T.truthy(#n.path.tiles > 100, "round the end")
    T.eq(map.use[SiteMap.key(-9, 0)][1], n, "on the map")
    T.eq(laid.path, path)
  end)
end)

-- A stage `on_top` (user, 2026-12-26): its blocks are placed last, when the rest of the base is finished, and move nothing of it.
T.describe("Floorplan.Plan place_on_top", function()
  local BASE = { { key = "A", build = { "IronDrills", "IronFurnaces" } }, { key = "B", build = { "GearAssembler" } } }
  local function with(late)
    local out = { BASE[1], BASE[2] }
    out[3] = late
    return out
  end
  -- the plan of `stages`, its stats and the ids of the cells in the order they were placed
  local function plan(stages, ground)
    Lab.reset()
    if ground then ground() end
    Lab.patch("iron-ore", -30, -36, -12, -6)
    Lab.patch("stone", 10, -36, 28, -10)
    local P = Floorplan.new{ map = SiteMap.scan(Lab.surface(), game.forces.player, { x0 = -40, y0 = -40, x1 = 39, y1 = 39 }),
      stages = stages, library = BlueprintLibrary.get, variants = BlueprintLibrary.variants, seed = 1, landing = { 0, 0 } }
    local placed = {}
    P.place = function(self, s)
      if not self.scouting then placed[#placed + 1] = s.id end
      return Floorplan.Plan.place(self, s)
    end
    return P, P:place_all(), placed
  end
  -- where the cells of BASE stand and every tile of the belts between them
  local function old(P)
    local out = {}
    for _, c in ipairs(P.cells) do
      if c.key ~= "C" then out[#out + 1] = { c.id, c.at and c.at.x, c.at and c.at.y, c.at and c.at.after, c.at and c.at.before } end
    end
    for _, n in ipairs(P.nets) do
      if n.t.key ~= "C" then out[#out + 1] = { n.id, n.path and n.path.tiles } end
    end
    return out
  end

  T.it("places the late stage's blocks after all others, and leaves the others and their belts on their tiles", function()
    local before = old(plan(BASE))
    local P, stats, placed = plan(with{ key = "C", build = { "StoneDrills", "BrickSmelter" }, on_top = true })
    T.eq(placed[#placed - 1], "C#1", "the drills last but one")
    T.eq(placed[#placed], "C#2", "what they feed last")
    T.eq(stats.placed, 5, "all placed")
    T.eq(stats.no_way, 0, "every belt has a way")
    T.same(old(P), before, "the earlier blocks and belts")
    for _, c in ipairs(P.cells) do T.truthy(c.res.ok, c.id .. " fits") end
  end)

  T.it("a shore block that makes no power is placed last of all, on the shore, and moves nothing", function()
    local before = old(plan(BASE))
    local function lake() for x = -4, 3 do for y = 20, 27 do Lab.water(x, y) end end end
    local P, stats, placed = plan(with{ key = "C", build = { "AcidPlant", "StoneDrills", "BrickSmelter" }, on_top = true }, lake)
    T.same({ placed[#placed - 2], placed[#placed - 1], placed[#placed] }, { "C#2", "C#3", "C#1" }, "after the late columns and what belts feed")
    T.truthy(P.cell["C#1"].at, "it has a spot")
    T.truthy(P.cell["C#1"].res.ok, "that fits")
    T.eq(stats.placed, 6, "all placed")
    T.same(old(P), before, "the earlier blocks and belts")
  end)

  T.it("without the mark the late drills go before the older belt-fed blocks", function()
    local P, stats, placed = plan(with{ key = "C", build = { "StoneDrills", "BrickSmelter" } })
    local at = {}
    for i, id in ipairs(placed) do at[id] = at[id] or i end
    T.truthy(at["C#1"] < at["B#1"], "drill columns first, whatever their stage")
  end)

  T.it("tells a late block with no spot as any other, the rest as it was", function()
    local before = old(plan(BASE))
    local P, stats = plan(with{ key = "C", build = { "CopperDrills" }, on_top = true }) -- (no copper here)
    T.eq(P.cell["C#1"].at, nil)
    T.eq(stats.placed, 3)
    T.same(old(P), before)
  end)

  -- open_spot asks try_at only: here a belt is lost where `shut(spot, order)` names it
  local function chooser(shut)
    local tried = {}
    local P = setmetatable({ try_at = function(self, s, c, nets)
      tried[#tried + 1] = c.n .. nets[1].item
      return 0, shut(c, nets)
    end }, Floorplan.Plan)
    return P, tried
  end
  local TOP = Floorplan.C.TOP
  local function spots() local out = {}; for i = 1, TOP + 2 do out[i] = { n = i } end return out end

  T.it("takes the first spot past the cheapest ones that lets every belt through", function()
    local cands, ins = spots(), { { item = "a" }, { item = "b" } }
    local P, tried = chooser(function(c, nets) return c.n == TOP + 2 and {} or { nets[1] } end)
    T.eq(P:open_spot({}, ins, cands, cands[1]).n, TOP + 2)
    T.same(tried, { TOP + 1 .. "a", TOP + 2 .. "a" }, "the cheapest ones are not tried again")
  end)

  T.it("with no such spot tries all again, the belts that had no way laid first, the others in their order", function()
    local cands, ins = spots(), { { item = "a" }, { item = "b" }, { item = "c" } }
    local P = chooser(function(c, nets) return (nets[1].item == "c" and c.n == 2) and {} or { ins[3].item == "c" and ins[3] or nets[1] } end)
    T.eq(P:open_spot({}, ins, cands, cands[1]).n, 2)
    T.same({ ins[1].item, ins[2].item, ins[3].item }, { "c", "a", "b" })
  end)

  -- (seed 950356627, 2026-12-26: the way of the plastic lay past the usual window, and the copper ran over the tile before its head)
  T.it("then keeps the tiles before the heads free, and looks in the wider window last", function()
    local steps, open_at = {}, nil
    local P = setmetatable({ try_at = function(self, s, c, nets, keep, wide)
      local step = (keep and "keep" or "plain") .. (wide == Router.FAR and " far" or wide and " wide" or "")
      if steps[#steps] ~= step then steps[#steps + 1] = step end
      T.truthy(not wide or wide == Router.WIDE or wide == Router.FAR, "the window of lay_wide, or the last one")
      return 0, (step == open_at and c.n == 2) and {} or { nets[1] }
    end }, Floorplan.Plan)
    local cands = spots()
    open_at = "keep"
    local spot, keep, wide = P:open_spot({}, { { item = "a" }, { item = "b" } }, cands, cands[1])
    T.eq(spot.n, 2)
    T.eq(keep, true)
    T.eq(wide, nil)
    T.same(steps, { "plain", "keep" })
    steps, open_at = {}, "keep wide"
    spot, keep, wide = P:open_spot({}, { { item = "a" }, { item = "b" } }, cands, cands[1])
    T.eq(spot.n, 2)
    T.eq(keep, true)
    T.eq(wide, Router.WIDE)
    T.same(steps, { "plain", "keep", "keep wide" })
    steps, open_at = {}, "keep far"
    spot, keep, wide = P:open_spot({}, { { item = "a" }, { item = "b" } }, cands, cands[1])
    T.eq(spot.n, 2)
    T.eq(wide, Router.FAR)
    T.same(steps, { "plain", "keep", "keep wide", "keep far" })
  end)

  T.it("a belt laid with the heads kept goes round the tile before the block's other head, and leaves no mark", function()
    Lab.reset()
    local map = SiteMap.scan(Lab.surface(), game.forces.player, { x0 = -30, y0 = -30, x1 = 30, y1 = 30 })
    local function cell(id, x, y, ports) return { id = id, at = { x = x, y = y }, from = 0, till = math.huge,
      shape = { ports = ports } } end
    local s = cell("s", 10, 0, { out = {}, ["in"] = { a = { x = 0, y = 0, d = 1 }, b = { x = 0, y = 5, d = 1 } } })
    local south = cell("south", 9, 20, { out = { a = { x = 0, y = 0, d = 0 } }, ["in"] = {} })
    local north = cell("north", 9, -20, { out = { b = { x = 0, y = 0, d = 2 } }, ["in"] = {} })
    local function net(o, item) return { id = item, o = o, t = s, item = item, w = 1, from = 0, till = math.huge, ug = true } end
    local a, b = net(south, "a"), net(north, "b")
    local P = setmetatable({ map = map, put = function() end }, Floorplan.Plan)
    local function over() -- (does a's belt run over the tile before the head of b)
      for _, t in ipairs(a.path.tiles) do if t[1] == 9 and t[2] == 5 then return true end end
      return false
    end
    P:settle(s, { x = 10, y = 0 }, { a, b })
    T.eq(over(), true, "without it the first belt runs over the other's tile")
    T.eq(b.path, nil, "which then has no way")
    for _, n in ipairs({ a, b }) do Router.take(map, n); n.path = nil end
    P:settle(s, { x = 10, y = 0 }, { a, b }, true)
    T.eq(over(), false, "round it")
    T.truthy(b.path, "both have a way")
    T.eq(a.shut or b.shut, nil, "no mark left")
  end)

  -- (seed 1, 2026-12-26: the copper of the low density line ran right along its own ends, so nothing got away from them)
  T.it("a late block's own belts leave the tile past each of its ends free", function()
    Lab.reset()
    local map = SiteMap.scan(Lab.surface(), game.forces.player, { x0 = -30, y0 = -30, x1 = 30, y1 = 30 })
    local s = { id = "s", at = { x = 10, y = 0 }, from = 0, till = math.huge, open_ends = true,
      shape = { sends = { "c" }, ports = { ["in"] = { a = { x = 0, y = 0, d = 1 } }, out = { c = { x = 0, y = 5, d = 3 } } } } }
    local south = { id = "south", at = { x = 9, y = 20 }, from = 0, till = math.huge,
      shape = { ports = { out = { a = { x = 0, y = 0, d = 0 } }, ["in"] = {} } } }
    local a = { id = "a", o = south, t = s, item = "a", w = 1, from = 0, till = math.huge, ug = false }
    local P = setmetatable({ map = map, put = function() end }, Floorplan.Plan)
    local function over()
      for _, t in ipairs(a.path.tiles) do if t[1] == 9 and t[2] == 5 then return true end end
      return false
    end
    P:settle(s, { x = 10, y = 0 }, { a })
    T.eq(over(), false, "round it")
    T.eq(a.shut, nil, "no mark left")
    Router.take(map, a); a.path, s.open_ends = nil, nil
    P:settle(s, { x = 10, y = 0 }, { a })
    T.eq(over(), true, "straight over it when not asked to")
  end)

  T.it("a sender whose end nothing gets away from is passed over for the next one that has a way", function()
    local s = { shape = { takes = { "a", "b" }, ports = { ["in"] = { a = { x = 0, y = 0, d = 1 }, b = { x = 0, y = 5, d = 1 } } } } }
    local shut = { one = true, two = true }
    local P = setmetatable({
      try_at = function(self, _, c, nets) return 0, shut[nets[1].o] and { nets[1] } or {} end,
      pick_sender = function(self, _, item, want, but)
        for _, o in ipairs({ "one", "two", "three" }) do if not but[o] then return { o = o, f = 1 } end end
      end,
      net = function(self, o, t, item) return { o = o, t = t, item = item } end }, Floorplan.Plan)
    local a, b = { o = "four", t = s, item = "a" }, { o = "one", t = s, item = "b" }
    local ins = { a, b }
    T.eq(P:other_senders(s, ins, spots()), true)
    T.eq(ins[1], a, "the one that has a way stays")
    T.eq(ins[2].o, "three")
    shut.three = true
    ins = { a, b }
    T.eq(P:other_senders(s, ins, spots()), false, "none has a way")
    T.eq(ins[2], b, "the first stays, its belt told as having no way")
  end)

  T.it("looks for the older belts in the wider window before the late blocks are placed, and for the late ones after", function()
    local order, was = {}, {}
    for _, name in ipairs({ "lay_wide", "place_on_top" }) do
      was[name] = Floorplan.Plan[name]
      Floorplan.Plan[name] = function(self) order[#order + 1] = name; return was[name](self) end
    end
    local ok, err = pcall(plan, with{ key = "C", build = { "StoneDrills", "BrickSmelter" }, on_top = true })
    for name, f in pairs(was) do Floorplan.Plan[name] = f end
    T.truthy(ok, err)
    T.same(order, { "lay_wide", "place_on_top", "lay_wide" })
  end)

  T.it("keeps the cheapest spot when no order of the belts helps", function()
    local cands, ins = spots(), { { item = "a" }, { item = "b" } }
    local P = chooser(function(c, nets) return { nets[1] } end)
    T.eq(P:open_spot({}, ins, cands, cands[3]), cands[3])
  end)
end)
