local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- A burner drill (2x2) to be placed centered on (10, 10), i.e. on tiles 9..10.
local SPOT = { x = 10, y = 10 }
local function place_drill(fields)
  local task = PlaceBuildingTask:new{ type = "burner-mining-drill", position = SPOT, direction = defines.direction.north }
  for k, v in pairs(fields or {}) do task[k] = v end
  return task
end

local function only_goal(machine)
  local goals = Fakes.goals(machine)
  return #goals == 1 and goals[1] or nil
end

T.describe("PlaceBuildingTask", function()
  T.before_each(function() Lab.reset() end)

  T.it("walks closer first when too far away", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = -20, y = 10 }, items = { ["burner-mining-drill"] = 1 } }
    local machine = GoalMachine:new()
    place_drill():tick{ player = player, machine = machine }
    T.same(Fakes.goal_classes(machine), { "MoveToPointTask" }, "tasks")
  end)

  T.it("steps off the spot instead of building on itself", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 10 }, items = { ["burner-mining-drill"] = 1 } }
    local machine = GoalMachine:new()
    place_drill():tick{ player = player, machine = machine }
    local walk = only_goal(machine)
    T.truthy(walk, "one walk task")
    T.truthy(walk.y < SPOT.y - 2, "stands above the building, y=" .. tostring(walk and walk.y))
  end)

  -- a drill column of 14 x 16 tiles with its area at (0, 0), as two pairs stood on seed 4
  local COLUMN = { x0 = 0, y0 = 0, x1 = 14, y1 = 16 }
  local function stand(position, attempt)
    return PlaceBuildingTask.sideSpot(Fakes.player{ surface = Lab.surface(), position = { x = -20, y = 0 } }, position, COLUMN, attempt)
  end

  T.it("builds a drill column from beside it, the nearer side first", function()
    T.eq(stand({ x = 3.5, y = 5.5 }, 1).x, -1, "left")
    T.eq(stand({ x = 10.5, y = 5.5 }, 1).x, 15, "right")
  end)

  T.it("builds a drill column from its ends where another column stands against its side", function()
    for y = 1, 13, 3 do
      Lab.surface().create_entity{ name = "electric-mining-drill", position = { x = 15.5, y = y + 0.5 }, force = game.forces.player }
    end
    local reach = PlaceBuildingTask.reach(Fakes.player{})
    for y = 0.5, 14.5 do
      local at = { x = 10.5, y = y }
      local spot = stand(at, 1)
      T.truthy(spot.y < 0 or spot.y > 16, "past an end for y " .. y)
      T.truthy(util.distance(spot, at) + spot.accuracy * 2 ^ 0.5 <= reach, "in reach of it for y " .. y)
    end
    T.truthy(stand({ x = 10.5, y = 2.5 }, 1).y < 0, "the nearer end")
  end)

  T.it("reaches every building of a drill pair between two others from outside its drills", function()
    local blueprint = BlueprintLibrary.get("IronDrillPair"):instantiate()
    local corner = { x = 0, y = 0 }
    local outside = BuildBlueprintTask.outside_of(blueprint, corner)
    for y = math.floor(outside.y0) - 1, math.ceil(outside.y1), 3 do -- (drills along both sides)
      for _, x in ipairs({ outside.x0 - 1.5, outside.x1 + 1.5 }) do
        Lab.surface().create_entity{ name = "electric-mining-drill", position = { x, y + 1.5 }, force = game.forces.player }
      end
    end
    local player = Fakes.player{ surface = Lab.surface(), position = { x = -20, y = 0 } }
    for _, building in ipairs(blueprint.buildings) do
      local at = { x = corner.x + building.position.x, y = corner.y + building.position.y }
      local spot = PlaceBuildingTask.sideSpot(player, at, outside, 1)
      local name = building.type .. " at " .. at.x .. ", " .. at.y
      T.truthy(util.distance(spot, at) + spot.accuracy * 2 ^ 0.5 <= PlaceBuildingTask.reach(player), name .. " in reach")
      T.truthy(Lab.surface().can_place_entity{ name = "character", position = { spot.x, spot.y } }, name .. ": room to stand")
    end
  end)

  T.it("places a belt of a column hemmed in by another from its end", function()
    for y = 1, 13, 3 do
      Lab.surface().create_entity{ name = "electric-mining-drill", position = { x = 15.5, y = y + 0.5 }, force = game.forces.player }
    end
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 12.9, y = 5.5 }, items = { ["transport-belt"] = 1 } }
    local machine = GoalMachine:new()
    local task = PlaceBuildingTask:new{ type = "transport-belt", position = { x = 10.5, y = 5.5 }, direction = defines.direction.south,
      outside = COLUMN }
    task:tick{ player = player, machine = machine }
    local walk = only_goal(machine)
    T.truthy(walk and walk.y < 0, "walks past the end")
    player.position = { x = walk.x, y = walk.y }
    task:tick{ player = player, machine = machine }
    T.truthy(task.placed and task.placed.valid, "placed from there")
  end)

  T.it("picks up what lies where it is to build first", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 7 }, items = { ["wooden-chest"] = 1 } }
    Lab.surface().create_entity{ name = "item-on-ground", position = { x = 10.5, y = 10.5 }, stack = { name = "coal" } }
    local task = PlaceBuildingTask:new{ type = "wooden-chest", position = { x = 10.5, y = 10.5 } }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.placed and task.placed.valid, "placed")
    T.eq(player.get_main_inventory().get_item_count("coal"), 1, "the coal taken")
  end)

  T.it("tells the wire_poles rule of a pole it put up", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 7 }, items = { ["small-electric-pole"] = 1 } }
    storage.wire_poles_check = { [player.index] = { tick = game.tick, apart = false } }
    local task = PlaceBuildingTask:new{ type = "small-electric-pole", position = { x = 10.5, y = 10.5 } }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.placed and task.placed.valid, "placed")
    T.eq(storage.wire_poles_check, nil, "the rule looks again")
  end)

  T.it("opens only the blueprint's slots of a chest", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 7 }, items = { ["wooden-chest"] = 1 } }
    local task = PlaceBuildingTask:new{ type = "wooden-chest", position = { x = 10.5, y = 10.5 }, building = { bar = 1 } }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.placed and task.placed.valid, "placed")
    T.eq(task.placed.get_inventory(defines.inventory.chest).get_insertable_count("iron-gear-wheel"), 100, "one stack of gears")
  end)

  T.it("places the building and takes it from the inventory", function()
    Lab.patch("iron-ore", 9, 9, 10, 10)
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 7 }, items = { ["burner-mining-drill"] = 1 } }
    local building = {}
    local task = place_drill{ building = building }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.placed and task.placed.valid, "placed")
    T.eq(task.placed.name, "burner-mining-drill", "entity")
    T.eq(building.entity, task.placed, "linked to the blueprint building")
    T.eq(player.inventory.get_item_count("burner-mining-drill"), 0, "item used")
    T.truthy(task:achieved{ player = player }, "achieved")
  end)

  T.it("gives up after five walks that don't get it there", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = -20, y = 10 }, items = { ["burner-mining-drill"] = 1 } }
    local task = place_drill()
    for i = 1, 6 do task:tick{ player = player, machine = GoalMachine:new() } end
    T.truthy(task.failed, "failed")
    T.truthy(task:achieved{ player = player }, "achieved (gave up)")
  end)

  T.it("gives up when the spot stays blocked, without using the item", function()
    Lab.entity("wooden-chest", { 9.5, 9.5 })
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 7 }, items = { ["burner-mining-drill"] = 1 } }
    local task = place_drill()
    task:tick{ player = player, machine = GoalMachine:new() }
    T.falsy(task.failed, "failed right away")
    T.eq(#player.printed, 1, "reported")
    task.blocked_since = game.tick - 1000 -- pretend it has been blocked for a while
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.failed, "failed")
    T.eq(#player.printed, 1, "reported once")
    T.eq(player.inventory.get_item_count("burner-mining-drill"), 1, "item kept")
  end)

  T.it("waits for a building that is still being crafted", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 7 },
      crafting_queue = { { recipe = "burner-mining-drill", count = 1, prerequisite = false } } }
    local machine = GoalMachine:new()
    local task = place_drill()
    task:tick{ player = player, machine = machine }
    T.falsy(task.failed, "failed")
    T.falsy(task:achieved{ player = player }, "achieved")
    T.same(Fakes.goals(machine), {}, "tasks")
  end)

  T.it("makes room for a crafted building that has no slot to come out to", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 7 }, slots = 1, items = { ["stone-brick"] = 100 },
      crafting_queue = { { recipe = "burner-mining-drill", count = 1, prerequisite = false } } }
    local machine = GoalMachine:new()
    place_drill():tick{ player = player, machine = machine }
    T.same(Fakes.goal_classes(machine), { "MakeRoomTask" }, "tasks")
  end)

  T.it("gives up when the item isn't in the inventory", function()
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 10, y = 7 } }
    local task = place_drill()
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.failed, "failed")
  end)
end)

T.describe("Picking a building up again (real character)", function()
  T.before_each(function() Lab.reset() end)

  -- BuildBlueprintTask's retry relies on mine_entity returning the building
  -- and its fuel to the inventory; the fake player only pretends to.
  T.it("mine_entity puts the building and its fuel back into the inventory", function()
    local character = Lab.entity("character", { 0.5, 0.5 })
    local drill = Lab.entity("burner-mining-drill", { 4, 4 })
    drill.get_fuel_inventory().insert{ name = "coal", count = 3 }
    T.truthy(character.mine_entity(drill, true), "mined")
    T.falsy(drill.valid, "drill gone")
    local inventory = character.get_main_inventory()
    T.eq(inventory.get_item_count("burner-mining-drill"), 1, "drill in the inventory")
    T.eq(inventory.get_item_count("coal"), 3, "fuel in the inventory")
  end)
end)

T.describe("ClearAreaTask", function()
  local AREA = { left_top = { x = 0, y = 0 }, right_bottom = { x = 10, y = 10 } }
  T.before_each(function() Lab.reset() end)

  T.it("mines the nearest tree or rock first", function()
    Lab.entity("tree-01", { 8.5, 8.5 }, "neutral")
    local rock = Lab.entity("big-rock", { 2.5, 2.5 }, "neutral")
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
    local machine = GoalMachine:new()
    local task = ClearAreaTask:new{ area = AREA }
    task:tick{ player = player, machine = machine }
    local goal = only_goal(machine)
    T.eq(getmetatable(goal), MineEntityTask, "task")
    T.eq(goal.entity, rock, "nearest first")
    T.falsy(task:achieved{ player = player }, "achieved")
  end)

  T.it("ignores what is outside the area", function()
    Lab.entity("tree-01", { 15.5, 15.5 }, "neutral")
    local player = Fakes.player{ surface = Lab.surface() }
    local machine = GoalMachine:new()
    local task = ClearAreaTask:new{ area = AREA }
    task:tick{ player = player, machine = machine }
    T.same(Fakes.goals(machine), {}, "tasks")
    T.truthy(task:achieved{ player = player }, "achieved")
  end)

  T.it("skips obstacles the bot can't get to instead of looping on them", function()
    Unreachable.mark(Lab.entity("tree-01", { 5.5, 5.5 }, "neutral"))
    local player = Fakes.player{ surface = Lab.surface() }
    local machine = GoalMachine:new()
    local task = ClearAreaTask:new{ area = AREA }
    task:tick{ player = player, machine = machine }
    T.same(Fakes.goals(machine), {}, "tasks")
    T.truthy(task:achieved{ player = player }, "achieved")
  end)
end)
