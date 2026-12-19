local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- Where an electric drill column has too little room, the burner drills of its ore go (rule replace_burners).
T.describe("Burner drills make room for electric ones", function()
  local manager

  T.before_each(function()
    Lab.reset()
    manager = ResourceManager:new()
    storage.resource_managers[1] = manager
    storage.floorplan, storage.rules_off, storage.replaced = nil, nil, nil
  end)

  -- a patch just big enough for one IronDrills with its corner at (-40, -40)
  local function column_patch()
    local shape = Floorplan.shape(BlueprintLibrary.get("IronDrills"))
    Lab.patch("iron-ore", -40, -40, -40 + shape.w - 1, -40 + shape.h - 1)
  end

  T.it("say when: under two thirds of the drills, and more ore than the burners dug", function()
    T.truthy(Floorplan.tight(9, 5))
    T.falsy(Floorplan.tight(9, 6))
    T.truthy(Floorplan.worth(9, 4, 4), "five drills for four burner ones")
    T.falsy(Floorplan.worth(6, 4, 0), "two drills are not worth it")
    T.falsy(Floorplan.worth(8, 4, 8), "four electric drills dig what eight burner ones did")
  end)

  local function plan(replace)
    local map = SiteMap.scan(Lab.surface(), game.forces.player, { x0 = -60, y0 = -60, x1 = 59, y1 = 59 })
    local P = Floorplan.new{ map = map, replace = replace,
      stages = { { key = "A", build = { "IronColumn4" } }, { key = "B", build = { "IronDrills" } } },
      library = BlueprintLibrary.get, variants = BlueprintLibrary.variants, seed = 1, landing = { 0, 0 } }
    P:place_all()
    return P.cell["A#1"], P.cell["B#1"]
  end

  T.it("are planned away until the column's stage", function()
    column_patch()
    local burners, column = plan(true)
    T.truthy(burners.at and column.at, "both placed")
    T.eq(column.over and column.over[1], burners)
    T.eq(burners.till, column.from, "the burners stand until the column is built")
  end)

  T.it("stay with the rule off", function()
    column_patch()
    local burners, column = plan(false)
    T.truthy(burners.at, "the burners placed")
    T.falsy(column.over)
    T.eq(burners.till, math.huge)
  end)

  -- a blueprint of the library standing with its tile (0, 0) at (x, y)
  local function stand(name, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    blueprint.corner = { x = x, y = y }
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
        position = { x + building.position.x, y + building.position.y }, direction = building.direction }
    end
    manager:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return blueprint
  end

  T.it("are found under the bot's own search, to be taken down first", function()
    column_patch()
    local player = Fakes.player{ surface = Lab.surface() }
    -- two burner columns one under the other: no more than a few drills fit round them
    stand("IronColumn4", -39, -38)
    stand("IronColumn4", -39, -34)
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("IronDrills") }
    T.truthy(task:findPartialLocation(player), "a spot")
    T.truthy(task.take_down and #task.take_down > 0, "something to take down")
    T.eq(task.take_down[1].name, "IronColumn4")
    T.falsy(task.over, "nothing left marked")
  end)

  T.it("are taken down once the new buildings are in hand, and no longer expected to stand", function()
    column_patch()
    local player = Fakes.player{ surface = Lab.surface(),
      items = { ["electric-mining-drill"] = 9, ["transport-belt"] = 50, ["small-electric-pole"] = 20 } }
    local burners = stand("IronColumn4", -39, -38)
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("IronDrills"),
      location = { x = -39.5, y = -39.5 }, take_down = { burners } }
    local machine = GoalMachine:new()
    task:tick{ player = player, machine = machine }
    local push = machine.goals.current
    T.eq(getmetatable(push), RebuildBlueprintTask)
    T.eq(push.blueprint, burners)
    T.truthy(push.for_good, "nothing built anew")
    T.same(storage.replaced[1], { "IronColumn4" })
    local expected = StageTask:new{ before = { "IronColumn4", "IronColumn4" } }:expected(player)
    T.eq(expected.iron, 4, "one of the two columns is gone")
  end)

  -- the names of what may be taken down for an iron drill column, sorted
  local function may_go()
    local found = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("IronDrills") }:burners(Fakes.player{ surface = Lab.surface() })
    local seen, names = {}, {}
    for _, placed in pairs(found.entities) do
      if not seen[placed] then
        seen[placed] = true
        names[#names + 1] = placed.name
      end
    end
    table.sort(names)
    return names, found
  end

  T.it("go when out of ore too, with the red science against them", function()
    column_patch()
    local burners = stand("IronColumn4", -39, -38)
    local science = stand("RedScienceAtColumn", -51, -38)
    T.same((may_go()), { "IronColumn4", "RedScienceAtColumn" }, "at work")
    -- (a column whose drill has run dry is none of those at work, Rule.blueprints, until rebuild_depleted moves it)
    burners.isOperational = function() return false end
    local names, found = may_go()
    T.same(names, { "IronColumn4", "RedScienceAtColumn" }, "out of ore")
    T.eq(found.host[science], burners)
  end)

  T.it("leave the red science to go alone once the column is moved away", function()
    column_patch()
    local burners = stand("IronColumn4", -39, -38)
    local science = stand("RedScienceAtColumn", -51, -38)
    for i in ipairs(burners.buildings) do burners:entity(i).destroy() end
    T.same((may_go()), { "RedScienceAtColumn" })
    local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("IronDrills") }
    local _, found = may_go()
    -- (the science's lab stands at its west end)
    local hit, drills = task:under(Fakes.player{ surface = Lab.surface() }, { x = -50.5, y = -37.5 }, {}, found)
    T.eq(hit[1], science)
    T.eq(drills, 0)
  end)
end)
