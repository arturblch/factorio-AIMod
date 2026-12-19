local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

local SOUTH = 2 -- a way of Router's

-- util/floorplan.lua: the furnace blocks in one row, the coal as one bus with its branches.
T.describe("The furnace row and the coal bus in the plan", function()
  local STAGES = {
    { key = "A", needs = { researched = { "logistics" } },
      build = { "IronDrillPair", "IronFurnaceLine", "CopperDrillPair", "CopperFurnaceLine", "SteamPowerRow4" } },
    { key = "B", build = { "CoalBeltColumn" } },
  }

  local function plan()
    local map = SiteMap.new{ x0 = -100, y0 = -100, x1 = 99, y1 = 99 }
    for x = 40, 55 do
      for y = -20, 20 do map.water[SiteMap.key(x, y)] = true end
    end
    local function patch(name, x1, y1)
      for x = x1, x1 + 23 do
        for y = y1, y1 + 23 do map.ore[SiteMap.key(x, y)] = name end
      end
    end
    patch("iron-ore", -50, -60)
    patch("copper-ore", -10, -60)
    patch("coal", -70, -10)
    local P = Floorplan.new{ map = map, stages = STAGES, library = BlueprintLibrary.get, seed = 1, landing = { 0, 0 } }
    P:place_all()
    return P
  end

  local function coal(P)
    local nets = {}
    for _, n in ipairs(P.nets) do if n.item == "coal" then nets[#nets + 1] = n end end
    return nets
  end

  T.it("stands the furnace blocks level", function()
    local P = plan()
    local iron, copper = P.cell["A#2"], P.cell["A#4"]
    T.truthy(iron.at and copper.at, "both placed")
    T.eq(copper.at.y, iron.at.y, "one row")
    T.eq(iron.at.y, P.row_y)
  end)

  T.it("brings every head its coal by one tree: a column's belt, taps off it and blocks' free ends", function()
    local P = plan()
    local nets, fed, trunks = coal(P), {}, 0
    for _, n in ipairs(nets) do
      T.truthy(n.path, "laid: " .. n.id)
      T.falsy(fed[n.t.id], "one belt a head: " .. n.id)
      fed[n.t.id] = true
      if not n.tap and not n.join and n.o.name == "CoalBeltColumn" then trunks = trunks + 1 end
    end
    for _, id in ipairs({ "A#2", "A#4", "A#5" }) do T.truthy(fed[id], "fed: " .. id) end
    T.eq(trunks, 1, "one belt off the column")
  end)

  T.it("splits a branch off a straight tile, the splitter's other half on free ground", function()
    -- (the wall's slots, C.SLOTS, put the two blocks of this stand where the coal needs no branch: this is about the branch)
    local slots = Floorplan.C.SLOTS
    Floorplan.C.SLOTS = false
    local ok, P = pcall(plan)
    Floorplan.C.SLOTS = slots
    assert(ok, P)
    local nets, by_id, taps = coal(P), {}, 0
    for _, n in ipairs(nets) do by_id[n.id] = n end
    for _, n in ipairs(nets) do
      if n.tap then
        taps = taps + 1
        local parent, on = by_id[n.tap.on], false
        for _, t in ipairs(parent.path.tiles) do
          if t[1] == n.tap.x and t[2] == n.tap.y then on = t[3] == n.tap.d and t[4] == "b" end
        end
        T.truthy(on, "off a straight tile of " .. n.tap.on)
        local k = SiteMap.key(n.tap.sx, n.tap.sy)
        T.falsy(P.map.bld[k], "no building there")
        for _, other in ipairs(P.map.use[k] or {}) do T.eq(other, n, "no other belt there") end
      end
    end
    T.truthy(taps > 0, "the boiler row takes no coal on: at least one branch is split off")
  end)
end)

-- controllers/rules/connect_belts.lua: the bus and a branch of it laid on the ground.
T.describe("Laying a branch of the coal bus", function()
  local manager, had_logistics

  T.before_each(function()
    Lab.reset()
    manager = ResourceManager:new()
    storage.resource_managers[1] = manager
    storage.belt_tries, storage.connect_belts_check, storage.floorplan = nil, nil, nil
    had_logistics = game.forces.player.technologies["logistics"].researched
    game.forces.player.technologies["logistics"].researched = true
  end)
  local function over()
    game.forces.player.technologies["logistics"].researched = had_logistics
    storage.floorplan = nil
  end

  local function stand(name, slot, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    blueprint.slot = slot
    for _, building in ipairs(blueprint.buildings) do
      if building.type == "electric-mining-drill" then
        building.skipped = true
      else
        building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
          position = { x + building.position.x, y + building.position.y }, direction = building.direction,
          type = building.belt_end }
      end
    end
    manager:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return blueprint
  end

  local function belt(x, y, d)
    Lab.surface().create_entity{ name = "transport-belt", force = "player", position = { x + 0.5, y + 0.5 },
      direction = Floorplan.DIR16[d] }
  end

  local function port(blueprint, kind)
    for _, p in ipairs(blueprint.ports) do
      if p.kind == kind and p.item == "coal" then return blueprint:entity(p.index) end
    end
  end

  T.it("splits it off once the bus stands, and the coal gets to both heads", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = -12, y = -8 }, items = { splitter = 1 } }
    local column = stand("CoalBeltColumn", "col", -20, -30)
    local first = stand("SteelFurnaces", "first", -21, 0)
    local second = stand("SteelFurnaces", "second", -15, 0)
    local from = ConnectBelts.beside(port(column, "out"), 1)
    local one, two = ConnectBelts.beside(port(first, "in"), -1), ConnectBelts.beside(port(second, "in"), -1)
    T.eq(from.x, one.x, "the first head straight under the column's end")
    local trunk = {}
    for y = from.y, one.y do trunk[#trunk + 1] = { from.x, y, SOUTH, "b" } end
    local y, sx = -8, from.x + 1
    local branch = {}
    for x = sx, two.x - 1 do branch[#branch + 1] = { x, y + 1, 1, "b" } end
    for by = y + 1, two.y do branch[#branch + 1] = { two.x, by, SOUTH, "b" } end
    local trunk_id = "col>first|coal"
    storage.floorplan = { [player.index] = { cells = {}, reserved = {}, stage_index = {}, nets = {
      { o = "col", t = "first", item = "coal", from = 1, tiles = trunk },
      { o = "col", t = "second", item = "coal", from = 1, tiles = branch,
        tap = { x = from.x, y = y, d = SOUTH, sx = sx, sy = y, on = trunk_id } },
    } } }

    local sender, taker, net = ConnectBelts.pair(player)
    T.eq(taker.blueprint, first, "the bus first")
    T.falsy(net)
    for _, t in ipairs(trunk) do belt(t[1], t[2], t[3]) end
    storage.connect_belts_check = nil

    sender, taker, net = ConnectBelts.pair(player)
    T.eq(sender.blueprint, column)
    T.eq(taker.blueprint, second)
    T.truthy(net and net.tap, "its branch")
    local task = ConnectBelts:run{ player = player }[1]
    local step = task.path[1]
    T.eq(step.type, "splitter")
    T.same(step.position, { x = from.x + 1, y = y + 0.5 }, "over the bus tile and the one beside it")
    T.eq(#task.path, #branch + 1, "then the branch as planned")

    local place = PlaceBuildingTask:new{ type = "splitter", position = step.position, direction = step.direction,
      replaces = step.replaces }
    place:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(place.placed and place.placed.valid, "the splitter in place of the belt")
    T.eq(player.get_main_inventory().get_item_count("transport-belt"), 1, "the belt taken up")
    for i = 2, #task.path do
      local s = task.path[i]
      Lab.surface().create_entity{ name = "transport-belt", force = "player", position = s.position, direction = s.direction }
    end
    storage.connect_belts_check = nil
    T.truthy(ConnectBelts.reaches(port(column, "out"), port(first, "in")), "on down the bus")
    T.truthy(ConnectBelts.reaches(port(column, "out"), port(second, "in")), "and down the branch")
    T.truthy(ConnectBelts.fed(player, second, "coal"))
    over()
  end)

  T.it("gives up a branch whose bus was laid some other way", function()
    local player = Fakes.player{ surface = Lab.surface() }
    stand("CoalBeltColumn", "col", -20, -30)
    local first = stand("SteelFurnaces", "first", -21, 0)
    stand("SteelFurnaces", "second", -15, 0)
    local nets = {
      { o = "col", t = "first", item = "coal", from = 1, tiles = {} },
      { o = "col", t = "second", item = "coal", from = 1, tiles = { { 0, 0, 1, "b" } },
        tap = { x = 30, y = 30, d = SOUTH, sx = 31, sy = 30, on = "col>first|coal" } },
    }
    storage.floorplan = { [player.index] = { cells = {}, reserved = {}, stage_index = {}, nets = nets } }
    local sender, taker, net = ConnectBelts.pair(player)
    T.eq(taker.blueprint, first, "waits: the bus is not laid")
    T.falsy(nets[2].failed)
    nets[1].t = "gone"
    ConnectBelts.pair(player)
    T.truthy(nets[2].failed, "the bus's net is no more")
    over()
  end)
end)
