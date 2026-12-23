local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

T.describe("StageTask", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.failed_goals = nil
  end)

  local function stage(build, taken)
    return StageTask:new{ id = "R03", build = build, taken = taken, result = {} }
  end

  T.it("a research stage is done once its technologies are researched", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local task = StageTask:new{ id = "R25", build = {}, research = { "automation" }, result = {} }
    T.falsy(task:achieved{ player = player }, "automation is not researched")
    local tech = game.forces.player.technologies["automation"]
    local saved = tech.researched
    tech.researched = true
    local done = task:achieved{ player = player }
    tech.researched = saved
    T.truthy(done, "researched")
  end)

  T.it("is done once every blueprint of its stage is started", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local task = stage({ "BurnerToFurnace", "CoalRing4" }, { true })
    T.falsy(task:achieved{ player = player }, "one left")
    task.taken[2] = true
    T.truthy(task:achieved{ player = player }, "all started")
  end)

  T.it("passes over a blueprint given up on, and is done with no blueprints", function()
    local player = Fakes.player{ surface = Lab.surface() }
    storage.failed_goals = { [1] = { "CoalRing4" } }
    T.truthy(stage({ "CoalRing4" }):achieved{ player = player }, "given up")
    T.truthy(stage({}):achieved{ player = player }, "nothing to build")
  end)

  T.it("starts the blueprint of its stage that can be built, and no other", function()
    Lab.patch("iron-ore", 10, 10, 11, 11)
    local player = Fakes.player{ surface = Lab.surface(), items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local machine = GoalMachine:new()
    local task = stage({ "BurnerToFurnace" })
    task:tick{ player = player, machine = machine }
    T.eq(getmetatable(machine.goals.current), BuildBlueprintTask, "builds")
    T.eq(machine.goals.current.blueprint, BurnerToFurnaceBlueprint, "the stage's blueprint")
    T.truthy(task.taken[1], "started")
  end)
end)

T.describe("Condition", function()
  T.before_each(function()
    Lab.reset()
  end)

  T.it("holds when empty, and says what is missing", function()
    local player = Fakes.player{ surface = Lab.surface(), items = { ["iron-plate"] = 5 } }
    T.truthy(Condition.holds(player, nil), "none")
    T.truthy(Condition.holds(player, {}), "empty")
    T.truthy(Condition.holds(player, { items = { ["iron-plate"] = 5 } }), "items")
    T.same(Condition.missing(player, { items = { ["iron-plate"] = 8 }, stages = { "R17" }, labs = 1 }, {}),
      { "labs 0/1", "iron-plate 5/8", "stage R17" })
    T.truthy(Condition.holds(player, { stages = { "R17" } }, { R17 = true }), "stage through")
  end)

  T.it("asks what has been made so far", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local statistics = game.forces.player.get_item_production_statistics(Lab.surface())
    statistics.set_input_count("engine-unit", 0)
    T.same(Condition.missing(player, { made = { ["engine-unit"] = 1 } }), { "made engine-unit 0/1" })
    statistics.set_input_count("engine-unit", 1)
    T.truthy(Condition.holds(player, { made = { ["engine-unit"] = 1 } }), "one made")
    statistics.set_input_count("engine-unit", 0)
  end)

  T.it("is known for every key the orders use", function()
    for _, section in ipairs(MilestoneGoalTask.ORDERS.base) do
      for _, stage in ipairs(section.stages) do
        for key in pairs(stage.needs or {}) do
          T.truthy(Condition.knows(key), (stage.id or "own") .. ": " .. key)
        end
      end
    end
  end)
end)

T.describe("Estimate", function()
  T.it("works out hand-crafting from the recipes, intermediates included", function()
    local force = game.forces.player
    -- a red pack: 5 s, and its gear 0.5 s
    T.near(Estimate.craft(force, "automation-science-pack", 12), 66, 0.01)
  end)

  T.it("works out research from its units, shared between labs", function()
    local force = game.forces.player
    local one = Estimate.research(force, { "automation" }, 1)
    T.eq(one, 100, "10 units of 10 s")
    T.eq(Estimate.research(force, { "automation" }, 2), 50)
    T.eq(Estimate.research(force, { "steam-power" }, 1), 0, "a trigger has no units")
  end)

  T.it("tells a stage's expected end when it starts", function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    local player = Fakes.player{ surface = Lab.surface() }
    local task = StageTask:new{ id = "R01", build = { "BurnerToFurnace" } }
    task:tick{ player = player, machine = GoalMachine:new() }
    T.truthy(task.expected_end > task.started, "after its start")
  end)
end)

T.describe("Stage needs", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("a stage waits for its needs", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local stage = StageTask:new{ id = "R25", build = {}, conditions = { labs = 1 } }
    T.falsy(stage:ready(player, {}), "no lab")
    Lab.entity("lab", { 3, 3 })
    T.truthy(stage:ready(player, {}), "a lab stands")
    -- what the stack wants is asked of every task on it, MakeRoomTask does
    local machine = GoalMachine:new()
    machine:pushSingle(stage)
    T.same(machine:needs{ player = player, machine = machine }, {})
  end)
end)

T.describe("A stage that fills", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.fill_full = nil
    storage.failed_goals = nil
  end)

  T.it("builds its blueprints in turn, a power row first, until one finds no place", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local stage = StageTask:new{ id = "R44", build = {}, fill = { "IronDrills", "IronFurnaces" }, taken = {},
      optional_from = 1 }
    local function next_entry()
      stage:extend(player)
      stage.taken[#stage.build] = true
      return stage.build[#stage.build]
    end
    T.eq(next_entry(), "SteamPowerRow8", "no engines stand")
    for i = 1, 4 do Lab.entity("steam-engine", { 10 * i, 20 }) end
    T.eq(next_entry(), "IronDrills")
    T.eq(next_entry(), "IronFurnaces")
    T.eq(next_entry(), "IronDrills")
    T.falsy(stage:through{ player = player }, "more to come")
    BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("IronDrills"), optional = true }:fail(player, "no place")
    T.falsy(MilestoneGoalTask.given_up(player, "IronDrills"), "no failure")
    stage:extend(player)
    T.eq(#stage.build, 4, "nothing added")
    T.truthy(stage:through{ player = player }, "through")
  end)

  T.it("asks for a power row anew, whatever an earlier stage found no place for", function()
    local player = Fakes.player{ surface = Lab.surface() }
    storage.fill_full = { { [StageTask.POWER_ROW] = true, IronDrills = true } }
    local function stage_of(fill)
      return StageTask:new{ id = "R49", build = {}, fill = { fill }, taken = {}, optional_from = 1 }
    end
    local stage = stage_of("CopperDrills")
    stage:extend(player)
    T.eq(stage.build[1], StageTask.POWER_ROW, "the row again")
    stage = stage_of("IronDrills")
    stage:extend(player)
    T.eq(#stage.build, 0, "ore that ran out stays full")
  end)
end)

T.describe("MilestoneGoalTask with stages", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("pushes one stage task at a time, the next once it is through", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local machine = GoalMachine:new()
    local task = MilestoneGoalTask:new{ order = "base", milestone = "automation" }
    task:tick{ player = player, machine = machine }
    local first = machine.goals.current
    T.eq(getmetatable(first), StageTask, "a stage task")
    T.eq(first.id, "R01", "the first stage")
    machine.goals = machine.goals.next -- through
    task:tick{ player = player, machine = machine }
    T.eq(machine.goals.current.id, "R03", "then the next")
  end)

  T.it("gives each stage the buildings that stand once it is done", function()
    local stages = MilestoneGoalTask.stages("base", "automation")
    local names = {}
    for i = 1, 1 do for _, name in ipairs(stages[i].build) do names[#names + 1] = name end end
    local counts = Milestone.counts(names)
    T.same({ counts.iron, counts.furnaces }, { 16, 16 }, "iron 16 after R01")
  end)
end)

T.describe("MilestoneGoalTask with nothing to do", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("rests, and looks at the research only now and then", function()
    local work, upkeep = MilestoneGoalTask.work, MilestoneGoalTask.upkeep
    local calls = { work = 0, upkeep = 0 }
    MilestoneGoalTask.work = function() calls.work = calls.work + 1 end
    MilestoneGoalTask.upkeep = function() calls.upkeep = calls.upkeep + 1 end
    MilestoneGoalTask.ORDERS.timed = { { milestone = "automation", research = {}, stages = {} } }
    local ok, err = pcall(function()
      local player = Fakes.player{ surface = Lab.surface() }
      local task = MilestoneGoalTask:new{ order = "timed", milestone = "automation" }
      local args = { player = player, machine = GoalMachine:new() }
      task:tick(args)
      task:tick(args)
      T.same({ calls.work, calls.upkeep }, { 1, 0 }, "resting after the first look")
      task.rest_until = nil
      task:tick(args)
      T.same({ calls.work, calls.upkeep }, { 1, 1 }, "the upkeep alone, the research not due yet")
    end)
    MilestoneGoalTask.work, MilestoneGoalTask.upkeep = work, upkeep
    MilestoneGoalTask.ORDERS.timed = nil
    if not ok then error(err, 0) end
  end)
end)

T.describe("A stage whose copies wait for the first to work", function()
  local statistics
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.failed_goals = nil
    statistics = game.forces.player.get_item_production_statistics(Lab.surface())
    statistics.set_input_count("engine-unit", 0)
  end)

  T.it("sets itself aside after its first blueprint and goes on once that has made something", function()
    local proof = { ["engine-unit"] = 1 }
    MilestoneGoalTask.ORDERS.proven = { { milestone = "automation", research = {}, stages = {
      { id = "A", build = { "BurnerToFurnace", "CoalRing4" }, proof = proof },
      { id = "B", build = { "StoneToChest" } },
    } } }
    local ok, err = pcall(function()
      local player, machine = Fakes.player{ surface = Lab.surface() }, GoalMachine:new()
      local task = MilestoneGoalTask:new{ order = "proven", milestone = "automation" }
      task:tick{ player = player, machine = machine }
      local first = machine.goals.current
      T.eq(first.id, "A")
      T.same(first.proof, proof, "handed on by the order")
      T.falsy(first:unproven(player), "nothing built: the first copy waits for nothing")
      first.taken = { true }
      first:tick{ player = player, machine = machine }
      T.truthy(first.yielded and first:achieved{ player = player }, "off the stack")
      machine.goals = machine.goals.next
      task:tick{ player = player, machine = machine }
      T.eq(machine.goals.current.id, "B", "the next stage meanwhile")
      machine.goals = machine.goals.next -- B through
      T.eq(MilestoneGoalTask.pick(player, MilestoneGoalTask.stages("proven"), { A = "suspended", B = "done" }, {}), nil, "still nothing made")
      statistics.set_input_count("engine-unit", 1)
      task:tick{ player = player, machine = machine }
      T.eq(machine.goals.current, first, "the same task, once an engine is made")
      T.falsy(first:unproven(player))
    end)
    MilestoneGoalTask.ORDERS.proven = nil
    statistics.set_input_count("engine-unit", 0)
    if not ok then error(err, 0) end
  end)

  T.it("leaves the packs its later stages make to them meanwhile", function()
    MilestoneGoalTask.ORDERS.proven = { { milestone = "automation", research = {}, stages = {
      { id = "A", build = { "BurnerToFurnace", "CoalRing4" }, proof = { ["engine-unit"] = 1 } },
      { id = "B", build = { "RedScience" }, needs = { stages = { "A" } } },
    } } }
    local work, ahead = MilestoneGoalTask.work, nil
    MilestoneGoalTask.work = function(_, _, _, _, names) ahead = names; return {} end
    local ok, err = pcall(function()
      local player = Fakes.player{ surface = Lab.surface() }
      local task = MilestoneGoalTask:new{ order = "proven", milestone = "automation" }
      local keys = {}
      for i, stage in ipairs(MilestoneGoalTask.stages("proven", "automation")) do keys[i] = stage.key end
      task.state = { [keys[1]] = "suspended" }
      task:meanwhile(player, "automation")
      T.same(ahead, { "BurnerToFurnace", "CoalRing4", "RedScience" }, "seen by the look-ahead for packs")
      task.state, task.supply_at = { [keys[1]] = "done" }, nil
      task:meanwhile(player, "automation")
      T.eq(ahead, nil, "nothing waits for its first copy: packs by hand as before")
    end)
    MilestoneGoalTask.work = work
    MilestoneGoalTask.ORDERS.proven = nil
    if not ok then error(err, 0) end
  end)

  T.it("has nothing to wait for with its last copy started", function()
    local stage = StageTask:new{ id = "A", build = { "BurnerToFurnace", "CoalRing4" }, taken = { true, true }, proof = { ["engine-unit"] = 1 } }
    T.falsy(stage:unproven(Fakes.player{ surface = Lab.surface() }))
  end)
end)

T.describe("A stage with a start time", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.failed_goals = nil
  end)

  -- `at` minutes of the second stage of an order of two
  local function run(at, test)
    MilestoneGoalTask.ORDERS.timed = { { milestone = "automation", research = {}, stages = {
      { id = "A", build = { "BurnerToFurnace", "CoalRing4" } },
      { id = "B", at = at, build = { "StoneToChest" } },
    } } }
    local ok, err = pcall(test, Fakes.player{ surface = Lab.surface() }, GoalMachine:new(),
      MilestoneGoalTask:new{ order = "timed", milestone = "automation" })
    MilestoneGoalTask.ORDERS.timed = nil
    if not ok then error(err, 0) end
  end

  T.it("sets the running stage aside once due, and goes on with it afterwards", function()
    run(0, function(player, machine, task)
      -- A is running already, one of its blueprints started
      local first = StageTask:new{ id = "A", build = { "BurnerToFurnace", "CoalRing4" }, taken = { true },
        yields_to = { { id = "B", at = 0 } } }
      task.state, task.tasks = { A = "running" }, { A = first }
      machine:pushSingle(first)
      first:tick{ player = player, machine = machine }
      T.truthy(first:achieved{ player = player }, "off the stack")
      T.falsy(first.checked, "not through: nothing to check")
      machine.goals = machine.goals.next
      task:tick{ player = player, machine = machine }
      T.eq(machine.goals.current.id, "B", "the timed stage")
      T.eq(task.state.A, "suspended")
      T.same(machine.goals.current.before, { "StoneToChest" }, "A hasn't run through: not expected to stand")
      machine.goals = machine.goals.next -- B through
      task:tick{ player = player, machine = machine }
      T.eq(machine.goals.current, first, "the same task")
      T.same(first.taken, { true }, "what it had started")
      T.falsy(first.yielded or first.finished, "to be worked on")
      T.same(first.yields_to, {}, "nothing left to be set aside for")
    end)
  end)

  T.it("resumes a timed stage set aside before an earlier one without a time", function()
    local stages = { { key = "A" }, { key = "B", at = 0 }, { key = "C", at = 0 } }
    local state = { A = "suspended", B = "suspended", C = "done" }
    T.eq(MilestoneGoalTask.pick(Fakes.player{ surface = Lab.surface() }, stages, state, {}), 2)
  end)

  T.it("keeps its place in the order until then", function()
    run(1000000, function(player, machine, task)
      task:tick{ player = player, machine = machine }
      T.eq(machine.goals.current.id, "A")
      T.eq(machine.goals.current:due(player), nil, "not yet")
    end)
  end)
end)
