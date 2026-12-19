local T = require 'tests/lib/testing'
local Lab = require 'tests/lib/lab'
local Fakes = require 'tests/lib/fakes'

-- A blueprint whose planned spot is taken is put where its belts go through, or not built at all, with the reason
-- (Floorplan.replan, BuildBlueprintTask:refuse; user, 2026-12-19).
T.describe("A blueprint with no spot at its belts", function()
  local player, stages, chunks, route, when
  local ORDER = {
    { key = "A", build = { "IronDrills", "IronFurnaces" } },
    { key = "B", build = { "GearAssembler" } },
  }

  -- the plan of `order` on the lab surface, kept in storage as in a game
  local function compute(order)
    MilestoneGoalTask.stages = function() return order end
    return Floorplan.compute(player, "test")
  end
  local function task_of(name, slot)
    return BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get(name), slot = slot }
  end
  -- something of ours on a building of the planned spot
  local function take_spot(fp, slot)
    local cell = fp.cells[slot]
    local building = BlueprintLibrary.get(cell.name).buildings[1]
    Lab.entity("wooden-chest", { math.floor(cell.x + building.position.x) + 0.5, math.floor(cell.y + building.position.y) + 0.5 })
  end

  local function setup()
    Lab.reset()
    Lab.patch("iron-ore", -30, -36, -12, -6)
    stages, chunks, route, when = MilestoneGoalTask.stages, Floorplan.CHUNKS, Router.route, FloorplanRule.when
    FloorplanRule.when = nil -- (on off nauvis too)
    Floorplan.CHUNKS = 1
    storage.resource_managers[1] = ResourceManager:new()
    storage.not_built, storage.failed_goals, storage.fill_full, storage.floorplan = nil, nil, nil, nil
    player = Fakes.player{ surface = Lab.surface() }
  end
  local function teardown()
    MilestoneGoalTask.stages, Floorplan.CHUNKS, Router.route, FloorplanRule.when = stages, chunks, route, when
    storage.not_built, storage.failed_goals, storage.fill_full, storage.floorplan = nil, nil, nil, nil
    storage.floorplan_order, storage.floorplan_stage = nil, nil
  end
  -- (what the tests put in place of the game's is put back whatever comes of them)
  local function it(name, test)
    T.it(name, function()
      setup()
      local ok, err = pcall(test)
      teardown()
      if not ok then error(err, 0) end
    end)
  end

  it("moves to a spot its belts go to", function()
    local fp = compute(ORDER)
    local was = { fp.cells["B#1"].x, fp.cells["B#1"].y }
    take_spot(fp, "B#1")
    local position, why = Floorplan.spot(player, task_of("GearAssembler", "B#1"))
    T.truthy(position, "a spot")
    T.eq(why, nil)
    T.falsy(position.x == was[1] + 0.5 and position.y == was[2] + 0.5, "not the old one")
    T.truthy(Floorplan.net(player, "A#2", "B#1", "iron-plate").tiles, "its plates have a way")
  end)

  it("is refused when a belt of it has no way from any spot", function()
    local fp = compute(ORDER)
    take_spot(fp, "B#1")
    Router.route = function() return nil end
    local position, why = Floorplan.spot(player, task_of("GearAssembler", "B#1"))
    T.eq(position, nil)
    T.truthy(why and why:find("no way for its belt of iron-plate from A#2", 1, true), tostring(why))
    T.eq(fp.cells["B#1"], nil, "its ground let go")
  end)

  it("is not built, says why and leaves the others of its name to be built", function()
    compute(ORDER)
    local task = task_of("GearAssembler", "B#1")
    task.isBadSpot = function() return true end -- (no room anywhere)
    task.searchLocation = function() error("the bot's own search") end
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task:achieved{ player = player }, "done with")
    T.eq(#storage.not_built[1], 1)
    T.eq(storage.not_built[1][1].slot, "B#1")
    T.truthy(storage.not_built[1][1].why:find("no room", 1, true), storage.not_built[1][1].why)
    T.truthy(player.printed[1]:find("GearAssembler B#1 is not built: no room", 1, true), player.printed[1])
    T.falsy(MilestoneGoalTask.given_up(player, "GearAssembler"), "only this one")
  end)

  it("ends a stage's fill when one of as many as fit", function()
    compute(ORDER)
    local task = task_of("GearAssembler", "B#1")
    task.optional = true
    task:refuse(player, "no room")
    T.truthy(storage.fill_full[1].GearAssembler)
  end)

  it("with no belts in the plan is looked a place for by the bot", function()
    compute({ { key = "B", build = { "GearAssembler" } } })
    local task = task_of("GearAssembler", "B#1")
    task.isBadSpot = function() return true end
    local position, why = Floorplan.spot(player, task)
    T.eq(position, nil)
    T.eq(why, nil, "no reason: not refused")
  end)

  it("takes what it was to feed with it", function()
    storage.not_built = { [1] = { { name = "IronDrills", slot = "A#1", why = "no room", tick = 0 } } }
    local blueprint = BlueprintLibrary.get("IronFurnaces"):instantiate()
    blueprint.fed_by = "IronDrills"
    local task = BuildBlueprintTask:new{ blueprint = blueprint, slot = "A#2" }
    T.eq(task:findLocation(player), nil)
    T.truthy(task.refused and task.refused:find("A#1", 1, true), tostring(task.refused))
  end)
end)
