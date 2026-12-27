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
    T.truthy(task.squeeze, "looks for the way out")
    local last = task.squeeze.turns[#task.squeeze.turns]
    T.truthy(last.y < 0 and math.abs(last.x) < 0.01, "out to the north, straight: " .. last.x .. ", " .. last.y)
    task:tick{ player = player, machine = GoalMachine:new() }
    T.eq(player.walking_state.direction, defines.direction.north, "walks there")
  end)

  -- seed 4, minute 33.6 (2026-12-26): the last engine of the tail of R32 is a hole among its neighbours; the bot stood
  -- 8.7 tiles from it, in reach, and walked off trying every way out, until the tail was given up
  T.it("stays where a building is in reach when there is no route closer to it", function()
    Lab.reset()
    local function walk_from(y)
      local player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = y } }
      storage.path_results = { [7] = { path = nil } }
      local task = walk_to(0, -3, { near = { x = 0, y = 0, distance = 6, reach = 9 }, path_requested = true, request_id = 7 })
      T.falsy(task:achieved{ player = player }, "walks on while there may be a way")
      task:tick{ player = player, machine = GoalMachine:new() }
      return task, player
    end
    local task, player = walk_from(8.7)
    T.truthy(task:achieved{ player = player }, "in reach: ends there")
    T.falsy(task.squeeze or task.escape or task.wiggle, "tries no way out")
    T.falsy(player.walking_state.walking, "stands")
    task, player = walk_from(9.5)
    T.falsy(task:achieved{ player = player }, "out of reach: goes on")
    T.truthy(task.squeeze or task.escape or task.wiggle, "tries a way out")
  end)

  T.it("puts the last engine of a power tail into its hole from beside the tail", function()
    local s = Lab.reset()
    local DX, DY = -50, -40 -- (the tail of R32 on seed 4, moved to the lab's ground)
    local function put(name, x, y)
      s.create_entity{ name = name, position = { x + DX, y + DY }, direction = defines.direction.east, force = "player" }
    end
    for _, y in ipairs({ 34.5, 37.5, 40.5, 43.5 }) do
      put("steam-engine", 47.5, y); put("boiler", 57, y); put("pipe", 50.5, y)
      if y ~= 37.5 then put("steam-engine", 53.5, y) end
    end
    local player = Fakes.player{ surface = s, position = { x = 44.5 + DX, y = 38.5 + DY }, items = { ["steam-engine"] = 1 } }
    local task = PlaceBuildingTask:new{ type = "steam-engine", position = { x = 53.5 + DX, y = 37.5 + DY }, direction = defines.direction.east }
    local machine = GoalMachine:new()
    task:tick{ player = player, machine = machine }
    local walk = Fakes.goals(machine)[1]
    T.truthy(walk and walk.near, "walks nearer first")
    -- where the bot stood in the game, and the pathfinder's answer there
    player.position = { x = 49.1 + DX, y = 45 + DY }
    storage.path_results = { [7] = { path = nil } }
    walk.path_requested, walk.request_id = true, 7
    walk:tick{ player = player, machine = machine }
    T.truthy(walk:achieved{ player = player }, "the walk ends in reach")
    task:tick{ player = player, machine = machine }
    T.truthy(task.placed and task.placed.valid, "the engine stands")
  end)

  -- seed 4, minute 22.5 (2026-12-18): a power row's engines 3 apart leave
  -- half-tile slits; steering went into one from the boilers' side, to its
  -- end at a chest of the mall beside it, and the pathfinder saw no way out
  local function power_row_slit()
    local s = Lab.reset()
    local DX, DY = -50, -28
    local function put(name, x, y, dir)
      return s.create_entity{ name = name, position = { x + DX, y + DY }, direction = dir, force = "player" }
    end
    put("assembling-machine-1", 47.5, 26.5); put("assembling-machine-1", 47.5, 30.5)
    for _, p in ipairs({ { 45.5, 26.5 }, { 45.5, 30.5 }, { 49.5, 26.5 }, { 49.5, 30.5 } }) do
      put("inserter", p[1], p[2], defines.direction.east)
    end
    for _, p in ipairs({ { 45.5, 28.5 }, { 49.5, 28.5 }, { 49.5, 22.5 }, { 50.5, 25.5 }, { 50.5, 31.5 }, { 50.5, 34.5 } }) do
      put("small-electric-pole", p[1], p[2])
    end
    put("iron-chest", 50.5, 26.5); put("iron-chest", 50.5, 30.5)
    for _, y in ipairs({ 25.5, 28.5, 31.5, 34.5 }) do
      put("steam-engine", 53.5, y, defines.direction.east)
      put("boiler", 57, y, defines.direction.east)
      put("burner-inserter", 58.5, y, defines.direction.west)
    end
    return s, DX, DY
  end

  T.it("finds the way out of a slit between two engines, along it", function()
    local s, DX, DY = power_row_slit()
    local character = s.create_entity{ name = "character", position = { 51.1 + DX, 27 + DY }, force = "player" }
    local turns = MoveToPointTask.squeeze_out(s, character, character.position)
    T.truthy(turns, "a way out")
    T.eq(#turns, 1, "straight")
    T.truthy(turns[1].x - DX > 58.3, "past the boilers: " .. (turns[1].x - DX))
    T.near(turns[1].y - DY, 27, 0.01, "along the slit")
    character.destroy()
  end)

  T.it("walks the way out, then asks the pathfinder again", function()
    local s, DX, DY = power_row_slit()
    local player = Fakes.player{ surface = s, position = { x = 51.1 + DX, y = 27 + DY } }
    storage.path_results = { [7] = { path = nil } }
    local task = walk_to(36 + DX, -70 + DY, { path_requested = true, request_id = 7 })
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.squeeze, "squeezing out")
    task:tick{ player = player, machine = GoalMachine:new() }
    T.eq(player.walking_state.direction, defines.direction.east, "east along the slit, not towards the target")
    player.position = { x = task.squeeze.turns[1].x + 0.05, y = task.squeeze.turns[1].y }
    player.surface = Fakes.pathfinding_surface(8)
    task:tick{ player = player, machine = GoalMachine:new() }
    T.falsy(task.squeeze, "out")
    T.truthy(task.path_requested, "asked again")
  end)

  -- a surface like `s` whose path requests are only noted
  local function asked_only(s, request_id)
    return setmetatable(Fakes.pathfinding_surface(request_id), { __index = function(_, key) return s[key] end })
  end

  -- where the lines of the tile borders lead from (x, y), or nil; whether that is in the open already
  local function out_on_borders(s, x, y)
    local from = { x = x, y = y }
    local character = s.create_entity{ name = "character", position = from, force = "player" }
    local turns, open = MoveToPointTask.squeeze_out(s, character, from, nil, true)
    character.destroy()
    return turns and turns[#turns], open
  end

  -- seed 4, minute 302 (2026-12-27): pressed against an engine the character stood 0.05 off the middle of the slit; none
  -- of the lines through its spot went on between the boilers, and the bot stood there to the end of the run
  T.it("finds the way out of the slit from every height the character can stand at", function()
    local s, DX, DY = power_row_slit()
    for _, x in ipairs({ 51.05078125, 53.5, 55.796875 }) do
      for k = -12, 12 do
        local from = "from (" .. x .. ", " .. 27 + k / 256 .. ")"
        local last = out_on_borders(s, x + DX, 27 + k / 256 + DY)
        T.truthy(last, "a way out " .. from)
        T.truthy(last.x - DX > 58.3, from .. " past the boilers, not past the chest: " .. last.x - DX)
        T.near(last.y - DY, 27, 0.01, from .. " along the slit")
      end
    end
  end)

  T.it("a way out that can't be walked is followed by the one on the tile borders' lines, once", function()
    local s, DX, DY = power_row_slit()
    local player = Fakes.player{ surface = asked_only(s, 8), position = { x = 51.05078125 + DX, y = 27.046875 + DY } }
    storage.path_results = { [7] = { path = nil } }
    local task = walk_to(38 + DX, -2.7 + DY, { path_requested = true, request_id = 7 })
    local function tick() task:tick{ player = player, machine = GoalMachine:new() } end
    local function stand_still()
      tick()
      task.squeeze.moved = game.tick - 100
      tick()
    end
    tick()
    T.truthy(task.squeeze.turns[#task.squeeze.turns].x - DX < 51, "past the chest first: 0.004 wide")
    stand_still()
    T.truthy(task.squeeze, "looks again")
    T.truthy(task.squeeze.turns[#task.squeeze.turns].x - DX > 58.3, "past the boilers then")
    tick()
    T.eq(player.walking_state.direction, defines.direction.east, "walks there")
    stand_still()
    T.falsy(task.squeeze, "not a third time")
    T.eq(#player.surface.requests, 1, "asks the pathfinder")
  end)

  T.it("finds the way out at the far end of a gap along two engines and a boiler", function()
    local s = Lab.reset()
    local DX, DY = -50, -40
    local function put(name, x, y)
      s.create_entity{ name = name, position = { x + DX, y + DY }, direction = defines.direction.east, force = "player" }
    end
    for _, y in ipairs({ 37.5, 40.5 }) do
      put("steam-engine", 47.5, y); put("pipe", 50.5, y); put("steam-engine", 53.5, y); put("boiler", 57, y)
    end
    put("iron-chest", 44.5, 38.5)
    local character = s.create_entity{ name = "character", position = { 45.05 + DX, 39 + DY }, force = "player" }
    T.eq(MoveToPointTask.squeeze_out(s, character, character.position), nil, "further than the first search looks")
    character.destroy()
    local last = out_on_borders(s, 45.05 + DX, 38.953125 + DY)
    T.truthy(last and last.x - DX > 58.2, "past the boilers")
  end)

  T.it("asks for a route within reach again once the tile borders' lines have led out", function()
    local s, DX, DY = power_row_slit()
    local player = Fakes.player{ surface = asked_only(s, 7), position = { x = 51.05078125 + DX, y = 26.953125 + DY },
      can_reach = function() return false end }
    player.reach_distance = 10
    local task = MoveToPointTask.next_to({ valid = true, name = "stone-furnace", position = { x = 38 + DX, y = DY },
      prototype = prototypes.entity["stone-furnace"] })
    pretend_stuck(task, player)
    for i = 1, 3 do -- asks; no route within reach, asks for one next to it; none either
      task:tick{ player = player, machine = GoalMachine:new() }
      storage.path_results = { [7] = { try_again_later = false } }
    end
    T.truthy(task.squeeze, "squeezing out")
    local last = task.squeeze.turns[#task.squeeze.turns]
    player.position = { x = last.x, y = last.y }
    task:tick{ player = player, machine = GoalMachine:new() }
    local radii = {}
    for i, request in ipairs(player.surface.requests) do radii[i] = request.radius end
    T.eq(#radii, 3, "path requests")
    T.eq(radii[1], 6, "within reach")
    T.near(radii[2], 2.2, 0.05, "next to it")
    T.eq(radii[3], 6, "out of the gap: within reach again")
  end)

  T.it("looks for no way on the tile borders' lines in the open, nor with no free cell beside it", function()
    local s = Lab.reset()
    local last, open = out_on_borders(s, 0.33, 0.3)
    T.falsy(last, "in the open")
    T.truthy(open, "said to be open")
    storage.path_results = { [7] = { path = nil } }
    local task = walk_to(10, 0, { path_requested = true, request_id = 7 })
    task:tick{ player = Fakes.player{ surface = s, position = { x = 0.33, y = 0.3 } }, machine = GoalMachine:new() }
    T.falsy(task.squeeze, "no way out to walk")
    T.truthy(task.escape, "steps aside as before")
    local player = Fakes.player{ surface = asked_only(s, 7), position = task.escape }
    task:tick{ player = player, machine = GoalMachine:new() }
    storage.path_results = { [7] = { path = nil } }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.falsy(task.squeeze, "nor from the step aside")
    T.truthy(task.wiggle, "tries every way out as before")
    Lab.water(-1, 0)
    last, open = out_on_borders(s, 0.02, 0.5)
    T.falsy(last, "pressed into the water's edge")
    T.falsy(open, "not open")
  end)

  -- seed 4, minute 385 of a run from the save of 300 (2026-12-27): the lane between the mall and a power row, shut by the
  -- poles of a new power line, (47.5, 32.5) and (50.5, 27.5), with half a tile free beside them. Inside it is open for
  -- 4.1 tiles, which passed for the open: from there no route, and 68 of 3000 walks ended in it
  local function shut_lane()
    local s = Lab.reset()
    local DX, DY = -50, -30
    local function put(name, spots)
      for _, p in ipairs(spots) do
        T.truthy(s.create_entity{ name = name, position = { p[1] + DX, p[2] + DY }, direction = defines.direction.east, force = "player" }, name)
      end
    end
    put("assembling-machine-1", { { 47.5, 26.5 }, { 47.5, 30.5 } })
    put("inserter", { { 45.5, 26.5 }, { 49.5, 26.5 }, { 47.5, 28.5 }, { 45.5, 30.5 } })
    put("small-electric-pole", { { 45.5, 25.5 }, { 50.5, 25.5 }, { 50.5, 27.5 }, { 45.5, 28.5 }, { 49.5, 28.5 }, { 50.5, 31.5 }, { 47.5, 32.5 } })
    put("iron-chest", { { 50.5, 26.5 } })
    put("pipe", { { 50.5, 34.5 } })
    put("steam-engine", { { 47.5, 34.5 }, { 53.5, 25.5 }, { 53.5, 28.5 }, { 53.5, 31.5 }, { 53.5, 34.5 } })
    put("boiler", { { 57, 25.5 }, { 57, 28.5 }, { 57, 31.5 }, { 57, 34.5 } })
    local player = Fakes.player{ surface = asked_only(s, 7), position = { x = 0, y = 0 } }
    local task = walk_to(38 + DX, -2.7 + DY, { path_requested = true, request_id = 7 })
    return {
      task = task,
      stand = function(x, y) player.position = { x = x + DX, y = y + DY } end,
      no_route = function()
        storage.path_results = { [7] = { path = nil } }
        task:tick{ player = player, machine = GoalMachine:new() }
      end,
      -- to the end of the way out or the step aside, where it asks again; whether that is still in the lane
      go = function()
        local last = task.escape
        if(task.squeeze) then
          task.squeeze.turn = #task.squeeze.turns
          last = task.squeeze.turns[task.squeeze.turn]
        end
        player.position = { x = last.x, y = last.y }
        task:tick{ player = player, machine = GoalMachine:new() }
        T.falsy(task.squeeze or task.escape, "there")
        local x, y = last.x - DX, last.y - DY
        return x > 48.3 and x < 50.9 and y > 28 and y < 33, "(" .. x .. ", " .. y .. ")"
      end,
    }
  end

  T.it("goes on out of a pocket from whose open middle there is no route, once", function()
    local lane = shut_lane()
    lane.stand(50.6, 27.9)
    lane.no_route()
    T.truthy(lane.task.squeeze, "a way out")
    local inside, spot = lane.go()
    T.truthy(inside, "into the lane's open middle: " .. spot)
    lane.no_route()
    T.truthy(lane.task.squeeze, "looks on from there")
    inside, spot = lane.go()
    T.falsy(inside, "still in the lane: " .. spot)
    lane.no_route()
    T.falsy(lane.task.squeeze, "a third way")
    T.truthy(lane.task.wiggle, "tries every way out then")
  end)

  T.it("in the open middle of a pocket steps aside, then goes out of it", function()
    local lane = shut_lane()
    lane.stand(49.9, 30)
    lane.no_route()
    T.truthy(lane.task.escape, "steps aside: it is open round the spot")
    lane.go()
    lane.no_route()
    T.truthy(lane.task.squeeze, "looks for a way out")
    local inside, spot = lane.go()
    T.falsy(inside, "still in the lane: " .. spot)
  end)

  -- seed 4, minute 211 (2026-12-23): the gap between the machines of an
  -- AdvCircuitLine, x 49.7-51.3, y 60.7-65.7. Its middle is open for 3 tiles
  -- and leads nowhere: every way out ended there and the bot never left
  local function circuit_line_gap()
    local s = Lab.reset()
    local DX, DY = -50, -63
    local function put(name, spots)
      for _, p in ipairs(spots) do
        T.truthy(s.create_entity{ name = name, position = { p[1] + DX, p[2] + DY }, force = "player" }, name)
      end
    end
    put("assembling-machine-2", { { 46.5, 59.5 }, { 50.5, 59.5 }, { 54.5, 59.5 }, { 48.5, 63.5 }, { 52.5, 63.5 } })
    put("inserter", { { 48.5, 59.5 }, { 52.5, 59.5 }, { 47.5, 61.5 }, { 49.5, 61.5 }, { 51.5, 61.5 }, { 53.5, 61.5 },
      { 49.5, 65.5 }, { 51.5, 65.5 } })
    put("long-handed-inserter", { { 48.5, 65.5 }, { 52.5, 65.5 } })
    put("small-electric-pole", { { 48.5, 61.5 }, { 52.5, 61.5 }, { 50.5, 65.5 } })
    put("iron-chest", { { 48.5, 67.5 }, { 52.5, 67.5 } })
    return function(x, y)
      local from = { x = x + DX, y = y + DY }
      local character = s.create_entity{ name = "character", position = from, force = "player" }
      local turns = MoveToPointTask.squeeze_out(s, character, from, { x = 52.5 + DX, y = -6.8 + DY })
      character.destroy()
      local last = turns and turns[#turns]
      return last and { x = last.x - DX, y = last.y - DY }
    end
  end

  T.it("finds a way out of a gap, not to the gap's own open middle", function()
    local way_out = circuit_line_gap()
    -- (where it was blocked, where it stood, and open but inside the gap)
    for _, p in ipairs({ { 50.3, 60.9 }, { 50.3, 64.5 }, { 50.4, 61.5 } }) do
      local from = "from (" .. p[1] .. ", " .. p[2] .. ")"
      local last = way_out(p[1], p[2])
      T.truthy(last, "a way out " .. from)
      T.falsy(last.x > 49.7 and last.x < 51.3 and last.y > 60.7 and last.y < 65.7,
        from .. " still in the gap: " .. last.x .. ", " .. last.y)
    end
  end)

  T.it("shut in on all sides, goes to the nearest open spot there is", function()
    local s = Lab.reset()
    for x = 0, 3 do
      for y = 0, 5 do
        if(x == 0 or x == 3 or y == 0 or y == 5) then
          s.create_entity{ name = "iron-chest", position = { x + 0.5, y + 0.5 }, force = "player" }
        end
      end
    end
    local character = s.create_entity{ name = "character", position = { 1.1, 1.1 }, force = "player" }
    local turns = MoveToPointTask.squeeze_out(s, character, { x = 1.1, y = 1.1 }, { x = 2, y = -20 })
    T.truthy(turns, "a way")
    T.near(turns[#turns].x, 1.6, 0.01, "x")
    T.near(turns[#turns].y, 1.6, 0.01, "y")
    T.eq(MoveToPointTask.squeeze_out(s, character, { x = 2, y = 3 }), nil, "open already, nowhere further")
    character.destroy()
  end)

  T.it("looks for no way out where it stands in the open", function()
    local s = Lab.reset()
    local character = s.create_entity{ name = "character", position = { 0.3, 0.3 }, force = "player" }
    T.eq(MoveToPointTask.squeeze_out(s, character, character.position), nil, "nothing to get out of")
    character.destroy()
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
