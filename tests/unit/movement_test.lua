local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

local function walk_to(x, y, fields)
  local task = MoveToPointTask:new{ x = x, y = y }
  for k, v in pairs(fields or {}) do task[k] = v end
  return task
end

-- what a stuck check sees: no movement and no getting closer for longer
-- than allowed
local function pretend_stuck(task, player)
  task.progress_position = { x = player.position.x, y = player.position.y }
  task.best_distance = util.distance(player.position, { x = task.x, y = task.y })
  task.progress_tick = game.tick - 1000
  task.closer_tick = game.tick - 1000
end

T.describe("MoveToPointTask bearings", function()
  local task = walk_to(0, 0)

  T.it("measures bearings clockwise from north", function()
    local player = Fakes.player()
    T.near(task:getBearingToTarget(player, { x = 0, y = -5 }), 0, 1e-6, "north")
    T.near(task:getBearingToTarget(player, { x = 5, y = 0 }), 90, 1e-6, "east")
    T.near(task:getBearingToTarget(player, { x = 0, y = 5 }), 180, 1e-6, "south")
    T.near(task:getBearingToTarget(player, { x = -5, y = 0 }), 270, 1e-6, "west")
    T.near(task:getBearingToTarget(player, { x = 5, y = -5 }), 45, 1e-6, "north-east")
  end)

  T.it("turns bearings into the 8 walking directions", function()
    local expected = { [0] = "north", [30] = "northeast", [90] = "east", [135] = "southeast",
      [180] = "south", [225] = "southwest", [270] = "west", [315] = "northwest", [350] = "north" }
    for bearing, direction in pairs(expected) do
      T.eq(task:getDirection(bearing), direction, "bearing " .. bearing)
    end
  end)
end)

T.describe("MoveToPointTask", function()
  T.it("stops the character when it arrives", function()
    local player = Fakes.player{ position = { x = 10.5, y = 0 } }
    player.walking_state = { walking = true, direction = defines.direction.east }
    T.truthy(walk_to(10, 0):achieved{ player = player }, "achieved")
    T.falsy(player.walking_state.walking, "still walking")
  end)

  T.it("is not done while far away", function()
    local player = Fakes.player{ position = { x = 0, y = 0 } }
    T.falsy(walk_to(10, 0):achieved{ player = player }, "achieved")
  end)

  T.it("can stop as soon as the entity is within reach", function()
    local rock = { valid = true, name = "huge-rock", position = { x = 10, y = 0 } }
    local player = Fakes.player{ can_reach = function(entity) return entity == rock end }
    T.truthy(walk_to(10, 0, { entity = rock, reach = true }):achieved{ player = player }, "with reach")
    T.falsy(walk_to(10, 0, { entity = rock }):achieved{ player = player }, "without reach")
  end)

  T.it("asks the pathfinder the first time it gets stuck", function()
    local surface = Fakes.pathfinding_surface(7)
    local player = Fakes.player{ surface = surface }
    local task = walk_to(10, 0)
    pretend_stuck(task, player)
    task:checkProgress(player)
    T.eq(#surface.requests, 1, "path requests")
    T.same(surface.requests[1].goal, { x = 10, y = 0 }, "goal")
    T.eq(task.request_id, 7, "request id")
    T.falsy(task.stuck, "gave up")
  end)

  T.it("asks only for a route within reach when walking next to an entity", function()
    local surface = Fakes.pathfinding_surface(7)
    local player = Fakes.player{ surface = surface, can_reach = function() return false end }
    player.reach_distance = 10
    local furnace = { valid = true, name = "stone-furnace", position = { x = 20, y = 0 },
                      prototype = prototypes.entity["stone-furnace"] }
    local near = MoveToPointTask.next_to(furnace)
    pretend_stuck(near, player)
    near:checkProgress(player)
    local mine = walk_to(20, 0, { entity = furnace, reach = true })
    pretend_stuck(mine, player)
    mine:checkProgress(player)
    T.eq(surface.requests[1].radius, 6, "next to it: anywhere within reach")
    T.near(surface.requests[2].radius, 2.2, 0.05, "a plain reach move: next to it")
    -- no route for the wide one: the same walk asks again, next to it
    storage.path_results = { [7] = { try_again_later = false } }
    near:followPath(player)
    T.near(surface.requests[3].radius, 2.2, 0.05, "narrow")
    T.falsy(near.stuck)
  end)

  T.it("asks the pathfinder when walking doesn't bring it closer", function()
    local surface = Fakes.pathfinding_surface(7)
    local player = Fakes.player{ surface = surface, position = { x = -30, y = 0 } }
    local task = walk_to(10, 0)
    task.best_distance = 5 -- it was 5 tiles away, now it is 40, and it keeps moving
    task.closer_tick = game.tick - 1000
    task:checkProgress(player)
    T.eq(#surface.requests, 1, "path requests")
  end)

  T.it("gives steering a while to get round an obstacle", function()
    local surface = Fakes.pathfinding_surface(7)
    local player = Fakes.player{ surface = surface, position = { x = -30, y = 0 } }
    local task = walk_to(10, 0)
    task.best_distance = 5
    task.closer_tick = game.tick - 300 -- 5 s
    task:checkProgress(player)
    T.eq(#surface.requests, 0, "path requests")
  end)

  T.it("counts getting closer as progress", function()
    local surface = Fakes.pathfinding_surface(7)
    local player = Fakes.player{ surface = surface, position = { x = 0, y = 0 } }
    local task = walk_to(10, 0)
    task.best_distance = 12
    task.closer_tick = game.tick - 1000
    task:checkProgress(player)
    T.eq(#surface.requests, 0, "path requests")
    T.eq(task.best_distance, 10, "closest so far")
  end)

  T.it("turns the short way round past north", function()
    Lab.reset()
    -- the target is a little east of due north, the character heads a little west of it
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 0.5, y = 0.5 } }
    local task = walk_to(1.5, -20)
    task.current_bearing = 355
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.current_bearing < 10, "bearing " .. task.current_bearing)
    T.eq(player.walking_state.direction, defines.direction.north, "direction")
  end)

  T.it("steps out of a gap when the pathfinder finds no route", function()
    Lab.reset()
    -- wedged between two buildings, open to the north and south
    Lab.entity("burner-mining-drill", { -1, 1 })
    Lab.entity("stone-furnace", { 1, 1 })
    local player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 1 } }
    storage.path_results = { [7] = { path = nil } }
    local task = walk_to(0.5, -20, { path_requested = true, request_id = 7 })
    task:tick{ player = player, machine = GoalMachine:new() }
    T.falsy(task.stuck, "gave up")
    T.same(task.escape, { x = 0, y = -0.5 }, "steps north, towards the target")
    task:tick{ player = player, machine = GoalMachine:new() }
    T.eq(player.walking_state.direction, defines.direction.north, "walks there")
  end)

  T.it("stuck on the route, tries every way out, then gives up and remembers the target", function()
    local rock = { valid = true, name = "huge-rock", position = { x = 10, y = 0 } }
    local player = Fakes.player{ surface = Fakes.pathfinding_surface(7) }
    local task = walk_to(10, 0, { entity = rock, reach = true, path_requested = true })
    pretend_stuck(task, player)
    task:checkProgress(player)
    T.falsy(task.stuck, "not yet")
    T.truthy(task.wiggle, "tries the ways out")
    task.wiggle = nil
    pretend_stuck(task, player)
    task:checkProgress(player)
    T.truthy(task.stuck, "gave up")
    T.truthy(Unreachable.is(rock), "remembered as unreachable")
    T.truthy(task:achieved{ player = player }, "achieved (gave up)")
  end)

  T.it("follows the pathfinder's waypoints", function()
    local player = Fakes.player{ position = { x = 0, y = 0 } }
    local task = walk_to(10, 0, { path_requested = true, request_id = 7 })
    storage.path_results = { [7] = { path = {
      { position = { x = 0.1, y = 0 } }, -- already there
      { position = { x = 5, y = 0 } },
    } } }
    task:tick{ player = player, machine = GoalMachine:new() } -- picks up the answer
    T.eq(storage.path_results[7], nil, "answer consumed")
    task:tick{ player = player, machine = GoalMachine:new() } -- starts walking
    T.eq(task.waypoint, 2, "skipped the waypoint it stands on")
    T.same(player.walking_state, { walking = true, direction = defines.direction.east }, "walking")
  end)

  T.it("waits, standing, for the pathfinder's answer", function()
    local player = Fakes.player()
    player.walking_state = { walking = true, direction = defines.direction.east }
    local task = walk_to(10, 0, { path_requested = true, request_id = 7 })
    storage.path_results = {}
    task:tick{ player = player, machine = GoalMachine:new() }
    T.falsy(player.walking_state.walking, "walking")
    T.falsy(task.stuck, "gave up")
  end)

  T.it("tries every way out when there is no route from a step aside either", function()
    local player = Fakes.player()
    local task = walk_to(10, 0, { path_requested = true, request_id = 7, escaped = true })
    storage.path_results = { [7] = { try_again_later = false } }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.falsy(task.stuck, "gave up")
    task:tick{ player = player, machine = GoalMachine:new() }
    T.same(player.walking_state, { walking = true, direction = defines.direction.south }, "walks south first")
  end)

  T.it("gives up when there is no route after that either", function()
    local rock = { valid = true, name = "huge-rock", position = { x = 10, y = 0 } }
    local player = Fakes.player()
    local task = walk_to(10, 0, { entity = rock, path_requested = true, request_id = 7, escaped = true, wiggled = true })
    storage.path_results = { [7] = { try_again_later = false } }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.stuck, "gave up")
    T.truthy(Unreachable.is(rock), "remembered as unreachable")
  end)
end)

T.describe("Unreachable", function()
  T.it("remembers entities by name and position", function()
    local rock = { valid = true, name = "huge-rock", position = { x = 1, y = 2 } }
    local other = { valid = true, name = "huge-rock", position = { x = 3, y = 2 } }
    Unreachable.mark(rock)
    T.truthy(Unreachable.is(rock), "marked")
    T.falsy(Unreachable.is(other), "other rock")
  end)

  T.it("forgets nothing but ignores invalid entities", function()
    local rock = { valid = true, name = "huge-rock", position = { x = 1, y = 2 } }
    Unreachable.mark(rock)
    rock.valid = false
    T.falsy(Unreachable.is(rock), "invalid")
  end)
end)

T.describe("Walking to reach an entity", function()
  local drill = { valid = true, name = "burner-mining-drill", position = { x = -42, y = 2 },
    bounding_box = { left_top = { x = -42.7, y = 1.3 }, right_bottom = { x = -41.3, y = 2.7 } },
    prototype = prototypes.entity["burner-mining-drill"] }

  T.it("doesn't end at the edge of the reach, where a nudge puts it out again", function()
    local player = Fakes.player{ position = { x = -36.35, y = -7.45 } } -- the game said: in reach
    player.reach_distance = 10
    local walk = MoveToPointTask.next_to(drill)
    T.falsy(walk:achieved{ player = player }, "10.05 tiles off the box")
    player.position = { x = -38, y = -5 }
    T.truthy(walk:achieved{ player = player }, "well within")
  end)

  T.it("ends as before where the reach is unknown", function()
    local player = Fakes.player{ position = { x = -36.35, y = -7.45 } }
    T.truthy(MoveToPointTask.next_to(drill):achieved{ player = player })
  end)

  T.it("fuelling skips a burner it walked to five times without reaching", function()
    Lab.reset()
    local entity = Lab.entity("burner-mining-drill", { 20, 0 })
    local player = Fakes.player{ surface = Lab.surface(), items = { coal = 50 }, can_reach = function() return false end }
    local task = FuelBuildingTask:new{ building = { entity = entity }, fuel = "coal", amount = 5 }
    local machine = GoalMachine:new()
    for i = 1, 5 do
      task:tick{ player = player, machine = machine }
      T.eq(getmetatable(machine.goals.current), MoveToPointTask, "walk " .. i)
      machine.goals = machine.goals.next
    end
    task:tick{ player = player, machine = machine }
    T.truthy(task:achieved{ player = player }, "skipped")
  end)
end)
