local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

T.describe("Rules", function()
  T.it("are all listed by every set, and no others", function()
    local names = {}
    for _, rule in ipairs(Rules.LIST) do
      names[#names + 1] = rule.name
      T.truthy(rule.does, rule.name .. " says what it does")
      T.truthy(rule.run or rule.kind == "switch" and rule.where, rule.name .. " runs, or says where it is asked")
    end
    for set, on in pairs(Rules.SETS) do
      for _, name in ipairs(names) do T.eq(type(on[name]), "boolean", set .. ": " .. name) end
      for name in pairs(on) do T.truthy(Rules.get(name), set .. ": no rule " .. name) end
    end
  end)

  T.it("come in a set every order names right", function()
    for name, order in pairs(BuildOrderTask.ORDERS) do
      T.truthy(Rules.SETS[order.rules or "all"], name)
    end
    T.eq(BuildOrderTask.ORDERS.opening.rules, "opening")
  end)

  T.it("are all on without a set, off by the set or by switching off", function()
    local player = Fakes.player{}
    local all = { Rules.on(player, "research"), Rules.on(player, "pickup") }
    Rules.use(player, "opening")
    local opening = { Rules.on(player, "research"), Rules.on(player, "pickup") }
    Rules.switch_off(player, { "pickup" })
    local off = Rules.on(player, "pickup")
    T.same({ all, opening, off }, { { true, true }, { false, true }, false })
  end)

  T.it("leave a switched off upkeep rule unasked", function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    Lab.patch("iron-ore", 0, 0, 1, 1) -- a drill the bot feeds itself
    local module = BurnerToFurnaceModule:instantiate()
    for _, building in ipairs(module.buildings) do
      building.entity = Lab.entity(building.type, { building.position.x, building.position.y })
    end
    storage.resource_managers[1]:register_source(ModuleResourceSource:new{ module = module })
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
