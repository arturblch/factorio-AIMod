local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'

T.describe("Feeding assembling machines", function()
  local player, held
  local function machine(plates)
    return { valid = true, is_crafting = function() return false end, get_item_count = function() return plates end }
  end
  local function source(product, plates)
    local entity = machine(plates)
    local blueprint = {
      name = product, outputs = { { type = product } },
      inputs = { { building = 1, type = "iron-plate", slot = "input" } },
      buildings = { { type = "assembling-machine-1" } },
      entity = function() return entity end,
    }
    return { blueprint = blueprint, is_valid = function() return true end }
  end

  T.before_each(function()
    player = Fakes.player()
    storage.resource_managers = { [player.index] = { sources = {} } }
  end)

  T.it("feeds a gear assembler below the low level, up to the amount", function()
    storage.resource_managers[player.index].sources = { source("iron-gear-wheel", 2) }
    local tasks = FeedAssemblers:run({ player = player })
    T.eq(#tasks, 1)
    T.same({ tasks[1].item, tasks[1].amount }, { "iron-plate", FeedAssemblers.levels.amount })
  end)

  T.it("leaves one that holds enough, and one whose product nothing uses", function()
    storage.resource_managers[player.index].sources = { source("iron-gear-wheel", 9), source("copper-cable", 0) }
    T.eq(FeedAssemblers:run({ player = player }), nil)
  end)

  T.it("feeds what a belt brings only while no line brings it", function()
    local function run(joined, plates)
      local one = source("iron-gear-wheel", plates)
      one.blueprint.takes, one.blueprint.inputs[1].line = "iron-plate", true
      storage.resource_managers[player.index].sources = { one }
      local fed = ConnectBelts.fed
      ConnectBelts.fed = function() return joined end
      local tasks = FeedAssemblers:run({ player = player })
      ConnectBelts.fed = fed
      return tasks
    end
    T.eq(#run(false, 0), 1, "no line yet")
    T.eq(#run(true, 0), 1, "a line joins the head but no plates have come: still carried")
    T.eq(run(true, 2), nil, "the line brings them")
  end)

  T.it("applies only while a gear assembler stands", function()
    T.falsy(FeedAssemblers.when(player), "none")
    storage.resource_managers[player.index].sources = { source("iron-gear-wheel", 0) }
    T.truthy(FeedAssemblers.when(player), "one")
  end)
end)
