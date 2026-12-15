local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- A burner drill and its furnace on iron at tiles 0..1, standing, each with
-- `coal`, registered with player 1's resource manager.
local function drill_and_furnace(coal)
  Lab.patch("iron-ore", 0, 0, 1, 1)
  local blueprint = BurnerToFurnaceBlueprint:instantiate()
  for _, building in ipairs(blueprint.buildings) do
    building.entity = Lab.entity(building.type, { building.position.x, building.position.y })
  end
  for _, input in ipairs(blueprint.inputs) do
    blueprint:entity(input.building).get_fuel_inventory().insert{ name = "coal", count = coal }
  end
  storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
  return blueprint
end

-- A stack of a stage task with `leaf` on top.
local function stack(leaf)
  local machine = GoalMachine:new()
  machine:pushSingle(StageTask:new{ id = "R03", build = {} })
  machine:pushSingle(leaf)
  return machine
end

local function packs(count)
  return { { recipe = "automation-science-pack", count = count, prerequisite = false } }
end

T.describe("CraftWait: the upkeep while the character waits for crafting", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("counts the queue in seconds, a belt craft making two", function()
    T.near(CraftWait.queue_seconds(Fakes.player{ crafting_queue = packs(4) }), 20, 1e-6)
    local belts = { { recipe = "transport-belt", count = 10, prerequisite = false } }
    T.near(CraftWait.queue_seconds(Fakes.player{ crafting_queue = belts }), 2.5, 1e-6)
    T.eq(CraftWait.queue_seconds(Fakes.player{}), 0)
  end)

  T.it("refuels a burner that is not low yet while red packs are crafted", function()
    local player = Fakes.player{ surface = Lab.surface(), crafting_queue = packs(10), items = { coal = 100 } }
    drill_and_furnace(Refuel.levels.low + 1)
    T.eq(Refuel:run{ player = player }, nil, "not due by the usual level")
    local craft = CraftRecipeTask:new{ recipe = "automation-science-pack", qty = 10 }
    craft.started = true
    local machine = stack(craft)
    T.truthy(CraftWait.now(player, machine), "upkeep put on top")
    T.truthy(machine.goals.current.upkeep)
    T.truthy(craft.interrupted)
    T.falsy(CraftWait.now(player, machine), "not twice")
  end)

  T.it("works on a game's stack, the order's MilestoneGoalTask at the bottom", function()
    local player = Fakes.player{ surface = Lab.surface(), crafting_queue = packs(10), items = { coal = 100 } }
    drill_and_furnace(Refuel.levels.low + 1)
    local machine = GoalMachine:new()
    machine:pushSingle(MilestoneGoalTask:new{ order = "replay", milestone = "automation" })
    machine:pushSingle(StageTask:new{ id = "R10", build = {} })
    local craft = CraftRecipeTask:new{ recipe = "automation-science-pack", qty = 10 }
    craft.started = true
    machine:pushSingle(craft)
    T.falsy(Preempt.blocked(machine), "MilestoneGoalTask.upkeep is a function, not a mark")
    T.truthy(CraftWait.now(player, machine))
  end)

  T.it("leaves a short queue, a background craft and a task that isn't waiting alone", function()
    drill_and_furnace(Refuel.levels.low + 1)
    local short = Fakes.player{ surface = Lab.surface(),
      crafting_queue = { { recipe = "iron-gear-wheel", count = 2, prerequisite = false } } }
    local craft = CraftRecipeTask:new{ recipe = "iron-gear-wheel", qty = 2 }
    craft.started = true
    T.falsy(CraftWait.now(short, stack(craft)), "a second of crafting")
    local player = Fakes.player{ surface = Lab.surface(), crafting_queue = packs(10), items = { coal = 100 } }
    local background = CraftRecipeTask:new{ recipe = "automation-science-pack", qty = 10, background = true }
    background.started = true
    T.falsy(CraftWait.now(player, stack(background)), "in the background")
    T.falsy(CraftWait.now(player, stack(MoveToPointTask:new{ x = 50, y = 0 })), "walking")
  end)

  T.it("covers a placing task waiting by its spot", function()
    local player = Fakes.player{ surface = Lab.surface(), crafting_queue = packs(10), items = { coal = 100 } }
    drill_and_furnace(Refuel.levels.low + 1)
    local place = PlaceBuildingTask:new{ type = "lab", position = { x = 20.5, y = 0.5 } }
    T.falsy(CraftWait.now(player, stack(place)), "hasn't waited yet")
    place.waits_for_craft = true
    T.truthy(CraftWait.now(player, stack(place)))
  end)

  T.it("is off with its rule", function()
    local player = Fakes.player{ surface = Lab.surface(), crafting_queue = packs(10), items = { coal = 100 } }
    drill_and_furnace(Refuel.levels.low + 1)
    Rules.switch_off(player, { "craft_wait" })
    local craft = CraftRecipeTask:new{ recipe = "automation-science-pack", qty = 10 }
    craft.started = true
    T.falsy(CraftWait.now(player, stack(craft)))
  end)
end)

T.describe("Placing from further away", function()
  T.it("reaches the character's build distance less a tile", function()
    T.eq(PlaceBuildingTask.reach(Fakes.player{}), 9, "a fake: the character's 10")
    local player = Fakes.player{}
    player.build_distance = 4294967295
    T.eq(PlaceBuildingTask.reach(player), 9, "not a character")
  end)

  T.it("places without walking 8 tiles away", function()
    Lab.reset()
    local player = Fakes.player{ surface = Lab.surface(), items = { ["wooden-chest"] = 1 } }
    local place = PlaceBuildingTask:new{ type = "wooden-chest", position = { x = 8.5, y = 0.5 } }
    local machine = stack(place)
    place:tick{ player = player, machine = machine }
    T.truthy(place.placed, "placed from where it stands")
  end)

  T.it("walks to a spot out of reach and stops once it is near", function()
    Lab.reset()
    local player = Fakes.player{ surface = Lab.surface(), items = { ["wooden-chest"] = 1 } }
    local place = PlaceBuildingTask:new{ type = "wooden-chest", position = { x = 30.5, y = 0.5 } }
    local machine = stack(place)
    place:tick{ player = player, machine = machine }
    local walk = machine.goals.current
    T.eq(getmetatable(walk), MoveToPointTask)
    T.truthy(walk.near, "stops near the spot")
    T.falsy(walk:achieved{ player = player }, "still far")
    player.position = { x = 25, y = 0 }
    T.truthy(walk:achieved{ player = player }, "within reach of the next ones too")
  end)

  T.it("orders a blueprint's buildings nearest first", function()
    local tasks = {}
    for _, x in ipairs({ 20, 0, 30, 10 }) do tasks[#tasks + 1] = { position = { x = x, y = 0 } } end
    local order = {}
    for _, task in ipairs(BuildBlueprintTask.nearest_first(tasks, { x = 12, y = 0 })) do
      order[#order + 1] = task.position.x
    end
    T.same(order, { 10, 0, 20, 30 })
  end)
end)
