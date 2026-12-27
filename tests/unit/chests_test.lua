local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'
local Held = require 'tests/held'

-- What the bot carries between chests, and into the labs (rules stock_chests, carry_packs).
T.describe("Chests", function()
  local player, manager

  T.before_each(function()
    Lab.reset()
    manager = ResourceManager:new()
    storage.resource_managers = { [1] = manager }
    storage.chests_look, storage.packs_look, storage.chests_round = nil, nil, nil
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
  end)

  local function stand(name, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
        position = { x + building.position.x, y + building.position.y }, direction = building.direction }
      T.truthy(building.entity, name .. ": " .. building.type)
    end
    manager:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return blueprint
  end
  local function chest_of(blueprint, list)
    for _, entry in ipairs(blueprint[list]) do
      local entity = blueprint.buildings[entry.building].entity
      if entity.type == "container" then return entity end
    end
  end

  T.it("fills the chests a line works from out of the chests of the makers, an even share each", function()
    local one, two, plastic = stand("AdvCircuitLine", -30, -30), stand("AdvCircuitLine", -30, -10), stand("PlasticPlant", 0, -30)
    T.eq(StockChests:run{ player = player }, nil, "nothing to carry yet")
    chest_of(plastic, "outputs").insert{ name = "plastic-bar", count = 120 }
    T.eq(StockChests:run{ player = player }, nil, "asked again only after a while")
    storage.chests_look = nil
    local tasks = StockChests:run{ player = player }
    T.eq(#tasks, 5, "one trip for both, two chests each")
    T.same({ tasks[1].type, tasks[1].qty }, { "plastic-bar", 120 }, "all of it fetched first")
    local filled = {}
    for i = 2, 5 do
      T.eq(tasks[i].amount, 30)
      filled[tasks[i].building.entity.unit_number] = true
    end
    for _, line in ipairs({ one, two }) do
      for _, entry in ipairs(line.inputs) do
        local entity = line.buildings[entry.building].entity
        if entity.type == "container" then T.truthy(filled[entity.unit_number], "each chest of both lines") end
      end
    end
  end)

  T.it("brings an acid plant nothing while its own tank holds enough acid, the others as ever", function()
    local acid, tank = stand("AcidPlant", 0, -30), nil
    for _, building in ipairs(acid.buildings) do if building.type == "storage-tank" then tank = building.entity end end
    player.get_main_inventory().insert{ name = "sulfur", count = 500 }
    local function given(level)
      tank.clear_fluid_inside()
      if level > 0 then tank.insert_fluid{ name = "sulfuric-acid", amount = level } end
      storage.chests_look, storage.chests_round = nil, nil
      local list = {}
      for _, task in ipairs(StockChests:run{ player = player } or {}) do
        if task.building then list[#list + 1] = task.item end
      end
      table.sort(list)
      return list
    end
    T.same(given(0), { "sulfur" })
    -- (the pipe at the tank takes a part of what is put in: the level is read back)
    T.eq(StockChests.levels.fluid, 2500)
    T.same(given(2490), { "sulfur" })
    T.truthy(tank.get_fluid_count("sulfuric-acid") < 2500 and tank.get_fluid_count("sulfuric-acid") > 2450, "just below")
    T.same(given(2530), {}, "enough acid")
    T.truthy(tank.get_fluid_count("sulfuric-acid") >= 2500 and tank.get_fluid_count("sulfuric-acid") < 2550, "just above")
    player.get_main_inventory().insert{ name = "iron-plate", count = 500 }
    stand("BatteryPlant", -30, -30) -- (it makes no fluid: its chests are filled whatever the tank holds)
    player.get_main_inventory().insert{ name = "copper-plate", count = 500 }
    T.same(given(2530), { "copper-plate", "iron-plate" })
    T.same(given(2490), { "copper-plate", "iron-plate", "iron-plate", "sulfur" })
  end)

  T.it("leaves a chest that holds enough, and what the tasks below want", function()
    local line, steel = stand("EngineLine", -30, -30), stand("SteelSmelter", 0, -30)
    player.get_main_inventory().insert{ name = "steel-plate", count = 40 }
    T.eq(StockChests:run{ player = player, reserved = { ["steel-plate"] = 40 } }, nil, "the 40 are for a building")
    storage.chests_look = nil
    T.eq(StockChests:run{ player = player, reserved = { ["steel-plate"] = 10 } }[2].amount, 30)
    storage.chests_look = nil
    chest_of(line, "inputs").insert{ name = "steel-plate", count = 25 }
    T.eq(StockChests:run{ player = player }, nil, "a quarter of a stack is enough")
  end)

  T.it("fills a coal chest to 400 once it is below 100, a steel chest to a stack as before", function()
    local line = stand("SteelFurnaceLine", -30, -30)
    local chest = chest_of(line, "inputs")
    player.get_main_inventory().insert{ name = "coal", count = 1000 }
    chest.insert{ name = "coal", count = 100 }
    T.eq(StockChests:run{ player = player }, nil, "100 is enough")
    chest.remove_item{ name = "coal", count = 1 }
    storage.chests_look = nil
    local tasks = StockChests:run{ player = player }
    T.eq(#tasks, 2)
    T.same({ tasks[1].type, tasks[1].qty }, { "coal", 301 })
    T.same({ tasks[2].building.entity, tasks[2].item, tasks[2].amount }, { chest, "coal", 400 })
    local low, full = StockChests.bounds("steel-plate")
    T.same({ low, full }, { 25, 100 })
  end)

  T.it("fills the chests of production science, each with its own: modules, and the plates of the sticks", function()
    stand("ProductionScienceLine", -30, -30)
    player.get_main_inventory().insert{ name = "iron-plate", count = 500 }
    player.get_main_inventory().insert{ name = "productivity-module", count = 200 }
    local given = {}
    for _, task in ipairs(StockChests:run{ player = player }) do
      if task.building then given[#given + 1] = task.item .. " " .. task.amount .. " at " .. task.building.position.y end
    end
    table.sort(given)
    T.same(given, { "iron-plate 100 at 15.5", "productivity-module 50 at 11.5", "productivity-module 50 at 11.5" })
  end)

  T.it("fills a coal chest with what there is, not with what is reserved", function()
    stand("SteelFurnaceLine", -30, -30)
    player.get_main_inventory().insert{ name = "coal", count = 90 }
    T.eq(StockChests:run{ player = player, reserved = { coal = 90 } }, nil, "all of it reserved")
    storage.chests_look = nil
    local tasks = StockChests:run{ player = player, reserved = { coal = 30 } }
    T.same({ tasks[1].qty, tasks[2].amount }, { 90, 60 })
  end)

  T.it("asks for no more coal than the inventory takes", function()
    stand("SteelFurnaceLine", -30, -30)
    local coal = stand("CoalBeltColumn", 0, -30)
    chest_of(coal, "outputs").insert{ name = "coal", count = 800 }
    local function amount(slots)
      storage.chests_look = nil
      player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 }, slots = slots }
      return StockChests:run{ player = player }[2].amount
    end
    T.eq(amount(Pickup.FREE_SLOTS + 20), 400)
    T.eq(amount(Pickup.FREE_SLOTS + 3), 150)
    T.eq(amount(Pickup.FREE_SLOTS), 50, "one stack is always tried")
  end)

  T.it("SteelFurnaceLine and BrickSmelter are the blueprints of the order with a coal chest", function()
    local with = {}
    for _, phase in ipairs(MilestoneGoalTask.ORDERS.base) do
      for _, stage in ipairs(phase.stages) do
        for _, list in ipairs({ stage.build or {}, stage.fill or {} }) do
          for _, name in ipairs(list) do
            for _, input in ipairs(BlueprintLibrary.get(name).inputs or {}) do
              if input.slot == "chest" and input.type == "coal" then with[name] = true end
            end
          end
        end
      end
    end
    T.same(with, { SteelFurnaceLine = true, BrickSmelter = true })
  end)

  local function machine_making(blueprint, recipe)
    for _, building in ipairs(blueprint.buildings) do
      if building.recipe == recipe then
        building.entity.set_recipe(recipe)
        return building.entity
      end
    end
  end
  -- what the bot carries to `machine`, with the lines of the items `laid` ({name = true}) joined and no other
  local function carried_with(machine, laid)
    local real = ConnectBelts.fed
    ConnectBelts.fed = function(_, _, item) return laid[item] == true end
    local ok, result = pcall(ResearchTask.carried, machine, player)
    ConnectBelts.fed = real
    if not ok then error(result, 0) end
    return result
  end

  T.it("leaves the engines of a blue machine to their belt: the bot can make none", function()
    local machine = machine_making(stand("BlueScienceLine2", -30, -30), "chemical-science-pack")
    T.eq(carried_with(machine, {})["engine-unit"], nil, "no line and nothing to take them from")
    local carried = carried_with(machine, { ["engine-unit"] = true })
    T.eq(carried["engine-unit"], nil, "engines")
    T.eq(carried["advanced-circuit"], true, "red circuits, which it can craft, while the belt brings none")
    local force = game.forces.player
    T.same({ Recipes.machine_only(force, "engine-unit"), Recipes.machine_only(force, "advanced-circuit"),
      Recipes.machine_only(force, "copper-plate"), Recipes.machine_only(force, "iron-ore") }, { true, false, false, false })
  end)

  T.it("carries what only a machine makes while its line is not laid and a blueprint gives it", function()
    local machine = machine_making(stand("BlueScienceLine2", -30, -30), "chemical-science-pack")
    -- (a chest of engines the bot may take from: no blueprint of the library has one)
    local source = stand("PlasticPlant", 0, -30)
    for _, output in ipairs(source.outputs) do
      if output.type == "plastic-bar" then output.type = "engine-unit" end
    end
    T.truthy(manager:blueprint_source("engine-unit", false), "a source")
    T.eq(carried_with(machine, {})["engine-unit"], true, "no line: by hand")
    T.eq(carried_with(machine, { ["engine-unit"] = true })["engine-unit"], nil, "the line is laid: left to it")
  end)

  T.it("a lab whose share the others have used up gets none, and nothing is gathered for it", function()
    local blue = stand("BlueScienceLine2", -30, -30)
    local lab = Lab.surface().create_entity{ name = "lab", force = "player", position = { 10.5, 0.5 } }
    chest_of(blue, "outputs").insert{ name = "chemical-science-pack", count = 24 }
    local feed = CarryPacks:run{ player = player }[2]
    local machine = GoalMachine:new()
    feed:tick{ player = player, machine = machine }
    T.eq(feed:achieved{ player = player }, true, "done")
    T.eq(#Fakes.goals(machine), 0, "nothing pushed")
    local other = FeedMachineTask:new{ building = { entity = lab }, item = "chemical-science-pack", amount = 5 }
    other:tick{ player = player, machine = machine }
    T.falsy(other:achieved{ player = player }, "any other feed waits for its items")
    T.eq(getmetatable(Fakes.goals(machine)[1]), GatherResourceTask)
  end)

  local PACK = "chemical-science-pack"
  local function gather_of(qty, at_hand_only)
    return GatherResourceTask:new{ type = PACK, qty = qty, at_hand_only = at_hand_only }
  end
  -- runs `gather` and the takes it pushes until it is done; the class names of all that was pushed
  local function run_gather(gather)
    local pushed = {}
    for _ = 1, 10 do
      if gather:achieved{ player = player } then return pushed end
      local machine = GoalMachine:new()
      gather:tick{ player = player, machine = machine }
      local names = Fakes.goal_classes(machine)
      for i, goal in ipairs(Fakes.goals(machine)) do
        pushed[#pushed + 1] = names[i]
        if getmetatable(goal) == CollectBlueprintOutputTask then goal:tick{ player = player, machine = GoalMachine:new() } end
      end
    end
    T.truthy(false, "the gather never ends")
  end

  T.it("fetches the packs of every chest, however few, and crafts none for the rest", function()
    local one, two = stand("BlueScienceLine2", -30, -30), stand("BlueScienceLine2", -30, 10)
    chest_of(one, "outputs").insert{ name = PACK, count = 20 }
    chest_of(two, "outputs").insert{ name = PACK, count = 2 }
    -- (only the chest the bot went to is in reach: a take empties whatever else is, Pickup.sweep)
    local at
    player = Fakes.player{ surface = Lab.surface(), can_reach = function(entity) return at ~= nil and entity == chest_of(at, "outputs") end }
    local collect = CollectBlueprintOutputTask.tick
    CollectBlueprintOutputTask.tick = function(task, args) at = task.blueprint return collect(task, args) end
    local ok, pushed = pcall(run_gather, gather_of(24, true))
    CollectBlueprintOutputTask.tick = collect
    if not ok then error(pushed, 0) end
    T.same(pushed, { "CollectBlueprintOutputTask", "CollectBlueprintOutputTask" })
    T.eq(player.get_main_inventory().get_item_count(PACK), 22, "all there was")
  end)

  T.it("a gather of what is at hand ends at once with nothing there", function()
    stand("BlueScienceLine2", -30, -30)
    local gather, machine = gather_of(24, true), GoalMachine:new()
    gather:tick{ player = player, machine = machine }
    T.truthy(gather:achieved{ player = player }, "done at the first tick")
    T.eq(#Fakes.goals(machine), 0, "nothing pushed")
  end)

  T.it("a gather of what is at hand ends after a take that brought nothing", function()
    chest_of(stand("BlueScienceLine2", -30, -30), "outputs").insert{ name = PACK, count = 20 }
    local gather, machine = gather_of(24, true), GoalMachine:new()
    gather:tick{ player = player, machine = machine }
    T.same(Fakes.goal_classes(machine), { "CollectBlueprintOutputTask" })
    T.falsy(gather:achieved{ player = player })
    machine = GoalMachine:new()
    gather:tick{ player = player, machine = machine }
    T.truthy(gather:achieved{ player = player }, "done")
    T.eq(#Fakes.goals(machine), 0, "not asked again")
  end)

  T.it("any other gather crafts what the chests lack", function()
    chest_of(stand("BlueScienceLine2", -30, -30), "outputs").insert{ name = PACK, count = 2 }
    local recipe = game.forces.player.recipes[PACK]
    local was, machine = recipe.enabled, GoalMachine:new()
    recipe.enabled = true
    local ok, problem = pcall(function() gather_of(24):tick{ player = player, machine = machine } end)
    recipe.enabled = was
    if not ok then error(problem, 0) end
    T.same(Fakes.goal_classes(machine), { "CraftRecipeTask" })
  end)

  T.it("carries the blue packs into the labs that hold the red and green ones", function()
    local blue = stand("BlueScienceLine2", -30, -30)
    T.truthy(CarryPacks.when(player))
    T.same(CarryPacks.packs(player), { "chemical-science-pack" }, "so its research is queued (queue_research)")
    local bare = Lab.surface().create_entity{ name = "lab", force = "player", position = { 10.5, 0.5 } }
    local fed = Lab.surface().create_entity{ name = "lab", force = "player", position = { 20.5, 0.5 } }
    fed.insert{ name = "automation-science-pack", count = 3 }
    chest_of(blue, "outputs").insert{ name = "chemical-science-pack", count = 19 }
    T.eq(CarryPacks:run{ player = player }, nil, "too few to go for")
    chest_of(blue, "outputs").insert{ name = "chemical-science-pack", count = 5 }
    storage.packs_look = nil
    local tasks = CarryPacks:run{ player = player }
    T.eq(#tasks, 3)
    T.eq(tasks[1].at_hand_only, true, "fetched, never crafted")
    T.same({ tasks[1].type, tasks[1].qty, tasks[2].amount }, { "chemical-science-pack", 24, 12 })
    T.eq(CarryPacks.choose({ bare, fed }, "chemical-science-pack", 1)[1], fed)
  end)

  T.it("serves every item that is short in one round, and tops up the other chests of it when there is enough", function()
    local one, two = stand("AdvCircuitLine", -30, -30), stand("AdvCircuitLine", -30, -10)
    local plastic, engines = stand("PlasticPlant", 0, -30), stand("EngineLine", -30, 10)
    local chests = {}
    for _, line in ipairs{ one, two } do
      for _, input in ipairs(line.inputs) do
        if input.slot == "chest" then chests[#chests + 1] = line.buildings[input.building].entity end
      end
    end
    T.eq(#chests, 4)
    chests[2].insert{ name = "plastic-bar", count = 60 }
    chests[3].insert{ name = "plastic-bar", count = 60 }
    chests[4].insert{ name = "plastic-bar", count = 80 }
    player.get_main_inventory().insert{ name = "steel-plate", count = 100 }
    player.get_main_inventory().insert{ name = "plastic-bar", count = 180 }
    local tasks = StockChests:run{ player = player }
    local fed = {}
    for _, task in ipairs(tasks) do
      if task.building then fed[#fed + 1] = task.item .. " " .. task.amount .. " " .. task.building.entity.unit_number end
    end
    T.same(fed, { "plastic-bar 100 " .. chests[1].unit_number, "plastic-bar 100 " .. chests[2].unit_number,
      "plastic-bar 100 " .. chests[3].unit_number, "steel-plate 100 " .. chest_of(engines, "inputs").unit_number })
    T.eq(tasks[1].qty, 180)
    -- (with less, the empty one alone)
    player.get_main_inventory().remove{ name = "plastic-bar", count = 100 }
    storage.chests_look = nil
    tasks = StockChests:run{ player = player }
    T.same({ tasks[2].building.entity, tasks[2].amount }, { chests[1], 80 })
    T.eq(tasks[3].type, "steel-plate")
    T.truthy(plastic)
  end)

  T.it("a round that outlasts its interval is not followed by another before the packs and the step had their turn", function()
    stand("AdvCircuitLine", -30, -30)
    local plastic, blue = stand("PlasticPlant", 0, -30), stand("BlueScienceLine2", -30, 10)
    local lab = Lab.surface().create_entity{ name = "lab", force = "player", position = { 10.5, 0.5 } }
    Rules.switch_off(player, { "refuel", "wire_poles", "connect_belts", "connect_pipes" })
    chest_of(plastic, "outputs").insert{ name = "plastic-bar", count = 100 }
    chest_of(blue, "outputs").insert{ name = "chemical-science-pack", count = 24 }
    storage.upkeep_done = nil
    -- (the round is over and its interval too, the chests as empty as before)
    local function later()
      storage.chests_look = { [1] = game.tick }
      return MilestoneGoalTask.upkeep(player)
    end
    local first = MilestoneGoalTask.upkeep(player)
    local second = later()
    local third = later()
    storage.upkeep_done = { [1] = game.tick + 1 } -- (noted by the third, a tick after the round)
    local fourth = later()
    storage.rules_off, storage.upkeep_done = nil, nil
    T.eq(first and first[1].type, "plastic-bar")
    T.eq(second and second[1].type, "chemical-science-pack", "the packs next")
    T.eq(second[2].building.entity, lab)
    T.eq(third, nil, "then the step of the order")
    T.eq(fourth and fourth[1].type, "plastic-bar", "then the chests again")
  end)

  T.it("the order's own task notes when the upkeep had nothing to do, not when it had", function()
    local blue = stand("BlueScienceLine2", -30, -30)
    Lab.surface().create_entity{ name = "lab", force = "player", position = { 10.5, 0.5 } }
    Rules.switch_off(player, { "refuel", "wire_poles", "connect_belts", "connect_pipes" })
    storage.upkeep_done = nil
    chest_of(blue, "outputs").insert{ name = "chemical-science-pack", count = 24 }
    local tasks = MilestoneGoalTask.upkeep(player)
    local noted = storage.upkeep_done
    local none = MilestoneGoalTask.upkeep(player) -- (the packs are looked at every 600 ticks)
    local after = storage.upkeep_done
    storage.rules_off, storage.upkeep_done = nil, nil
    T.truthy(tasks and tasks[1].upkeep)
    T.eq(noted, nil)
    T.eq(none, nil)
    T.same(after, { [1] = game.tick })
  end)

  -- what no belt brings the bot has to: a blueprint of the order whose input no rule serves stands still for good
  local function unserved_by(blueprint)
    local unserved = {}
    for _, input in ipairs(blueprint.inputs or {}) do
      local recipe = blueprint.buildings[input.building].recipe
      local served = input.slot == "fuel" or input.line or StockChests.serves(input) or
        input.slot == "input" and (FeedAssemblers.worth(blueprint) or recipe and recipe:find("science%-pack") ~= nil)
      if not served then unserved[#unserved + 1] = blueprint.name .. " " .. input.type end
    end
    return unserved
  end

  T.it("finds a blueprint nobody feeds: the cable machine, which stood without plates all game", function()
    T.same(unserved_by(BlueprintLibrary.get("CableAssembler")), { "CableAssembler copper-plate" })
  end)

  T.it("sees a blueprint that stands and has made nothing", function()
    local blueprint = stand("CableAssembler", 0, 20)
    T.same(Held.idle({ blueprint }), { CableAssembler = 1 })
    for _, building in ipairs(blueprint.buildings) do
      if building.recipe then building.entity.products_finished = 1 end
    end
    T.same(Held.idle({ blueprint }), {})
  end)

  T.it("every input of every blueprint of the order has a rule that brings it", function()
    local seen, unserved = {}, {}
    for _, phase in ipairs(MilestoneGoalTask.ORDERS.base) do
      for _, stage in ipairs(phase.stages) do
        for _, list in ipairs({ stage.build or {}, stage.fill or {} }) do
          for _, name in ipairs(list) do
            if not seen[name] then
              for _, input in ipairs(unserved_by(BlueprintLibrary.get(name))) do unserved[#unserved + 1] = input end
            end
            seen[name] = true
          end
        end
      end
    end
    T.same(unserved, {}, "inputs nobody brings")
  end)
end)
