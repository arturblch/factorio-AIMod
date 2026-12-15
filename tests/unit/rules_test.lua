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
