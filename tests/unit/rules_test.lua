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
    local production_block = BurnerToBurnerBlock:instantiate()
    for _, building in ipairs(production_block.buildings) do
      building.entity = Lab.entity(building.type, { building.position.x, building.position.y })
    end
    storage.resource_managers[1]:register_source(ProductionBlockResourceSource:new{ production_block = production_block })
    T.same({ before, { Rules.on(player, "refuel"), Rules.on(player, "empty_coal") } },
      { { false, false }, { true, true } })
  end)

  T.it("leave a switched off upkeep rule unasked", function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    Lab.patch("iron-ore", 0, 0, 1, 1) -- a drill the bot feeds itself
    local production_block = BurnerToFurnaceBlock:instantiate()
    for _, building in ipairs(production_block.buildings) do
      building.entity = Lab.entity(building.type, { building.position.x, building.position.y })
    end
    storage.resource_managers[1]:register_source(ProductionBlockResourceSource:new{ production_block = production_block })
    local player = Fakes.player{ surface = Lab.surface(), items = { coal = 5 } }
    T.truthy(BuildOrderTask.upkeep(player), "a refuel round")
    Rules.switch_off(player, { "refuel" })
    T.eq(BuildOrderTask.upkeep(player), nil, "none with the rule off")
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
