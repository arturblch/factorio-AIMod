local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- A burner drill and its furnace on iron at tiles 0..1, standing and unfuelled,
-- registered with player 1's resource manager.
local function drill_and_furnace()
  Lab.patch("iron-ore", 0, 0, 1, 1)
  local blueprint = BurnerToFurnaceBlueprint:instantiate()
  for _, building in ipairs(blueprint.buildings) do
    building.entity = Lab.entity(building.type, { building.position.x, building.position.y })
  end
  storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
  return blueprint
end

local function fuel_all(blueprint, count)
  for _, input in ipairs(blueprint.inputs) do
    blueprint:entity(input.building).get_fuel_inventory().insert{ name = "coal", count = count }
  end
end

-- A stack of a stage task with `leaf` on top.
local function stack(leaf)
  local machine = GoalMachine:new()
  machine:pushSingle(StageTask:new{ id = "R03", build = {} })
  machine:pushSingle(leaf)
  return machine
end

T.describe("Preempt: urgent upkeep interrupts the step", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("a burner about to go out is urgent, one with coal is not", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local blueprint = drill_and_furnace()
    T.truthy(Refuel:urgent(player), "no coal")
    fuel_all(blueprint, Refuel.levels.urgent)
    T.falsy(Refuel:urgent(player), "enough for a while")
  end)

  T.it("puts the refuel round over a walk, stops the walk, and not twice", function()
    local player = Fakes.player{ surface = Lab.surface() }
    drill_and_furnace()
    local walk = MoveToPointTask:new{ x = 50, y = 0 }
    walk.path = { { x = 10, y = 0 } }
    local machine = stack(walk)
    player.walking_state = { walking = true, direction = defines.direction.east }
    T.truthy(Preempt.now(player, machine), "interrupted")
    T.truthy(machine.goals.current.upkeep, "an upkeep task on top")
    T.truthy(walk.interrupted, "the walk knows")
    T.eq(walk.path, nil, "the walk forgets its route")
    T.falsy(player.walking_state.walking, "the character stops")
    T.falsy(Preempt.now(player, machine), "no second round above the first")
  end)

  T.it("leaves the order's own task alone: it asks the upkeep rules itself", function()
    local player = Fakes.player{ surface = Lab.surface() }
    drill_and_furnace()
    local machine = GoalMachine:new()
    machine:pushSingle(StageTask:new{ id = "R03", build = {} })
    T.falsy(Preempt.now(player, machine))
  end)

  T.it("is off with its rule", function()
    local player = Fakes.player{ surface = Lab.surface() }
    drill_and_furnace()
    Rules.switch_off(player, { "preempt" })
    T.falsy(Preempt.now(player, stack(MoveToPointTask:new{ x = 50, y = 0 })))
  end)

  T.it("gathers the coal the task below wants besides the round's", function()
    local player = Fakes.player{ surface = Lab.surface() }
    drill_and_furnace()
    local machine = stack(GatherResourceTask:new{ type = "coal", qty = 8 })
    T.truthy(Preempt.now(player, machine))
    local gather
    for _, task in ipairs(Fakes.goals(machine)) do
      if getmetatable(task) == GatherResourceTask and task.upkeep then gather = task end
    end
    -- no coal of ours anywhere: the little round by hand, 5 for each of the two burners
    T.eq(gather and gather.qty, 8 + 10, "the 8 kept and the round's 10")
  end)

  T.it("can interrupt again once the interrupted task is back on top", function()
    local player = Fakes.player{ surface = Lab.surface() }
    drill_and_furnace()
    local leaf = Task:new{}
    local machine = stack(leaf)
    T.truthy(Preempt.now(player, machine))
    local entry = machine.goals
    while entry.current ~= leaf do entry = entry.next end
    machine.goals = entry -- the round done, say
    machine:tick{ player = player }
    T.falsy(leaf.interrupted)
  end)
end)

T.describe("JamTimeout: a stuck step is dropped", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("drops what stands above the stage once the same task stayed on top too long", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local walk = MoveToPointTask:new{ x = 50, y = 0 }
    local machine = stack(walk)
    T.falsy(JamTimeout.tick(player, machine), "starts watching")
    T.falsy(JamTimeout.tick(player, machine), "not long yet")
    machine.jam_since = game.tick - JamTimeout.levels.minutes * 3600
    player.walking_state = { walking = true, direction = defines.direction.east }
    T.truthy(JamTimeout.tick(player, machine), "dropped")
    T.eq(getmetatable(machine.goals.current), StageTask)
    T.falsy(player.walking_state.walking, "the walk stopped")
  end)

  T.it("doesn't count waiting by the order's own task", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local machine = GoalMachine:new()
    machine:pushSingle(StageTask:new{ id = "R03", build = {} })
    JamTimeout.tick(player, machine)
    machine.jam_since = game.tick - JamTimeout.levels.minutes * 3600
    T.falsy(JamTimeout.tick(player, machine))
  end)

  T.it("doesn't give the blueprint up: a later entry of its name is still built", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local build = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("BurnerToFurnace") }
    local machine = stack(build)
    JamTimeout.tick(player, machine)
    machine.jam_since = game.tick - JamTimeout.levels.minutes * 3600
    T.truthy(JamTimeout.tick(player, machine))
    T.falsy(MilestoneGoalTask.given_up(player, "BurnerToFurnace"))
  end)
end)

T.describe("Ore running out", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.ore_depleted = nil
  end)

  T.it("tells a drill with no ore left in its area", function()
    local blueprint = drill_and_furnace()
    T.falsy(RebuildDepleted.depleted(Lab.surface(), blueprint), "ore under it")
    for _, ore in ipairs(Lab.surface().find_entities_filtered{ type = "resource" }) do ore.destroy() end
    T.truthy(RebuildDepleted.depleted(Lab.surface(), blueprint), "none left")
  end)

  T.it("applies once ore ran out and the drills had time to see it", function()
    local player = Fakes.player{ surface = Lab.surface() }
    T.falsy(RebuildDepleted.when(player), "nothing ran out")
    storage.ore_depleted = game.tick
    T.falsy(RebuildDepleted.when(player), "just now")
    storage.ore_depleted = game.tick - RebuildDepleted.levels.settle
    T.truthy(RebuildDepleted.when(player))
  end)

  T.it("moves the blueprint out of ore, and forgets the note when none is", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local blueprint = drill_and_furnace()
    storage.ore_depleted = 0
    T.eq(RebuildDepleted:run{ player = player }, nil, "ore left: nothing to do")
    T.eq(storage.ore_depleted, nil, "note cleared")
    for _, ore in ipairs(Lab.surface().find_entities_filtered{ type = "resource" }) do ore.destroy() end
    storage.ore_depleted = 0
    local tasks = RebuildDepleted:run{ player = player }
    T.eq(getmetatable(tasks and tasks[1]), RebuildBlueprintTask)
    T.eq(tasks[1].blueprint, blueprint)
  end)
end)

T.describe("A stage that takes blueprints down", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("takes every one of that name down before it is through, building none anew", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local blueprint = drill_and_furnace()
    local stage = StageTask:new{ id = "R48", build = {}, remove = { "BurnerToFurnace" }, taken = {} }
    local machine = GoalMachine:new()
    T.falsy(stage:through{ player = player }, "it still stands")
    stage:tick{ player = player, machine = machine }
    local task = machine.goals.current
    T.eq(getmetatable(task), RebuildBlueprintTask)
    T.eq(task.blueprint, blueprint)
    T.truthy(task.for_good)
    task:tick{ player = player, machine = machine }
    T.truthy(task:achieved{}, "nothing left to do")
    T.truthy(stage:through{ player = player }, "gone")
  end)

  -- the bot asked for a route to a drill it couldn't get to for the rest of a run (2026-12-10)
  T.it("leaves a blueprint it can't get to for a while", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local blueprint = drill_and_furnace()
    player.can_reach_entity = function() return false end
    local stage = StageTask:new{ id = "R48", build = {}, remove = { "BurnerToFurnace" }, taken = {} }
    local machine = GoalMachine:new()
    local task = RebuildBlueprintTask:new{ blueprint = blueprint, for_good = true }
    for _ = 1, #blueprint.buildings do
      task:tick{ player = player, machine = machine }
      local walk = machine.goals.current
      T.eq(getmetatable(walk), MoveToPointTask, "walks to the next building")
      Unreachable.mark(walk.entity) -- as MoveToPointTask does when it gives up
      machine.goals = nil
    end
    task:tick{ player = player, machine = machine }
    T.truthy(task:achieved{}, "gives up")
    T.truthy(blueprint:entity(1), "still standing")
    T.eq(stage:to_remove(player), nil, "the stage goes on without it")
    T.truthy(stage:through{ player = player })
    storage.ore_depleted = 0
    for _, ore in ipairs(Lab.surface().find_entities_filtered{ type = "resource" }) do ore.destroy() end
    T.eq(RebuildDepleted:run{ player = player }, nil, "not asked for again at once")
    T.truthy(storage.ore_depleted, "the note stays for later")
  end)

  T.it("walks to one to go for good whatever an earlier walk gave up on", function()
    local blueprint = drill_and_furnace()
    local player = Fakes.player{ surface = Lab.surface() }
    player.can_reach_entity = function() return false end
    for i in ipairs(blueprint.buildings) do Unreachable.mark(blueprint:entity(i)) end
    for k in pairs(storage.unreachable) do storage.unreachable[k] = game.tick - 700 end
    local machine = GoalMachine:new()
    local task = RebuildBlueprintTask:new{ blueprint = blueprint, for_good = true }
    task:tick{ player = player, machine = machine }
    T.eq(getmetatable(machine.goals and machine.goals.current), MoveToPointTask, "its ground is wanted now")
    task = RebuildBlueprintTask:new{ blueprint = blueprint }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task:achieved{}, "one out of ore can wait")
  end)
end)

T.describe("A stage's result, checked once it is through", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.ore_depleted = nil
  end)

  T.it("tells what is short and has ore that ran out looked for", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local stage = StageTask:new{ id = "R01", build = {}, before = { "BurnerToFurnace" } }
    local lacking = stage:check(player)
    T.truthy(#lacking > 0, "nothing stands")
    T.truthy(storage.ore_depleted, "rebuild_depleted asked to look")
  end)

  T.it("is whole once the buildings stand", function()
    local player = Fakes.player{ surface = Lab.surface() }
    drill_and_furnace()
    local stage = StageTask:new{ id = "R01", build = {}, before = { "BurnerToFurnace" } }
    T.same(stage:check(player), {})
    T.eq(storage.ore_depleted, nil)
  end)

  T.it("leaves out what was given up on", function()
    local player = Fakes.player{ surface = Lab.surface() }
    storage.failed_goals = { [1] = { "BurnerToFurnace" } }
    local stage = StageTask:new{ id = "R01", build = {}, before = { "BurnerToFurnace" } }
    T.same(stage:check(player), {})
  end)

  T.it("is checked when the stage is through, once", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local stage = StageTask:new{ id = "R01", build = { "BurnerToFurnace" }, taken = { true }, before = {} }
    T.truthy(stage:achieved{ player = player })
    T.truthy(stage.checked)
  end)
end)
