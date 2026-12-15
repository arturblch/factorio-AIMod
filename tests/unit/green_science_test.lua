local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'
local LIBRARY = require 'blueprints/library'

local RED, GREEN = "automation-science-pack", "logistic-science-pack"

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

-- Runs fn with `names` researched, putting the force back whatever happens.
local function with_research(names, fn)
  local restore = researched(names)
  local ok, err = pcall(fn)
  restore()
  if not ok then error(err, 0) end
end

local AFTER_GREEN = { "steam-power", "electronics", "automation-science-pack", "automation", "logistic-science-pack" }

-- the blueprint's buildings at `location`, all but those in `skip`
local function place(blueprint, location, skip)
  local corner = { x = math.floor(location.x), y = math.floor(location.y) }
  local placed = {}
  for i, building in ipairs(blueprint.buildings) do
    if not (skip and skip[i]) then
      placed[i] = Lab.surface().create_entity{ name = building.type, force = "player",
        position = { corner.x + building.position.x, corner.y + building.position.y },
        direction = building.direction or defines.direction.north, recipe = building.recipe }
    end
  end
  return placed
end

local function inside(entity, position)
  local box = entity.bounding_box
  return position.x > box.left_top.x and position.x < box.right_bottom.x and
    position.y > box.left_top.y and position.y < box.right_bottom.y
end

local function at(placed, position)
  for _, entity in pairs(placed) do
    if inside(entity, position) then return entity end
  end
  return nil
end

-- whether the supply area of one of the poles in `placed` overlaps `entity`
local function supplied(placed, entity)
  local box = entity.bounding_box
  for _, pole in pairs(placed) do
    if pole.type == "electric-pole" then
      local reach, p = pole.prototype.get_supply_area_distance(), pole.position
      if box.right_bottom.x > p.x - reach and box.left_top.x < p.x + reach and
         box.right_bottom.y > p.y - reach and box.left_top.y < p.y + reach then
        return true
      end
    end
  end
  return false
end

T.describe("Green science blueprints", function()
  T.it("read without errors or warnings, with their packs", function()
    for _, case in ipairs({ { "green-science-north", { GREEN } }, { "science-station", { RED, GREEN } } }) do
      local spec = { name = case[1], blueprint = LIBRARY.blueprints[case[1]] }
      for _, entry in ipairs(LIBRARY.entries) do
        if(entry.blueprint == case[1]) then spec.takes, spec.sends, spec.lanes = entry.takes, entry.sends, entry.lanes; end
      end
      local data, problem, checks = BlueprintString.parse(spec)
      T.truthy(data, tostring(problem))
      T.same(checks.errors, {}, case[1] .. " errors")
      T.same(checks.warnings, {}, case[1] .. " warnings")
      T.same(data.packs, case[2], case[1] .. " packs")
      T.truthy(data.powered, case[1] .. " runs on our power")
    end
  end)
end)

T.describe("Building green science", function()
  local player
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
  end)

  T.it("goes on the power blueprint's lab from the north, between the red machines' sides", function()
    with_research(AFTER_GREEN, function()
      -- the power blueprint's pole and lab, and a red machine on the lab's west and south
      local pole = Lab.entity("small-electric-pole", { 2.5, 2.5 })
      local lab = Lab.entity("lab", { 1.5, 4.5 })
      for _, e in ipairs({ { "assembling-machine-1", -2.5, 4.5 }, { "inserter", -0.5, 4.5 },
          { "small-electric-pole", -0.5, 3.5 }, { "inserter", 1.5, 6.5 }, { "assembling-machine-1", 1.5, 8.5 },
          { "small-electric-pole", 0.5, 6.5 }, { "steam-engine", 4.5, 2.5 } }) do
        Lab.entity(e[1], { e[2], e[3] })
      end
      local blueprint = BlueprintLibrary.get("GreenScience"):instantiate()
      local task = BuildBlueprintTask:new{ blueprint = blueprint }
      local location = task:findLocation(player)
      T.truthy(location, "a spot")
      T.eq(task.reuse and task.reuse[3], lab, "the power blueprint's lab")
      local placed = place(blueprint, location, { [3] = true })
      T.truthy(placed[1].position.y < lab.position.y, "north of the lab")
      T.truthy(inside(lab, placed[2].drop_position), "into the lab")
      T.truthy(inside(placed[1], placed[2].pickup_position), "from the machine")
      T.eq(placed[4].electric_network_id, pole.electric_network_id, "wired to the station")
    end)
  end)

  T.it("a station gets a spot of its own by our poles, wired and powered throughout", function()
    with_research(AFTER_GREEN, function()
      local pole = Lab.entity("small-electric-pole", { 2.5, 2.5 })
      Lab.entity("lab", { 1.5, 4.5 })
      local blueprint = BlueprintLibrary.get("ScienceStation"):instantiate()
      local task = BuildBlueprintTask:new{ blueprint = blueprint }
      local location = task:findLocation(player)
      T.truthy(location, "a spot")
      T.eq(task.reuse, nil, "brings its own labs")
      local placed = place(blueprint, location)
      local labs, inserters = 0, 0
      for i, entity in pairs(placed) do
        if entity.type == "lab" then labs = labs + 1 end
        if entity.type == "electric-pole" then
          T.eq(entity.electric_network_id, pole.electric_network_id, "pole " .. i .. " wired")
        elseif entity.type ~= "transport-belt" then
          T.truthy(supplied(placed, entity), entity.name .. " " .. i .. " in a pole's supply area")
        end
        local fed_by_belt = entity.type == "inserter" and at(placed, entity.pickup_position) and
          at(placed, entity.pickup_position).type == "transport-belt"
        if entity.type == "inserter" and not fed_by_belt then
          inserters = inserters + 1
          local from, to = at(placed, entity.pickup_position), at(placed, entity.drop_position)
          T.truthy(from and (from.type == "lab" or from.type == "assembling-machine"), "inserter " .. i .. " takes")
          T.eq(to and to.type, "lab", "inserter " .. i .. " into a lab")
          if from and from.type == "lab" then T.truthy(to.position.x > from.position.x, "packs go on east") end
        end
      end
      T.same({ labs, inserters }, { 3, 5 })
    end)
  end)

  T.it("waits for the green pack's research", function()
    local ORDER = { "GreenScience" }
    with_research({ "steam-power", "electronics", "automation-science-pack", "automation" }, function()
      local tasks = MilestoneGoalTask.step(player, ORDER, {})
      T.same(tasks, {}, "nothing to build yet")
    end)
    with_research(AFTER_GREEN, function()
      local tasks = MilestoneGoalTask.step(player, ORDER, {})
      T.eq(tasks[1].blueprint.name, "GreenScience")
    end)
  end)
end)

T.describe("ResearchTask by lab groups", function()
  local player
  T.before_each(function()
    Lab.reset()
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
  end)

  local function machine(position, pack)
    return Lab.surface().create_entity{ name = "assembling-machine-1", position = position, force = "player", recipe = pack }
  end
  local function inserter(position, from)
    Lab.surface().create_entity{ name = "inserter", position = position, force = "player", direction = from }
  end

  T.it("feeds the group that gets every pack, not the one that gets only some", function()
    with_research(AFTER_GREEN, function()
      -- a lab with a green machine only, holding up its packs
      Lab.entity("small-electric-pole", { 0.5, -2.5 })
      Lab.entity("lab", { 1.5, 0.5 })
      local stranded = machine({ 1.5, -3.5 }, GREEN)
      inserter({ 1.5, -1.5 }, defines.direction.north)
      stranded.get_inventory(defines.inventory.crafter_output).insert{ name = GREEN, count = 100 }
      -- two labs in a row, red from the west and green from the north into the first
      local pole = Lab.entity("small-electric-pole", { 13.5, -0.5 })
      Lab.entity("small-electric-pole", { 17.5, -0.5 })
      local red = machine({ 11.5, 0.5 }, RED)
      inserter({ 13.5, 0.5 }, defines.direction.west)
      Lab.entity("lab", { 15.5, 0.5 })
      local green = machine({ 15.5, -3.5 }, GREEN)
      inserter({ 15.5, -1.5 }, defines.direction.north)
      inserter({ 17.5, 0.5 }, defines.direction.west)
      Lab.entity("lab", { 19.5, 0.5 })
      local tech = game.forces.player.technologies["engine"]
      local groups = ResearchTask.groups(player, tech)
      local sizes = {}
      for _, group in ipairs(groups) do sizes[#sizes + 1] = #group.labs end
      table.sort(sizes)
      T.same(sizes, { 1, 2 }, "the row is one group")
      local plan = ResearchTask.grouped(player, tech)
      T.eq(plan.short, tech.research_unit_count, "the stranded packs don't count")
      T.truthy(plan.machine == red or plan.machine == green, "a machine of the complete group")
      red.get_inventory(defines.inventory.crafter_output).insert{ name = RED, count = 100 }
      plan = ResearchTask.grouped(player, tech)
      T.same({ plan.pack, plan.machine == green }, { GREEN, true }, "then the pack it lacks")
      -- a second green machine into the row: each gets half
      local second = machine({ 15.5, 4.5 }, GREEN)
      Lab.entity("small-electric-pole", { 17.5, 2.5 })
      inserter({ 15.5, 2.5 }, defines.direction.south)
      T.eq(ResearchTask.grouped(player, tech).amount, math.min(15, math.ceil(tech.research_unit_count / 2)), "a load")
      second.destroy()
      green.get_inventory(defines.inventory.crafter_output).insert{ name = GREEN, count = 100 }
      T.same(ResearchTask.missing(player, tech), {}, "all supplied")
    end)
  end)
end)

T.describe("Labs on a pack belt", function()
  local player
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
  end)

  T.it("the labs taking from a belt are one group that the machines putting packs on it feed", function()
    with_research(AFTER_GREEN, function()
      local surface = Lab.surface()
      local function make(name, position, extra)
        extra = extra or {}
        extra.name, extra.position, extra.force = name, position, "player"
        return surface.create_entity(extra)
      end
      local red = make("assembling-machine-1", { 4.5, 5.5 }, { recipe = RED })
      local green = make("assembling-machine-1", { 10.5, 5.5 }, { recipe = GREEN })
      make("inserter", { 6.5, 5.5 }, { direction = defines.direction.west })
      make("inserter", { 8.5, 5.5 }, { direction = defines.direction.east })
      for y = 5.5, 13.5 do make("transport-belt", { 7.5, y }, { direction = defines.direction.south }) end
      make("small-electric-pole", { 6.5, 3.5 }); make("small-electric-pole", { 8.5, 3.5 })
      make("small-electric-pole", { 6.5, 7.5 }); make("small-electric-pole", { 6.5, 11.5 }); make("small-electric-pole", { 6.5, 15.5 })
      make("lab", { 4.5, 9.5 }); make("lab", { 10.5, 9.5 }); make("lab", { 4.5, 13.5 })
      make("inserter", { 6.5, 9.5 }, { direction = defines.direction.east })
      make("inserter", { 8.5, 9.5 }, { direction = defines.direction.west })
      make("inserter", { 6.5, 13.5 }, { direction = defines.direction.east })
      local groups = ResearchTask.groups(player, game.forces.player.technologies["engine"])
      T.eq(#groups, 1, "one group")
      T.eq(#groups[1].labs, 3, "the three labs of the belt")
      T.same({ groups[1].machines[RED][1] == red, groups[1].machines[GREEN][1] == green }, { true, true }, "both machines feed it")
    end)
  end)
end)

T.describe("ResearchTask.usable_in_labs", function()
  T.before_each(function() Lab.reset() end)

  T.it("counts no more than a lab holds of the rarest pack of the research", function()
    local one, two = Lab.entity("lab", { 0.5, 0.5 }), Lab.entity("lab", { 5.5, 0.5 })
    local function put(lab, pack, count)
      lab.get_inventory(defines.inventory.lab_input).insert{ name = pack, count = count }
    end
    put(one, RED, 5); put(one, GREEN, 2); put(two, RED, 4)
    local tech = game.forces.player.technologies["steel-processing"]
    local red_only = ResearchTask.usable_in_labs({ one, two }, tech, RED)
    local both = game.forces.player.technologies["engine"]
    T.eq(red_only, 9, "a research of red packs only counts all")
    T.same({ ResearchTask.usable_in_labs({ one, two }, both, RED), ResearchTask.usable_in_labs({ one, two }, both, GREEN) },
      { 2, 2 }, "red and green: the pairs")
  end)
end)
