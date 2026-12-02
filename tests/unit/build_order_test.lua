local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

T.describe("Build orders", function()
  local order = { "A", "B", "A" }
  local function any() return true end

  T.it("takes the first entry not started that may be built", function()
    T.eq(BuildOrderTask.next(order, {}, any), 1, "the first")
    T.eq(BuildOrderTask.next(order, { true }, any), 2, "the next")
    T.eq(BuildOrderTask.next(order, {}, function(name) return name ~= "A" end), 2, "passing over one that waits")
    T.eq(BuildOrderTask.next(order, { true, true, true }, any), nil, "all started")
  end)

  T.it("names only blueprints of the library, and milestones of the solver's", function()
    local known = {}
    for _, milestone in ipairs(StageCheck.MILESTONES) do known[milestone.tech] = true end
    for name, chain in pairs(BuildOrderTask.ORDERS) do
      for i, section in ipairs(chain) do
        T.truthy(known[section.milestone], name .. ": milestone " .. section.milestone)
        for j, blueprint in ipairs(section.build) do
          T.truthy(ProductionBlockLibrary.get(blueprint), name .. " " .. section.milestone .. ": " .. blueprint)
        end
      end
    end
  end)

  T.it("builds the sections of the chain up to the milestone, all of them past its end", function()
    local first = BuildOrderTask.queue("replay", "automation")
    local more = BuildOrderTask.queue("replay", "electric-mining-drill")
    local all = BuildOrderTask.queue("replay", "oil-gathering")
    T.eq(first[1], "BurnerToFurnace")
    T.eq(#more - #first, 3, "the red science machines")
    T.same(BuildOrderTask.queue("replay", "rocket-silo"), all)
    T.eq(all[#all], "ScienceStation")
  end)

  T.it("researches what leads to a milestone, the earlier ones first", function()
    local research = BuildOrderTask.research_until("steel-processing")
    T.eq(research[1], "steam-power")
    T.eq(research[#research], "steel-processing")
    T.eq(research[4], "automation")
  end)
end)

T.describe("Coal and a full inventory", function()
  local production_block, drills
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    Lab.patch("coal", 0, 0, 3, 1)
    production_block = BurnerToBurnerBlock:instantiate()
    drills = {}
    for i, building in ipairs(production_block.buildings) do
      building.entity = Lab.entity(building.type, { building.position.x, building.position.y })
      building.entity.get_fuel_inventory().insert{ name = "coal", count = 50 }
      drills[i] = building.entity
    end
    storage.resource_managers[1]:register_source(ProductionBlockResourceSource:new{ production_block = production_block })
  end)

  -- one stack of coal, and `empty` free slots
  local function player(empty)
    return Fakes.player{ surface = Lab.surface(), slots = 1 + empty, items = { coal = 50 } }
  end

  T.it("is taken only while the free slots stay free", function()
    T.eq(BuildOrderTask.upkeep(player(Pickup.FREE_SLOTS)), nil, "left in the production block")
    local task = BuildOrderTask.upkeep(player(Pickup.FREE_SLOTS + 1))[1]
    T.eq(task.qty, 95, "what the drill spares, into the one slot over")
    local all = CollectProductionBlockOutputTask:new{ production_block = production_block, type = "coal", qty = 1000, all = true }
    local bot = player(Pickup.FREE_SLOTS + 1)
    all:tick{ player = bot, machine = GoalMachine:new() }
    T.eq(bot.get_main_inventory().get_item_count("coal"), 100, "a stack more, not all 90")
  end)

  T.it("a collect with no room gives up after one try at making some", function()
    local bot = player(0)
    local goals = GoalMachine:new()
    local task = CollectProductionBlockOutputTask:new{ production_block = production_block, type = "coal", qty = 100 }
    goals:pushSingle(task)
    task:tick{ player = bot, machine = goals }
    T.eq(getmetatable(Fakes.goals(goals)[1]), MakeRoomTask, "makes room first")
    T.falsy(task:achieved{ player = bot })
    task:tick{ player = bot, machine = goals }
    T.truthy(task:achieved{ player = bot }, "then ends")
  end)
end)

T.describe("BuildOrderTask.step", function()
  local ORDER = { "BurnerToFurnace", "SteamPower", "IronColumn4", "RedScience", "CoalRing4" }
  local PACK = "automation-science-pack"
  local player, saved

  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    player = Fakes.player{ surface = Lab.surface() }
    saved = {}
  end)

  local function researched(names)
    for _, name in ipairs(names) do
      local tech = game.forces.player.technologies[name]
      saved[name] = tech.researched
      tech.researched = true
    end
  end

  local function restore()
    game.forces.player.cancel_current_research()
    game.forces.player.research_queue = {}
    for name, value in pairs(saved) do game.forces.player.technologies[name].researched = value end
  end

  -- a production block of ours that counts as built and working
  local function have(name, extra)
    local production_block = { name = name }
    for k, v in pairs(extra or {}) do production_block[k] = v end
    local sources = storage.resource_managers[1].sources
    sources[#sources + 1] = { production_block = production_block, is_valid = function() return true end }
  end

  local function step(taken)
    local tasks = BuildOrderTask.step(player, ORDER, taken)
    local task = tasks and tasks[1]
    if not task then return tasks and "wait" or "through" end
    return (getmetatable(task) == BuildProductionBlockTask and ("build " .. task.production_block.name)) or
      (getmetatable(task) == ResearchTask and ("research " .. task.tech)) or "?"
  end

  T.it("builds in order, the power production block before any research", function()
    local taken = {}
    local first, second, third = step(taken), step(taken), step(taken)
    T.same({ first, second, third }, { "build BurnerToFurnace", "build SteamPower", "build IronColumn4" })
    T.same(taken, { true, true, true }, "remembered")
  end)

  T.it("researches before the next production block once power stands, passing a locked one over", function()
    researched({ "steam-power", "electronics", "automation-science-pack" })
    have("SteamPower", { power = true })
    Lab.entity("lab", { 3, 3 })
    local research = step({ true, true })
    local without = BuildOrderTask.next_research(player)
    restore()
    T.eq(without, "automation", "automation comes first")
    T.eq(research, "research automation", "no science production block can be built yet")
  end)

  T.it("goes on to the science production block before researching with its packs", function()
    researched({ "steam-power", "electronics", "automation-science-pack", "automation" })
    have("SteamPower", { power = true })
    Lab.entity("lab", { 3, 3 })
    local taken = { true, true }
    local before, production_block = step(taken), step(taken)
    have("RedScience", { powered = true, packs = { PACK } })
    local after = step(taken)
    restore()
    T.same({ before, production_block, after }, { "build IronColumn4", "build RedScience", "research electric-mining-drill" })
  end)

  T.it("passes over a production block it gave up on", function()
    storage.failed_goals = { [1] = { "BurnerToFurnace" } }
    T.eq(step({}), "build SteamPower")
  end)

  T.it("is through once everything is started and researched", function()
    researched(BuildOrderTask.roadmap(game.forces.player, BuildOrderTask.RESEARCH))
    local result = step({ true, true, true, true, true })
    restore()
    T.eq(result, "through")
  end)
end)
