local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- The pair that belongs together (tools/make-smelter-pair.js): two drill columns merged by a splitter into
-- one belt, and the 24 furnaces taking it (`fed_by`).
T.describe("Drill pair and its furnace line", function()
  local manager

  T.before_each(function()
    Lab.reset()
    manager = ResourceManager:new()
    storage.resource_managers[1] = manager
    storage.belt_tries, storage.connect_belts_check, storage.floorplan = nil, nil, nil
  end)

  -- a blueprint of the library standing with its tile (0, 0) at (x, y), its drills left out
  local function stand(name, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    for _, building in ipairs(blueprint.buildings) do
      if building.type == "electric-mining-drill" then
        building.skipped = true
      else
        building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
          position = { x + building.position.x, y + building.position.y }, direction = building.direction }
      end
    end
    manager:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return blueprint
  end

  local function count(blueprint, type)
    local n = 0
    for _, building in ipairs(blueprint.buildings) do if building.type == type then n = n + 1 end end
    return n
  end

  T.it("merge two columns by a splitter into the one end the drills send from", function()
    local pair = BlueprintLibrary.get("IronDrillPair")
    T.eq(count(pair, "electric-mining-drill"), 18)
    T.eq(count(pair, "splitter"), 1)
    T.eq(#pair.ports, 1, "one end for both columns")
    local out = pair.buildings[pair.port_out]
    for _, building in ipairs(pair.buildings) do
      T.truthy(building.position.y <= out.position.y, "the end is under everything")
      if building.type == "splitter" then T.eq(building.position.y, out.position.y - 1, "right after the splitter") end
    end
  end)

  T.it("keep the one end after the splitter turned any way and mirrored", function()
    for turns = 0, 3 do
      for _, mirror in ipairs({ false, true }) do
        local what = "turns " .. turns .. (mirror and " mirrored" or "")
        local pair = BlueprintLibrary.get("IronDrillPair", { turns = turns, mirror = mirror })
        T.eq(#pair.ports, 1, what)
        T.truthy(pair.port_out, what)
        local line = BlueprintLibrary.get("IronFurnaceLine", { turns = turns, mirror = mirror })
        T.truthy(line.port_in and line.port_out, what)
      end
    end
  end)

  T.it("have 24 furnaces with every plate on the one belt", function()
    local line = BlueprintLibrary.get("IronFurnaceLine")
    T.eq(count(line, "stone-furnace"), 24)
    T.eq(line.fed_by, "IronDrillPair")
    T.eq(#line.ports, 4, "ore and coal in, plates and coal out")
    T.eq(#line.outputs, 0)
  end)

  -- a port's belt building, and the position of it, by kind and item
  local function port(blueprint, kind, item)
    for _, p in ipairs(blueprint.ports) do
      if p.kind == kind and p.item == item then
        local building = blueprint.buildings[p.index]
        return { building.position.x, building.position.y }, building
      end
    end
  end

  T.it("take coal from the west on the head's row and send the rest on north", function()
    for _, name in ipairs({ "IronFurnaceLine", "CopperFurnacesMerged" }) do
      local line = BlueprintLibrary.get(name)
      T.same(port(line, "in", "coal"), { 0.5, 0.5 }, name .. ": the west end of the head row")
      T.same(port(line, "out", "coal"), { 1.5, 0.5 }, name .. ": beside it, turned north")
      local _, out = port(line, "out", "coal")
      T.eq(out.direction or defines.direction.north, defines.direction.north, name)
      local furnaces, lined = 0, 0
      for _, input in ipairs(line.inputs) do
        if input.slot == "fuel" and line.buildings[input.building].type == "stone-furnace" then
          furnaces = furnaces + 1
          if input.line and input.via then lined = lined + 1 end
        end
      end
      T.same({ furnaces, lined }, { count(line, "stone-furnace"), count(line, "stone-furnace") },
        name .. ": every furnace's fuel off the belt, the bot's while it brings none")
    end
  end)

  T.it("join their coal to a column's end, then from one block on to the next", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local drills = stand("CoalBeltColumn", -30, -10)
    local first = stand("IronFurnaceLine", 0, 0)
    local sender, taker = ConnectBelts.pair(player)
    T.eq(sender and sender.blueprint, drills, "coal has any sender, whatever fed_by says of the ore")
    T.eq(taker and taker.blueprint, first)
    T.eq(taker and taker.item, "coal")
    local second = stand("CopperFurnacesMerged", 20, 0)
    local from, to = ConnectBelts.pair(player)
    T.eq(from and from.blueprint, drills, "the first block's end passes nothing on before its head is fed")
    for _, task in ipairs(ConnectBelts:run{ player = player }) do
      for _, step in ipairs(task.path) do
        Lab.surface().create_entity{ name = step.type or "transport-belt", force = "player", position = step.position,
          direction = step.direction, type = step.belt_end }
      end
    end
    T.truthy(ConnectBelts.fed(player, first, "coal"), "the column's coal reaches the first")
    from, to = ConnectBelts.pair(player)
    T.eq(from and from.blueprint, first, "and goes on")
    T.eq(to and to.blueprint, second)
    T.eq(to and to.item, "coal")
  end)

  T.it("join the furnace line to its drills only, not to a nearer column", function()
    local player = Fakes.player{ surface = Lab.surface() }
    stand("IronDrillPair", -40, -40)
    stand("IronDrills", -12, -22)
    stand("IronFurnaceLine", 0, 0)
    local sender, taker = ConnectBelts.pair(player)
    T.eq(sender and sender.name, "IronDrillPair")
    T.eq(taker and taker.name, "IronFurnaceLine")
  end)

  T.it("do not build the furnace line before its drills stand", function()
    local player = Fakes.player{ surface = Lab.surface() }
    stand("IronDrills", -20, -30)
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("IronFurnaceLine") }
    T.eq(task:findLocation(player), nil)
  end)

  T.it("put the furnace line in line after its drills: a straight belt turning once into the head", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local pair = stand("IronDrillPair", -10, -30)
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("IronFurnaceLine") }
    local position = task:findLocation(player)
    T.truthy(position, "a spot")
    local from = ConnectBelts.beside(pair:entity(pair.port_out), 1)
    local head = task.blueprint.buildings[task.blueprint.port_in]
    local behind = ConnectBelts.beside({ direction = head.direction, position = {
      x = math.floor(position.x) + head.position.x, y = math.floor(position.y) + head.position.y } }, -1)
    T.eq(behind.x, from.x, "straight under the end")
    T.eq(behind.y - from.y, Floorplan.C.ORE_GAP - 1, "ORE_GAP tiles of belt")
  end)

  T.it("are planned together, the furnaces left out where the drills have no place", function()
    local box = { x0 = -60, y0 = -60, x1 = 59, y1 = 59 }
    local function plan()
      local map = SiteMap.scan(Lab.surface(), game.forces.player, box)
      local P = Floorplan.new{ map = map, stages = { { key = "A", build = { "IronDrillPair", "IronFurnaceLine" } } },
        library = BlueprintLibrary.get, variants = BlueprintLibrary.variants, seed = 1, landing = { 0, 0 } }
      return P, P:place_all()
    end
    Lab.patch("iron-ore", -40, -50, -14, -20)
    local P, stats = plan()
    T.eq(stats.placed, 2, "both placed")
    T.eq(stats.no_way, 0, "with a belt between")
    T.eq(P.nets[1].o.name, "IronDrillPair")
    T.eq(P.nets[1].t.name, "IronFurnaceLine")
    Lab.reset()
    P, stats = plan()
    T.eq(stats.placed, 0, "no ore: neither")
  end)
end)
