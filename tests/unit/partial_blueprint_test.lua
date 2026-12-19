local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

T.describe("A partial blueprint", function()
  local player
  local function column() return BlueprintLibrary.get("CoalBeltColumn") end
  local function drills(blueprint, skip)
    local all, left = 0, 0
    for i, building in ipairs(blueprint.buildings) do
      if building.type == "electric-mining-drill" then
        all = all + 1
        if skip and skip[i] then left = left + 1 end
      end
    end
    return all, all - left
  end

  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("takes every drill on a patch wide enough", function()
    Lab.patch("coal", -8, -14, 8, 14)
    player = Fakes.player{ surface = Lab.surface() }
    local task = BuildBlueprintTask:new{ blueprint = column() }
    T.truthy(task:findLocation(player), "a spot")
    local all, kept = drills(column(), task.skip)
    T.eq(all, 9)
    T.eq(kept, 9)
  end)

  T.it("leaves out the drills with no ore under them", function()
    Lab.patch("coal", 0, 0, 6, 6)
    player = Fakes.player{ surface = Lab.surface() }
    local task = BuildBlueprintTask:new{ blueprint = column() }
    T.truthy(task:findLocation(player), "a spot")
    local _, kept = drills(column(), task.skip)
    T.truthy(kept >= 2 and kept < 9, "some of them: " .. kept)
  end)

  T.it("puts no building on a belt of ours, which only a lane may hold", function()
    player = Fakes.player{ surface = Lab.surface() }
    local blueprint = column()
    local drill = { type = "electric-mining-drill", position = { x = 0, y = 0 } }
    local task = BuildBlueprintTask:new{ blueprint = blueprint }
    T.truthy(task:footprintFree(player, drill, { x = 0.5, y = 0.5 }), "empty ground")
    Lab.entity("transport-belt", { 2.5, 0.5 })
    T.truthy(task:footprintFree(player, drill, { x = 0.5, y = 0.5 }), "beside it")
    Lab.entity("transport-belt", { 1.5, 0.5 })
    T.falsy(task:footprintFree(player, drill, { x = 0.5, y = 0.5 }), "under it")
  end)

  T.it("gives no spot for fewer than min_drills", function()
    Lab.ore("coal", 0, 0)
    player = Fakes.player{ surface = Lab.surface() }
    local blueprint = column():instantiate()
    blueprint.partial = { min_drills = 9 }
    T.eq(BuildBlueprintTask:new{ blueprint = blueprint }:findLocation(player), nil)
  end)

  -- a coal column built but for its first `missing` drills (and its first belt, with `belt`)
  local function built(missing, belt)
    local blueprint = column():instantiate()
    for i, building in ipairs(blueprint.buildings) do
      if building.type == "electric-mining-drill" and missing > 0 then
        missing = missing - 1
      elseif building.type == "transport-belt" and belt then
        belt = false
      else
        building.entity = Lab.entity(building.type, { building.position.x - 3, building.position.y - 10 })
      end
    end
    return BuildBlueprintTask:new{ blueprint = column(), built = blueprint, location = { x = -2.5, y = -9.5 } }, blueprint
  end

  T.it("does without the drills out of reach instead of moving", function()
    local task, blueprint = built(2)
    T.falsy(blueprint:allPlaced(), "two are missing")
    T.truthy(task:leaveOut())
    T.truthy(blueprint:allPlaced(), "nothing missing any more")
    T.truthy(task.location, "where it was")
  end)

  T.it("moves when too few drills stand, or something else is missing", function()
    local task, blueprint = built(8)
    T.falsy(task:leaveOut(), "one of nine, two wanted")
    task, blueprint = built(1, true)
    T.falsy(task:leaveOut(), "no belt")
    T.falsy(blueprint:allPlaced())
  end)

  T.it("stands without the skipped drills, and works on when one runs out", function()
    local blueprint = column():instantiate()
    local skipped
    for i, building in ipairs(blueprint.buildings) do
      if building.type == "electric-mining-drill" and not skipped then
        building.skipped, skipped = true, i
      else
        building.entity = Lab.entity(building.type, { building.position.x - 3, building.position.y - 10 })
      end
    end
    T.truthy(blueprint:allPlaced(), "all but the skipped one")
    T.truthy(blueprint:productionRate("coal") > 0)
    T.truthy(blueprint:productionRate("coal") <= column():productionRate("coal") + 1e-9, "no more than all nine")
  end)

  T.it("no blueprint with electric drills has underground belts: none waits for logistics", function()
    local with = {}
    for _, blueprint in ipairs(BlueprintLibrary.listed()) do
      local drill, underground = false, false
      for _, building in ipairs(blueprint.buildings) do
        if building.type == "electric-mining-drill" then drill = true end
        if building.type == "underground-belt" then underground = true end
      end
      if drill and underground then with[#with + 1] = blueprint.name end
    end
    T.same(with, {})
  end)
end)
