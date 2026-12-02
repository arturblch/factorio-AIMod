local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'
local LIBRARY = require 'blueprints/library'

local PACK = "automation-science-pack"

local function red_science()
  return Blueprint.parse{ name = "RedScience", blueprint = LIBRARY.blueprints["red-science"] }
end

-- The production block's buildings placed at `location` the way BuildProductionBlockTask and
-- PlaceBuildingTask do, recipe included.
local function place(production_block, location)
  local corner = { x = math.floor(location.x), y = math.floor(location.y) }
  local placed = {}
  for _, building in ipairs(production_block.buildings) do
    local entity = Lab.surface().create_entity{ name = building.type, force = game.forces.player,
      position = { corner.x + building.position.x, corner.y + building.position.y },
      direction = building.direction or defines.direction.north, recipe = building.recipe }
    building.entity = entity
    placed[building.type] = entity
  end
  return placed
end

local function inside(entity, position)
  local box = entity.bounding_box
  return position.x > box.left_top.x and position.x < box.right_bottom.x and
    position.y > box.left_top.y and position.y < box.right_bottom.y
end

-- Researched for the test, put back by the returned function.
local function researched(names)
  local force = game.forces.player
  local saved = {}
  for _, name in ipairs(names) do
    saved[name] = force.technologies[name].researched
    force.technologies[name].researched = true
  end
  return function()
    force.cancel_current_research()
    force.research_queue = {}
    for name, value in pairs(saved) do force.technologies[name].researched = value end
  end
end

T.describe("A science production block from a blueprint", function()
  T.it("makes red packs for its lab from what the bot brings, on our power", function()
    local data, problem, checks = red_science()
    T.truthy(data, tostring(problem))
    T.same(checks.errors, {}, "errors")
    T.same(checks.warnings, {}, "warnings")
    T.truthy(data.powered, "runs on our power")
    T.falsy(data.power, "makes none")
    T.eq(data.resource, nil, "needs no ore")
    T.same(data.packs, { PACK }, "the lab's packs")
    T.same(data.outputs, {}, "nothing for the bot to take")
    T.same(data.inputs, {
      { building = 1, type = "copper-plate", slot = "input" },
      { building = 1, type = "iron-gear-wheel", slot = "input" },
    }, "the machine's ingredients")
    T.eq(data.buildings[1].recipe, PACK, "the machine's recipe")
    T.truthy(table.concat(checks.flows, "; "):find("inserter 2: assembling%-machine%-1 1 %-> lab 3"), table.concat(checks.flows, "; "))
  end)

  T.it("is in the library, with nothing for the bot to take", function()
    local production_block = ProductionBlockLibrary.get("RedScience")
    T.truthy(production_block and production_block.powered, "listed")
    T.same(production_block.outputs, {}, "packs go to the lab, not to the bot")
  end)

  T.it("a production block making nothing anyone takes is still an error", function()
    local text = Blueprint.decode(LIBRARY.blueprints["red-science"])
    text.entities[3] = nil -- no lab: the inserter drops nowhere, nothing ends anywhere
    local json = helpers.table_to_json({ blueprint = text })
    local _, _, checks = Blueprint.parse{ name = "x", blueprint = "0" .. helpers.encode_string(json) }
    T.truthy(#checks.errors > 0, "errors")
  end)
end)

T.describe("Building a science production block by our network", function()
  local player, pole
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    pole = Lab.entity("small-electric-pole", { 0.5, 0.5 })
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
  end)

  T.it("puts its pole in wire reach of ours, and the inserter between machine and lab", function()
    local production_block = ProductionBlockLibrary.get("RedScience"):instantiate()
    local location = BuildProductionBlockTask:new{ production_block = production_block }:findLocation(player)
    T.truthy(location, "a spot")
    local placed = place(production_block, location)
    for _, building in ipairs(production_block.buildings) do T.truthy(building.entity, building.type .. " placed") end
    local new_pole = placed["small-electric-pole"]
    T.truthy(util.distance(new_pole.position, pole.position) <= 7.5, "in wire reach")
    T.eq(new_pole.electric_network_id, pole.electric_network_id, "wired to ours")
    local machine, inserter, lab = placed["assembling-machine-1"], placed["inserter"], placed["lab"]
    T.eq(machine.electric_network_id, pole.electric_network_id, "the machine on it")
    T.eq(lab.electric_network_id, pole.electric_network_id, "the lab on it")
    T.eq(machine.get_recipe().name, PACK, "making red packs")
    T.truthy(inside(machine, inserter.pickup_position), "the inserter takes from the machine")
    T.truthy(inside(lab, inserter.drop_position), "and puts into the lab")
  end)

  T.it("keeps off ore", function()
    Lab.patch("iron-ore", -12, -12, 12, 3)
    local production_block = ProductionBlockLibrary.get("RedScience"):instantiate()
    local location = BuildProductionBlockTask:new{ production_block = production_block }:findLocation(player)
    T.truthy(location, "a spot")
    local corner = { x = math.floor(location.x), y = math.floor(location.y) }
    local area = { { corner.x, corner.y }, { corner.x + 7, corner.y + 3 } }
    T.eq(Lab.surface().count_entities_filtered{ area = area, type = "resource" }, 0, "no ore under it")
  end)

  T.it("takes over the power production block's lab when there is room by it", function()
    pole.destroy()
    -- the power production block's pole and lab, as blueprints/library.lua has them
    local station_pole = Lab.entity("small-electric-pole", { 2.5, 2.5 })
    local lab = Lab.entity("lab", { 1.5, 4.5 })
    local production_block = ProductionBlockLibrary.get("RedScience"):instantiate()
    local task = BuildProductionBlockTask:new{ production_block = production_block }
    local location = task:findLocation(player)
    T.truthy(location, "a spot")
    T.eq(task.reuse and task.reuse[3], lab, "the lab is ours already")
    local corner = { x = math.floor(location.x), y = math.floor(location.y) }
    T.same({ corner.x + production_block.buildings[3].position.x, corner.y + production_block.buildings[3].position.y },
      { lab.position.x, lab.position.y }, "the production block's lab on it")
    T.eq(task:needs{ player = player }.lab, nil, "no lab to make")
    -- the buildings: all but the lab
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 },
      items = { ["assembling-machine-1"] = 1, inserter = 1, ["small-electric-pole"] = 1 } }
    local machine = GoalMachine:new()
    machine:pushSingle(task)
    task.location = location
    task:tick{ player = player, machine = machine }
    local types = {}
    for _, goal in ipairs(Fakes.goals(machine)) do
      if getmetatable(goal) == BuildBuildingTask then types[#types + 1] = goal.type end
    end
    table.sort(types)
    T.same(types, { "assembling-machine-1", "inserter", "small-electric-pole" }, "no second lab")
    T.eq(task.built.buildings[3].entity, lab, "linked to the lab")
    -- placed, the inserter feeds that lab and the pole joins our network
    local placed = {}
    for i, building in ipairs(task.built.buildings) do
      if i ~= 3 then
        placed[building.type] = Lab.surface().create_entity{ name = building.type, force = "player",
          position = { corner.x + building.position.x, corner.y + building.position.y },
          direction = building.direction or defines.direction.north, recipe = building.recipe }
      end
    end
    T.truthy(inside(lab, placed["inserter"].drop_position), "into the power production block's lab")
    T.eq(placed["small-electric-pole"].electric_network_id, station_pole.electric_network_id, "wired to the station")
  end)

  T.it("finds no spot without a network", function()
    pole.destroy()
    local production_block = ProductionBlockLibrary.get("RedScience"):instantiate()
    T.eq(BuildProductionBlockTask:new{ production_block = production_block }:findLocation(player), nil, "no spot")
  end)
end)

T.describe("ResearchTask with an assembling machine", function()
  local player, machine, restore
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    restore = researched({ "steam-power", "electronics", "automation-science-pack", "automation" })
    Lab.entity("small-electric-pole", { 3.5, 0.5 })
    machine = Lab.surface().create_entity{ name = "assembling-machine-1", position = { 1.5, 1.5 }, force = "player", recipe = PACK }
    Lab.entity("lab", { 5.5, 1.5 })
  end)

  T.it("carries the machine the ingredients instead of crafting packs", function()
    player = Fakes.player{ surface = Lab.surface(), items = { ["copper-plate"] = 30, ["iron-gear-wheel"] = 30 } }
    local goals = GoalMachine:new()
    local task = ResearchTask:new{ tech = "electric-mining-drill" }
    goals:pushSingle(task)
    task:tick{ player = player, machine = goals }
    local input = machine.get_inventory(defines.inventory.crafter_input)
    T.eq(input.get_item_count("copper-plate"), 15, "copper for a load of 15 packs")
    T.eq(input.get_item_count("iron-gear-wheel"), 15, "gears for them")
    T.eq(player.get_main_inventory().get_item_count("copper-plate"), 15, "out of the inventory")
    T.same(ResearchTask.missing(player, game.forces.player.technologies["electric-mining-drill"]), { [PACK] = 10 },
      "10 packs for a later load")
    T.truthy(task:achieved{ player = player }, "done while the machine works")
    restore()
  end)

  T.it("gathers the ingredients first", function()
    player = Fakes.player{ surface = Lab.surface() }
    local goals = GoalMachine:new()
    local task = ResearchTask:new{ tech = "electric-mining-drill" }
    goals:pushSingle(task)
    T.same(task:needs{ player = player }, { ["copper-plate"] = 15, ["iron-gear-wheel"] = 15 }, "needs")
    task:tick{ player = player, machine = goals }
    local top = Fakes.goals(goals)[1]
    T.same({ getmetatable(top) == GatherResourceTask, top.type, top.qty }, { true, "copper-plate", 15 }, "copper first")
    restore()
  end)
end)

T.describe("BuildProductionBlockTask with a locked building", function()
  local player
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    player = Fakes.player{ surface = Lab.surface() }
  end)
  local function tick(production_block)
    local machine = GoalMachine:new()
    local task = BuildProductionBlockTask:new{ production_block = production_block:instantiate() }
    task.location = { x = 0.5, y = 0.5 }
    machine:pushSingle(task)
    task:tick{ player = player, machine = machine }
    return task, Fakes.goals(machine)[1]
  end

  T.it("researches what unlocks it by its trigger first", function()
    local force = game.forces.player
    T.falsy(force.recipes["small-electric-pole"].enabled, "the pole is locked")
    local _, top = tick(ProductionBlockLibrary.get("SteamPower"))
    T.eq(getmetatable(top), ResearchTriggerTask, "a trigger research")
    T.truthy(top.tech == "electronics" or top.tech == "steam-power", top.tech)
  end)

  T.it("gives up when only packs unlock it", function()
    local force = game.forces.player
    local saved = {}
    for _, name in ipairs({ "steam-power", "electronics", "automation-science-pack" }) do
      saved[name] = force.technologies[name].researched
      force.technologies[name].researched = true
    end
    local task = tick(ProductionBlockLibrary.get("RedScience")) -- the assembling machine waits for automation
    T.truthy(task.failed, "given up, not waiting for ever")
    for name, value in pairs(saved) do force.technologies[name].researched = value end
  end)
end)

T.describe("A second red science machine", function()
  local player, restore
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    restore = researched({ "steam-power", "electronics", "automation-science-pack", "automation" })
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
  end)
  local function machine_at(position)
    return Lab.surface().create_entity{ name = "assembling-machine-1", position = position, force = "player", recipe = PACK }
  end

  T.it("is in the library: red packs into a lab, on our power", function()
    local data, problem, checks = Blueprint.parse{ name = "RedScience2", blueprint = LIBRARY.blueprints["red-science-south"] }
    T.truthy(data, tostring(problem))
    T.same(checks.errors, {}, "errors")
    T.same(data.packs, { PACK }, "the lab's packs")
    T.truthy(data.powered, "runs on our power")
    T.truthy(ProductionBlockLibrary.get("RedScience2"), "listed")
    restore()
  end)

  T.it("goes on the power production block's lab, south of it, next to the first machine", function()
    -- the power production block's pole and lab, and the first red machine west of the lab
    local station_pole = Lab.entity("small-electric-pole", { 2.5, 2.5 })
    local lab = Lab.entity("lab", { 1.5, 4.5 })
    machine_at({ -2.5, 4.5 })
    Lab.surface().create_entity{ name = "inserter", position = { -0.5, 4.5 }, force = "player", direction = defines.direction.west }
    Lab.entity("small-electric-pole", { -0.5, 3.5 })
    local production_block = ProductionBlockLibrary.get("RedScience2"):instantiate()
    local task = BuildProductionBlockTask:new{ production_block = production_block }
    local location = task:findLocation(player)
    T.truthy(location, "a spot")
    T.eq(task.reuse and task.reuse[1], lab, "the lab is ours already")
    local corner = { x = math.floor(location.x), y = math.floor(location.y) }
    local placed = {}
    for i, building in ipairs(production_block.buildings) do
      if i ~= 1 then
        placed[building.type] = Lab.surface().create_entity{ name = building.type, force = "player",
          position = { corner.x + building.position.x, corner.y + building.position.y },
          direction = building.direction or defines.direction.north, recipe = building.recipe }
      end
    end
    T.truthy(inside(lab, placed["inserter"].drop_position), "into the power production block's lab")
    T.truthy(inside(placed["assembling-machine-1"], placed["inserter"].pickup_position), "from its machine")
    T.truthy(placed["assembling-machine-1"].position.y > lab.position.y, "south of the lab")
    T.eq(placed["small-electric-pole"].electric_network_id, station_pole.electric_network_id, "wired to the station")
    restore()
  end)

  T.it("the research loads one machine after the other", function()
    Lab.entity("small-electric-pole", { 3.5, 0.5 })
    local near, far = machine_at({ 1.5, 1.5 }), machine_at({ 1.5, 5.5 })
    Lab.entity("small-electric-pole", { 3.5, 4.5 })
    Lab.entity("lab", { 5.5, 1.5 })
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 },
      items = { ["copper-plate"] = 200, ["iron-gear-wheel"] = 200 } }
    local goals = GoalMachine:new()
    local task = ResearchTask:new{ tech = "logistic-science-pack" }
    goals:pushSingle(task)
    task:tick{ player = player, machine = goals }
    task:tick{ player = player, machine = goals }
    local function copper(machine) return machine.get_inventory(defines.inventory.crafter_input).get_item_count("copper-plate") end
    T.same({ copper(near), copper(far) }, { 15, 15 }, "a load each")
    T.truthy(task:achieved{ player = player }, "both hold enough")
    restore()
  end)
end)

T.describe("Keeping science machines supplied", function()
  local TECH, AFTER = "logistic-science-pack", "electric-mining-drill"
  local player, near, far, restore, goals
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    restore = researched({ "steam-power", "electronics", "automation-science-pack", "automation" })
    local function machine_at(position)
      return Lab.surface().create_entity{ name = "assembling-machine-1", position = position, force = "player", recipe = PACK }
    end
    Lab.entity("small-electric-pole", { 3.5, 0.5 })
    Lab.entity("small-electric-pole", { 3.5, 4.5 })
    near, far = machine_at({ 1.5, 1.5 }), machine_at({ 1.5, 5.5 })
    Lab.entity("lab", { 5.5, 1.5 })
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 },
      items = { ["copper-plate"] = 100, ["iron-gear-wheel"] = 100 } }
    goals = GoalMachine:new()
  end)

  -- the ingredients `machine` holds, for `count` packs
  local function hold(machine, count)
    local input = machine.get_inventory(defines.inventory.crafter_input)
    input.clear()
    if count > 0 then
      input.insert{ name = "copper-plate", count = count }
      input.insert{ name = "iron-gear-wheel", count = count }
    end
  end
  local function held() return { ResearchTask.in_machine(near, PACK), ResearchTask.in_machine(far, PACK) } end
  local function tick(task) task:tick{ player = player, machine = goals } end

  T.it("is due once a machine runs low, then tops up every one below the refill mark", function()
    game.forces.player.add_research(TECH)
    hold(near, 7); hold(far, 5)
    local task = ResearchTask:new{ tech = TECH }
    local enough = task:achieved{ player = player }
    hold(far, 4)
    local low = task:achieved{ player = player }
    tick(task)
    local between = task:achieved{ player = player }
    tick(task)
    local after = task:achieved{ player = player }
    local result = held()
    restore()
    T.same({ enough, low, between, after }, { true, false, false, true }, "achieved")
    T.same(result, { 15, 15 }, "both topped up")
  end)

  T.it("keeps to the delivery under way while another machine runs lower", function()
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
    hold(near, 3); hold(far, 2)
    local task = ResearchTask:new{ tech = TECH }
    goals:pushSingle(task)
    tick(task)
    hold(near, 0)
    local needs = task:needs{ player = player }
    local chosen = task.delivery.machine == far
    restore()
    T.truthy(chosen, "the emptier one at the time")
    T.same(needs, { ["copper-plate"] = 13, ["iron-gear-wheel"] = 13 }, "still its load")
  end)

  T.it("counts the research after, when it takes the same packs", function()
    local force = game.forces.player
    local tech = force.technologies[TECH]
    local alone = ResearchTask.missing(player, tech)[PACK]
    local both = ResearchTask.missing(player, tech, AFTER)[PACK]
    local engine = force.technologies["engine"]
    local wanted, left = ResearchTask.packs_wanted(force, engine, TECH), ResearchTask.packs_left(force, engine)
    local sum = tech.research_unit_count + force.technologies[AFTER].research_unit_count
    restore()
    T.same({ alone, both }, { tech.research_unit_count, sum }, "red packs")
    T.same(wanted, left, "not one that takes fewer kinds")
  end)

  T.it("queues the research after, and the order goes on while the machines hold enough", function()
    local force = game.forces.player
    storage.resource_managers[1].sources = {
      { production_block = { name = "SteamPower", power = true }, is_valid = function() return true end },
      { production_block = { name = "RedScience", packs = { PACK } }, is_valid = function() return true end },
    }
    local order, research = { "IronColumn4" }, { TECH, AFTER }
    local first = BuildOrderTask.step(player, order, {}, research)[1]
    goals:pushSingle(first)
    tick(first); tick(first)
    local queue = {}
    for i, t in ipairs(force.research_queue) do queue[i] = t.name end
    local next_step = BuildOrderTask.step(player, order, {}, research)[1]
    restore()
    T.eq(first.tech, TECH, "the machines first")
    T.same(queue, { TECH, AFTER }, "both queued")
    T.eq(next_step.production_block and next_step.production_block.name, "IronColumn4", "then the order goes on")
  end)

  T.it("with nothing to build, tops a machine up before it runs low", function()
    game.forces.player.add_research(TECH)
    storage.resource_managers[1].sources = {
      { production_block = { name = "SteamPower", power = true }, is_valid = function() return true end },
      { production_block = { name = "RedScience", packs = { PACK } }, is_valid = function() return true end },
    }
    hold(near, 7); hold(far, 12)
    local order, research = { "IronColumn4" }, { TECH }
    local building = BuildOrderTask.step(player, order, {}, research)[1]
    local idle = BuildOrderTask.step(player, order, { true }, research)[1]
    hold(near, 12)
    local full = BuildOrderTask.step(player, order, { true }, research)
    restore()
    T.eq(building.production_block and building.production_block.name, "IronColumn4", "the production block first")
    T.eq(idle.tech, TECH, "then the machine at 7")
    T.same(full, {}, "nothing due: wait")
  end)
end)
