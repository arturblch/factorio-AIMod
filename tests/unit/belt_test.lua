local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

local function chest(x, y)
  return Lab.entity("wooden-chest", { x + 0.5, y + 0.5 })
end

-- Every belt faces the next one, the first is `start`, the last `goal`.
local function joined(path, start, goal)
  local function tile(step) return { math.floor(step.position.x), math.floor(step.position.y) } end
  local ok = path ~= nil and #path > 0
  if not ok then return false end
  local first, last = tile(path[1]), tile(path[#path])
  ok = first[1] == start.x and first[2] == start.y and last[1] == goal.x and last[2] == goal.y
  local step_of = {
    [defines.direction.north] = { 0, -1 }, [defines.direction.east] = { 1, 0 },
    [defines.direction.south] = { 0, 1 }, [defines.direction.west] = { -1, 0 },
  }
  for i = 1, #path - 1 do
    local a, b = tile(path[i]), tile(path[i + 1])
    local d = step_of[path[i].direction]
    ok = ok and a[1] + d[1] == b[1] and a[2] + d[2] == b[2]
  end
  return ok
end

T.describe("BeltPath", function()
  T.before_each(function()
    Lab.reset()
  end)

  T.it("goes straight where nothing is in the way", function()
    local path = BeltPath.find(Lab.surface(), { x = 0, y = 0 }, { x = 5, y = 0 })
    T.eq(#path, 6, "six tiles, both ends included")
    T.truthy(joined(path, { x = 0, y = 0 }, { x = 5, y = 0 }))
    T.eq(path[1].direction, defines.direction.east)
  end)

  T.it("is one belt when the ends are one tile", function()
    local path = BeltPath.find(Lab.surface(), { x = 3, y = 3 }, { x = 3, y = 3 })
    T.eq(#path, 1)
  end)

  T.it("goes round a wall of buildings", function()
    for y = -3, 3 do chest(2, y) end
    local path = BeltPath.find(Lab.surface(), { x = 0, y = 0 }, { x = 5, y = 0 })
    T.truthy(joined(path, { x = 0, y = 0 }, { x = 5, y = 0 }), "joined")
    T.truthy(#path > 6, "longer than the straight line")
    for _, step in ipairs(path) do
      T.falsy(step.position.x == 2.5 and step.position.y >= -2.5 and step.position.y <= 3.5, "not on the wall")
    end
  end)

  T.it("gives up when the goal is walled in", function()
    for _, d in ipairs({ { 4, 0 }, { 6, 0 }, { 5, -1 }, { 5, 1 } }) do chest(d[1], d[2]) end
    T.eq(BeltPath.find(Lab.surface(), { x = 0, y = 0 }, { x = 5, y = 0 }), nil)
  end)

  T.it("has no belt on a tile that is taken", function()
    chest(5, 0)
    T.eq(BeltPath.find(Lab.surface(), { x = 0, y = 0 }, { x = 5, y = 0 }), nil, "the goal itself")
  end)

  T.it("takes the tiles where a drill drops and an inserter picks from", function()
    local surface = Lab.surface()
    local drill = surface.create_entity{ name = "electric-mining-drill", position = { 1.5, 1.5 }, direction = defines.direction.east, force = "player" }
    local inserter = surface.create_entity{ name = "inserter", position = { 9.5, 1.5 }, direction = defines.direction.east, force = "player" }
    local start, goal = BeltPath.ends(drill, inserter)
    T.same({ start.x, start.y }, { math.floor(drill.drop_position.x), math.floor(drill.drop_position.y) })
    T.same({ goal.x, goal.y }, { math.floor(inserter.pickup_position.x), math.floor(inserter.pickup_position.y) })
  end)

  T.it("says why an entity can't be an end", function()
    local source, target = chest(0, 0), chest(5, 0)
    local start, reason = BeltPath.ends(source, target)
    T.eq(start, nil)
    T.truthy(reason:find("drops nowhere"), reason)
  end)
end)

T.describe("LayBeltTask", function()
  local function path(n)
    local result = {}
    for i = 0, n - 1 do
      result[#result + 1] = { position = { x = i + 0.5, y = 0.5 }, direction = defines.direction.east }
    end
    return result
  end

  local function belt(i, direction)
    return Lab.surface().create_entity{ name = "transport-belt", position = { i + 0.5, 0.5 }, direction = direction or defines.direction.east, force = "player" }
  end

  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("is done once every tile holds a belt facing the way", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local task = LayBeltTask:new{ path = path(3) }
    T.falsy(task:achieved{ player = player }, "none yet")
    belt(0); belt(1)
    T.falsy(task:achieved{ player = player }, "one left")
    belt(2)
    T.truthy(task:achieved{ player = player }, "all stand")
  end)

  T.it("turns a belt that faces the wrong way", function()
    local player = Fakes.player{ surface = Lab.surface() }
    belt(0, defines.direction.north)
    local task = LayBeltTask:new{ path = path(1) }
    T.truthy(task:achieved{ player = player }, "turned, so done")
    T.eq(Lab.surface().find_entities_filtered{ name = "transport-belt" }[1].direction, defines.direction.east)
  end)

  T.it("gets belts first, then builds the first tile without one", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local machine = GoalMachine:new()
    local task = LayBeltTask:new{ path = path(3) }
    task:tick{ player = player, machine = machine }
    T.eq(getmetatable(machine.goals.current), GatherResourceTask, "no belts in hand")
    T.eq(machine.goals.current.type, "transport-belt")

    player = Fakes.player{ surface = Lab.surface(), items = { ["transport-belt"] = 5 } }
    machine = GoalMachine:new()
    belt(0)
    task:tick{ player = player, machine = machine }
    local build = machine.goals.current
    T.eq(getmetatable(build), BuildBuildingTask)
    T.same({ build.type, build.position.x, build.direction }, { "transport-belt", 1.5, defines.direction.east })
    T.eq(task:needs{ player = player }["transport-belt"], 2, "two tiles left")
  end)

  T.it("gives up on a tile that stays without a belt", function()
    local player = Fakes.player{ surface = Lab.surface(), items = { ["transport-belt"] = 5 } }
    local task = LayBeltTask:new{ path = path(1) }
    for _ = 1, 4 do task:tick{ player = player, machine = GoalMachine:new() } end
    T.truthy(task.failed, "after a few tries")
    T.truthy(task:achieved{ player = player })
  end)

  T.it("connects a drill and an inserter, or says why not", function()
    local surface = Lab.surface()
    local drill = surface.create_entity{ name = "electric-mining-drill", position = { 1.5, 1.5 }, direction = defines.direction.east, force = "player" }
    local inserter = surface.create_entity{ name = "inserter", position = { 9.5, 1.5 }, direction = defines.direction.east, force = "player" }
    local task = LayBeltTask.connect(drill, inserter)
    T.eq(getmetatable(task), LayBeltTask)
    T.truthy(#task.path >= 1)
    local none, reason = LayBeltTask.connect(chest(20, 20), inserter)
    T.eq(none, nil)
    T.truthy(reason, "a reason")
  end)
end)

T.describe("IronSmelterEarly blueprint", function()
  local blueprint = function() return BlueprintLibrary.get("IronSmelterEarly") end

  T.it("is read as a powered mine: ore on a belt to six furnaces, the plates into six chests", function()
    T.truthy(blueprint(), "in the library")
    T.eq(blueprint().resource, "iron-ore")
    T.truthy(blueprint().powered, "runs on our power")
    local outputs, inputs = {}, {}
    for _, output in ipairs(blueprint().outputs) do outputs[#outputs + 1] = output.type .. "/" .. output.slot end
    for _, input in ipairs(blueprint().inputs) do inputs[#inputs + 1] = input.type .. "/" .. input.slot end
    T.eq(#outputs, 6, "a chest a furnace")
    T.eq(#inputs, 6, "the furnaces' fuel is the bot's")
  end)

  T.it("makes what its one drill feeds, not what six furnaces could: a part load is not an error", function()
    local made = blueprint():productionRate("iron-plate")
    T.near(made, 0.5, 1e-6, "an electric drill mines 0.5 ore a second")
    T.truthy(made < 6 * 0.3125, "the furnaces could smelt more")
  end)
end)

T.describe("ConnectPowerTask and the wire_poles rule", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.power_failed = nil
    storage.wire_poles_check = nil
  end)

  local function pole(x, y)
    return Lab.surface().create_entity{ name = "small-electric-pole", position = { x, y }, force = "player" }
  end

  T.it("routes poles that each reach the one before, and the last the goal", function()
    local from, to = { x = 0.5, y = 0.5 }, { x = 30.5, y = 20.5 }
    local path = LayPolesTask.route(Lab.surface(), from, to, "player")
    T.truthy(path and #path >= 4 and #path <= 7, "a few poles")
    local last = from
    for _, p in ipairs(path) do
      T.truthy(util.distance(p.position, last) <= 7, "within reach")
      last = p.position
    end
    T.truthy(util.distance(last, to) <= 7, "the last reaches the goal")
  end)

  T.it("has nothing to do when the poles share a network", function()
    local player = Fakes.player{ surface = Lab.surface() }
    pole(0.5, 0.5); pole(5.5, 0.5)
    T.eq(ConnectPowerTask.pair(Lab.surface(), "player"), nil)
    T.truthy(ConnectPowerTask:new{}:achieved{ player = player })
  end)

  T.it("finds the nearest two poles on different networks", function()
    pole(0.5, 0.5); local near = pole(20.5, 0.5); pole(-30.5, 0.5)
    local a, b = ConnectPowerTask.pair(Lab.surface(), "player")
    T.truthy(a and b)
    T.eq(math.abs(a.position.x - b.position.x), 20, "the 0 and 20 poles, not the one at -30")
    T.truthy(near.valid)
  end)

  T.it("lays poles between them, and gives up on a pair it can't join", function()
    local player = Fakes.player{ surface = Lab.surface() }
    pole(0.5, 0.5); pole(30.5, 0.5)
    local task = ConnectPowerTask:new{}
    T.falsy(task:achieved{ player = player }, "two networks")
    local machine = GoalMachine:new()
    task:tick{ player = player, machine = machine }
    T.eq(getmetatable(machine.goals.current), LayPolesTask)
    -- the same pair still apart after the poles were "laid": given up on
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.failed)
    T.eq(ConnectPowerTask.pair(Lab.surface(), "player"), nil, "not tried again")
  end)

  T.it("is asked by the rule, which hands the task out", function()
    local player = Fakes.player{ surface = Lab.surface() }
    pole(0.5, 0.5); pole(30.5, 0.5)
    local tasks = WirePoles:run{ player = player }
    T.eq(getmetatable(tasks[1]), ConnectPowerTask)
    T.eq(Rules.get("wire_poles"), WirePoles)
  end)

  T.it("sees a new network the tick its pole stands, whatever the tick", function()
    local player = Fakes.player{ surface = Lab.surface() }
    pole(0.5, 0.5)
    T.falsy(WirePoles.when(player), "one network")
    pole(30.5, 0.5)
    T.truthy(WirePoles.when(player), "a second one, seen at once: the number of poles changed")
  end)
end)
