local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'

-- A stack of a stage task building `build` (none started), with `leaf` on top if given.
local function stack(build, leaf)
  local machine = GoalMachine:new()
  machine:pushSingle(StageTask:new{ id = "R01", build = build, taken = {} })
  if leaf then machine:pushSingle(leaf) end
  return machine
end

T.describe("Precraft: the idle hand-craft queue makes the next blueprint's buildings", function()
  T.before_each(function()
    storage.rules_off = nil
  end)

  T.it("queues the next blueprint's drill, the building others are made of last", function()
    local player = Fakes.player{ items = { ["iron-plate"] = 40, stone = 20 } }
    T.eq(Precraft.now(player, stack({ "BurnerToFurnace" })), "burner-mining-drill")
    T.eq(player.crafted[1].recipe, "burner-mining-drill")
    T.eq(player.crafted[1].count, 1)
  end)

  T.it("leaves what the tasks on the stack want", function()
    local player = Fakes.player{ items = { ["iron-plate"] = 40, stone = 20 } }
    local machine = stack({ "BurnerToFurnace" }, GatherResourceTask:new{ type = "iron-plate", qty = 40 })
    T.eq(Precraft.now(player, machine), "stone-furnace", "no plates to spare: only the furnace, out of stone")
    T.eq(#player.crafted, 1)
  end)

  T.it("takes no furnace of the buildings still to be placed into a drill", function()
    local player = Fakes.player{ items = { ["iron-plate"] = 40, ["stone-furnace"] = 2 } }
    local machine = stack({ "BurnerToFurnace" })
    for i = 1, 2 do
      machine:pushSingle(BuildBuildingTask:new{ type = "stone-furnace", position = { x = i, y = 0 } })
    end
    T.eq(Precraft.reserved(player, machine)["stone-furnace"], 2, "both furnaces kept")
    T.eq(Precraft.now(player, machine), nil, "a drill would take one of them")
  end)

  T.it("crafts nothing the inventory already holds", function()
    local player = Fakes.player{ items = { ["iron-plate"] = 40, ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    T.eq(Precraft.now(player, stack({ "BurnerToFurnace" })), nil)
    T.eq(#player.crafted, 0)
  end)

  T.it("looks no further than a blueprint that can't be crafted yet", function()
    local player = Fakes.player{ items = { ["iron-plate"] = 40, stone = 20 } }
    local recipe = player.force.recipes["assembling-machine-1"]
    local was = recipe.enabled
    recipe.enabled = false
    local upcoming = Precraft.upcoming(player, StageTask:new{ build = { "GearAssembler", "BurnerToFurnace" }, taken = {} })
    recipe.enabled = was
    T.eq(#upcoming, 0)
  end)

  T.it("waits while the queue is busy", function()
    local player = Fakes.player{ items = { ["iron-plate"] = 40, stone = 20 },
      crafting_queue = { { recipe = "iron-gear-wheel", count = 1 } } }
    T.eq(Precraft.now(player, stack({ "BurnerToFurnace" })), nil)
  end)

  T.it("keeps free slots for the stash rule", function()
    local player = Fakes.player{ items = { ["iron-plate"] = 40, stone = 20 }, slots = 10 }
    T.eq(Precraft.now(player, stack({ "BurnerToFurnace" })), nil)
  end)

  T.it("is off with its rule", function()
    local player = Fakes.player{ items = { ["iron-plate"] = 40, stone = 20 } }
    Rules.switch_off(player, { "precraft" })
    T.eq(Precraft.now(player, stack({ "BurnerToFurnace" })), nil)
  end)
end)
