local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

local function chest(x, y)
  return Lab.entity("wooden-chest", { x + 0.5, y + 0.5 })
end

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
