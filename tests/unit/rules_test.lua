local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

T.describe("Rules", function()
  T.it("all say what they do and where they are asked", function()
    for _, rule in ipairs(Rules.LIST) do
      T.truthy(rule.does, rule.name .. " says what it does")
      T.truthy(rule.run or rule.kind == "switch" and rule.where, rule.name .. " runs, or says where it is asked")
      T.truthy(rule.when == nil or type(rule.when) == "function", rule.name .. ": when is a function")
    end
  end)

  T.it("are each a Rule of their own, with a distinct name", function()
    local seen = {}
    for _, rule in ipairs(Rules.LIST) do
      T.eq(getmetatable(rule), Rule, rule.name .. " is a Rule")
      T.falsy(seen[rule.name], rule.name .. " is listed once")
      seen[rule.name] = true
    end
  end)

  T.it("share one list of the blueprints that stand while they are asked, and only then", function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    local player, stands, looks = Fakes.player{ surface = Lab.surface() }, true, 0
    storage.resource_managers[1]:register_source{ blueprint = {}, is_valid = function() looks = looks + 1; return stands end }
    local lists = Rule.round(function() return { Rule.blueprints(player), Rule.blueprints(player) } end)
    T.same({ #lists[1], #lists[2], looks }, { 1, 1, 1 }, "looked at once")
    stands = false
    T.eq(#Rule.blueprints(player), 0, "anew after it")
  end)

  T.it("keep queued what the labs can take, in the roadmap's order", function()
    local function tech(packs, prerequisites)
      local ingredients, needs = {}, {}
      for _, pack in ipairs(packs) do ingredients[#ingredients + 1] = { name = pack } end
      local technologies = {}
      for name, known in pairs(prerequisites or {}) do needs[name] = known end
      return { researched = false, research_unit_ingredients = ingredients, prerequisites = needs }
    end
    local a = tech({ "red" })
    local b = tech({ "red", "green" }, { a = a })
    local technologies = { a = a, b = b, c = tech({ "red" }, { a = a }), d = tech({ "red" }, { b = b }), e = tech({ "red" }) }
    local added = {}
    local force = { technologies = technologies, research_queue = { { name = "a" } },
      add_research = function(name) added[#added + 1] = name; return true end }
    QueueResearch.fill(force, { "a", "b", "c", "d", "e" }, { red = true }, function(name) return name == "e" end)
    T.same(added, { "c" }) -- a is queued, b takes green, d waits for b, e is given up on
  end)

  T.it("keep the queue in the plan's order, whatever could be queued first", function()
    local function tech(pack) return { researched = false, research_unit_ingredients = { { name = pack } }, prerequisites = {} } end
    local force = { technologies = { a = tech("red"), b = tech("green"), x = tech("red"), y = tech("red") } }
    local list = {}
    -- (as the game's: names are written, technologies are read)
    setmetatable(force, {
      __index = function(_, key)
        if key ~= "research_queue" then return nil end
        local read = {}
        for i, name in ipairs(list) do read[i] = { name = name } end
        return read
      end,
      __newindex = function(_, _, names) list = names end,
    })
    rawset(force, "add_research", function(name) list[#list + 1] = name; return true end)
    local goals, never = { "a", "b", "x", "y" }, function() return false end
    QueueResearch.fill(force, goals, { red = true }, never)
    T.same(list, { "a", "x", "y" }, "no green pack yet: the labs go on with the spare ones")
    list = { "x", "y" }
    force.technologies.a.researched = true
    QueueResearch.fill(force, goals, { red = true, green = true }, never)
    T.same(list, { "b", "x", "y" }, "wanted first, and possible now: ahead of them")
    list = { "x", "b" }
    QueueResearch.fill(force, goals, { red = true, green = true }, never)
    T.same(list, { "b", "x", "y" }, "queued behind a later one: put before it")
    force.technologies.z = tech("red")
    list = { "z", "b" }
    QueueResearch.fill(force, goals, { red = true, green = true }, never)
    T.same(list, { "z", "b", "x", "y" }, "one the plan does not know stays where it is")
  end)

  T.it("are on, unless a condition or switching off says otherwise", function()
    local player = Fakes.player{}
    local before = { Rules.on(player, "research"), Rules.on(player, "pickup") }
    Rules.switch_off(player, { "pickup" })
    T.same({ before, Rules.on(player, "pickup") }, { { true, true }, false })
  end)

  T.it("apply while what they serve stands: burners to fuel, coal to take", function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    local player = Fakes.player{ surface = Lab.surface() }
    local before = { Rules.on(player, "refuel"), Rules.on(player, "empty_coal") }
    Lab.patch("coal", 0, 0, 3, 1)
    local blueprint = BurnerToBurnerBlueprint:instantiate()
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.entity(building.type, { building.position.x, building.position.y })
    end
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    T.same({ before, { Rules.on(player, "refuel"), Rules.on(player, "empty_coal") } },
      { { false, false }, { true, true } })
  end)

  T.it("leave a switched off upkeep rule unasked", function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    Lab.patch("iron-ore", 0, 0, 1, 1) -- a drill the bot feeds itself
    local blueprint = BurnerToFurnaceBlueprint:instantiate()
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.entity(building.type, { building.position.x, building.position.y })
    end
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    local player = Fakes.player{ surface = Lab.surface(), items = { coal = 5 } }
    T.truthy(MilestoneGoalTask.upkeep(player), "a refuel round")
    Rules.switch_off(player, { "refuel" })
    T.eq(MilestoneGoalTask.upkeep(player), nil, "none with the rule off")
  end)

  T.it("smelt by hand only while the rule is on", function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    Lab.patch("iron-ore", 5, 5, 6, 6)
    local player = Fakes.player{ surface = Lab.surface() }
    local manager = storage.resource_managers[1]
    local with = manager:best_resource_source(player, "iron-plate")
    Rules.switch_off(player, { "hand_smelt" })
    local without = manager:best_resource_source(player, "iron-plate")
    T.eq(getmetatable(with), HandSmeltResourceSource)
    T.eq(without, nil)
  end)
end)
