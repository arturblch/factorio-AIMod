local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- A module source stand-in.
local function fake_module_source(type, has_output)
  local source = { fake = true }
  function source:is_valid() return true end
  function source:provides_type(t) return t == type end
  function source:has_output(t) return has_output end
  return source
end

T.describe("ResourceManager", function()
  local manager, player
  T.before_each(function()
    Lab.reset()
    manager = ResourceManager:new()
    player = Fakes.player{ surface = Lab.surface(), position = { x = 0.5, y = 0.5 } }
  end)

  T.it("picks the nearest thing that drops the item", function()
    Lab.ore("coal", 10, 0)
    local rock = Lab.entity("huge-rock", { 5.5, 0.5 }, "neutral")
    local source = manager:best_resource_source(player, "coal")
    T.eq(getmetatable(source), TreeResourceSource, "source class")
    T.eq(source.entity, rock, "entity")
  end)

  T.it("mines ore when it is the nearest", function()
    Lab.ore("stone", 3, 0)
    local source = manager:best_resource_source(player, "stone")
    T.eq(getmetatable(source), GroundResourceSource, "source class")
    T.eq(source.entity.position.x, 3.5, "x")
  end)

  T.it("finds ore further than the first search radius", function()
    Lab.ore("iron-ore", 35, 0)
    local source = manager:best_resource_source(player, "iron-ore")
    T.truthy(source, "source")
    T.eq(source.entity.position.x, 35.5, "x")
  end)

  T.it("skips targets the bot couldn't get to", function()
    Lab.ore("coal", 10, 0)
    Unreachable.mark(Lab.entity("huge-rock", { 5.5, 0.5 }, "neutral"))
    local source = manager:best_resource_source(player, "coal")
    T.eq(getmetatable(source), GroundResourceSource, "source class")
  end)

  T.it("skips ore under our own buildings", function()
    Lab.ore("stone", 3, 0)
    Lab.entity("stone-furnace", { 4, 1 }) -- covers tiles 3..4 x 0..1
    Lab.ore("stone", 8, 0)
    local source = manager:best_resource_source(player, "stone")
    T.eq(source.entity.position.x, 8.5, "x")
  end)

  T.it("prefers a module with the item ready over the map", function()
    Lab.ore("coal", 2, 0)
    local module_source = fake_module_source("coal", true)
    manager:register_source(module_source)
    T.eq(manager:best_resource_source(player, "coal"), module_source, "source")
  end)

  T.it("takes the nearest module that holds enough, else the one holding the most", function()
    local function holding(count, x)
      local source = fake_module_source("iron-plate", count > 0)
      source.module = {
        outputCount = function(self, t) return count end,
        entity = function(self, i) return { position = { x = x, y = 0 } } end,
      }
      return source
    end
    local first, far, near = holding(2, 10), holding(300, 30), holding(80, 5)
    for _, source in ipairs({ first, far, near }) do manager:register_source(source) end
    T.eq(manager:module_source("iron-plate", true, player, 50), near, "the nearest with 50")
    T.eq(manager:module_source("iron-plate", true, player, 200), far, "the only one with 200")
    T.eq(manager:module_source("iron-plate", true, player, 500), far, "none has 500: the most")
    T.eq(manager:module_source("iron-plate", true), first, "without a player: the first, as before")
    T.eq(manager:best_resource_source(player, "iron-plate", false, nil, 50), near, "the gather asks for what it lacks")
  end)

  T.it("takes what it can hand-craft from a module only when it holds all that is lacking", function()
    -- a mall with a few gears: waiting there for the rest kept the bot standing to the end of the run
    local function mall(count)
      local source = fake_module_source("iron-gear-wheel", count > 0)
      source.module = {
        outputCount = function(self, t) return count end,
        entity = function(self, i) return { position = { x = 5, y = 0 } } end,
      }
      return source
    end
    local few = mall(5)
    manager:register_source(few)
    T.eq(getmetatable(manager:best_resource_source(player, "iron-gear-wheel", false, nil, 50)), CraftResourceSource,
      "5 of 50: crafted by hand")
    local plenty = mall(60)
    manager:register_source(plenty)
    T.eq(manager:best_resource_source(player, "iron-gear-wheel", false, nil, 50), plenty, "60 of 50: taken from the mall")
  end)

  T.it("hand-crafts what can't be found on the map", function()
    T.eq(getmetatable(manager:best_resource_source(player, "stone-furnace")), CraftResourceSource, "source class")
  end)

  T.it("uses a module that still has to produce as the last resort", function()
    local module_source = fake_module_source("iron-plate", false)
    manager:register_source(module_source)
    T.eq(manager:best_resource_source(player, "iron-plate"), module_source, "source")
  end)

  T.it("builds a module for what only a module makes", function()
    local source = manager:best_resource_source(player, "iron-plate")
    T.eq(getmetatable(source), BuildModuleResourceSource, "source class")
    T.eq(source.module, BurnerToFurnaceModule, "module")
    T.eq(manager:best_resource_source(player, "stone-brick").module, BurnerToFurnaceStoneModule, "bricks")
    local machine = GoalMachine:new()
    T.truthy(manager:get_resources(player, "iron-plate", 10, machine), "get_resources")
    T.eq(getmetatable(machine.goals.current), BuildModuleTask, "pushed")
    T.eq(machine.goals.current.module, BurnerToFurnaceModule, "the iron module")
  end)

  T.it("starts no module for an optional gather", function()
    T.eq(manager:best_resource_source(player, "iron-plate", true), nil, "source")
    T.falsy(manager:get_resources(player, "iron-plate", 10, GoalMachine:new(), true), "get_resources")
  end)

  T.it("starts no module the bot gave up on: smelts by hand instead", function()
    storage.failed_goals = { [1] = { "IronColumn4", "BurnerToFurnace" } }
    T.eq(getmetatable(manager:best_resource_source(player, "iron-plate")), HandSmeltResourceSource, "source")
    T.eq(manager:best_resource_source(player, "wood"), nil, "nothing smelts into wood, and no tree here")
  end)
end)
