local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

local function top(machine) return Fakes.goals(machine)[1] end

-- A production block of `template` on a patch of `ore` at tiles x..x+3, 0..1, its
-- buildings standing (no fuel), registered with player 1's resource manager.
local function built(template, ore, x)
  Lab.patch(ore, x, 0, x + 3, 1)
  local production_block = template:instantiate()
  for _, building in ipairs(production_block.buildings) do
    building.entity = Lab.entity(building.type, { x + building.position.x, building.position.y })
  end
  storage.resource_managers[1]:register_source(ProductionBlockResourceSource:new{ production_block = production_block })
  return production_block
end

local function fuel_all(production_block, count)
  for _, input in ipairs(production_block.inputs) do
    production_block:entity(input.building).get_fuel_inventory().insert{ name = "coal", count = count }
  end
end

T.describe("Waiting on a production block for more than it holds", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("waits only for what the outputs hold, the rest comes next round", function()
    -- refuelling a column of 8 burners asked a pair of coal drills for 94
    -- coal, and the bot stood there for the rest of the game
    local pair = built(BurnerToBurnerBlock, "coal", 0)
    fuel_all(pair, 10)
    T.eq(pair:outputCapacity("coal"), 90, "2 drills x (50 - 5 kept)")
    local tasks = pair:generateTasksForOutput("coal", 94, 94)
    local wait = tasks[#tasks]
    T.same({ getmetatable(wait) == WaitForOutputTask, wait.qty }, { true, 90 }, "wait")
  end)

  T.it("a furnace holds a stack of plates", function()
    local production_block = built(BurnerToFurnaceBlock, "iron-ore", 0)
    T.eq(production_block:outputCapacity("iron-plate"), 100, "one result slot")
  end)
end)

T.describe("A production block the bot just failed to walk to", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("isn't a source for a minute", function()
    local production_block = built(BurnerToFurnaceBlock, "iron-ore", 0)
    local manager = storage.resource_managers[1]
    T.truthy(manager:production_block_source("iron-plate", false), "before")
    Unreachable.mark(production_block:entity(1))
    T.eq(manager:production_block_source("iron-plate", false), nil, "just marked")
    for key in pairs(storage.unreachable) do storage.unreachable[key] = game.tick - Unreachable.BUILDING_TICKS - 1 end
    T.truthy(manager:production_block_source("iron-plate", false), "a minute later")
  end)

  T.it("isn't walked to for its output", function()
    local production_block = built(BurnerToFurnaceBlock, "iron-ore", 0)
    production_block:entity(2).get_output_inventory().insert{ name = "iron-plate", count = 10 }
    Unreachable.mark(production_block:entity(2))
    local player = Fakes.player{ surface = Lab.surface(), can_reach = function() return false end }
    local machine = GoalMachine:new()
    local task = CollectProductionBlockOutputTask:new{ production_block = production_block, type = "iron-plate", qty = 10 }
    machine:pushSingle(task)
    task:tick{ player = player, machine = machine }
    T.truthy(task:achieved{ player = player }, "done, the gather task looks elsewhere")
    T.eq(top(machine), task, "no walk pushed")
  end)
end)

