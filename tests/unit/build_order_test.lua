local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

T.describe("Build orders", function()
  local order = { "A", "B", "A" }
  local function any() return true end

  T.it("takes the first entry not started that may be built", function()
    T.eq(MilestoneGoalTask.next(order, {}, any), 1, "the first")
    T.eq(MilestoneGoalTask.next(order, { true }, any), 2, "the next")
    T.eq(MilestoneGoalTask.next(order, {}, function(name) return name ~= "A" end), 2, "passing over one that waits")
    T.eq(MilestoneGoalTask.next(order, { true, true, true }, any), nil, "all started")
  end)

  T.it("names only blueprints of the library, and milestones of the replay's", function()
    local known = {}
    for _, milestone in ipairs(StageCheck.MILESTONES) do known[milestone.tech] = true end
    for name, chain in pairs(MilestoneGoalTask.ORDERS) do
      for i, section in ipairs(chain) do
        T.truthy(known[section.milestone], name .. ": milestone " .. section.milestone)
        for j, stage in ipairs(section.stages) do
          for k, blueprint in ipairs(stage.build or {}) do
            T.truthy(BlueprintLibrary.get(blueprint), name .. " " .. section.milestone .. ": " .. blueprint)
          end
        end
      end
    end
  end)

  T.it("builds the sections of the chain up to the milestone, all of them past its end", function()
    local first = MilestoneGoalTask.queue("replay", "automation")
    local more = MilestoneGoalTask.queue("replay", "electric-mining-drill")
    local oil = MilestoneGoalTask.queue("replay", "oil-gathering")
    local all = MilestoneGoalTask.queue("replay", "chemical-science-pack")
    T.eq(first[1], "BurnerToFurnace")
    T.eq(#more - #first, 8, "the mall of two gear machines, the cable, pipe and red science machines, the labs and the steam row")
    local silo = MilestoneGoalTask.queue("replay", "rocket-silo")
    T.eq(#silo - #all, 12, "past blue science only the lab rows of R129, R157 and R158")
    for i = #all + 1, #silo do T.eq(silo[i], "LabRow") end
    T.same(MilestoneGoalTask.queue("replay", "utility-science-pack")[#all + 3], "LabRow", "R129's three rows are before it")
    T.eq(#MilestoneGoalTask.queue("replay", "utility-science-pack"), #all + 3, "and none of the later ones")
    T.eq(oil[#oil], "Pumpjack")
    T.eq(#all - #oil, 11, "a sulfur plant, four advanced circuit lines, four engine lines, two blue science lines")
    T.eq(all[#all], "BlueScienceLine2")
  end)

  T.it("lists the stages up to the milestone, each with its blueprints", function()
    local stages = MilestoneGoalTask.stages("replay", "electric-mining-drill")
    T.eq(stages[1].id, "R01")
    T.eq(stages[1].build[1], "BurnerToFurnace")
    T.eq(stages[#stages].id, "R19")
    local research
    for _, stage in ipairs(stages) do if stage.id == "R13" then research = stage end end
    T.same(research.research, { "electric-mining-drill" }, "a research stage")
    T.same(research.build, {}, "with nothing to build")
    T.eq(research.milestone, "electric-mining-drill")
    local seen = {}
    for _, stage in ipairs(MilestoneGoalTask.stages("replay", "oil-gathering")) do
      if stage.id then
        T.falsy(seen[stage.id], stage.id .. " is listed once")
        seen[stage.id] = true
      end
    end
  end)

  T.it("researches what leads to a milestone, the earlier ones first", function()
    local research = MilestoneGoalTask.research_until("steel-processing")
    T.eq(research[1], "steam-power")
    T.eq(research[#research], "steel-processing")
    T.eq(research[4], "automation")
  end)
end)

T.describe("Coal and a full inventory", function()
  local blueprint, drills
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    Lab.patch("coal", 0, 0, 3, 1)
    blueprint = BurnerToBurnerBlueprint:instantiate()
    drills = {}
    for i, building in ipairs(blueprint.buildings) do
      building.entity = Lab.entity(building.type, { building.position.x, building.position.y })
      building.entity.get_fuel_inventory().insert{ name = "coal", count = 50 }
      drills[i] = building.entity
    end
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
  end)

  -- one stack of coal, and `empty` free slots
  local function player(empty)
    return Fakes.player{ surface = Lab.surface(), slots = 1 + empty, items = { coal = 50 } }
  end

  T.it("is taken only while the free slots stay free", function()
    T.eq(MilestoneGoalTask.upkeep(player(Pickup.FREE_SLOTS)), nil, "left in the blueprint")
    local task = MilestoneGoalTask.upkeep(player(Pickup.FREE_SLOTS + 1))[1]
    T.eq(task.qty, 95, "what the drill spares, into the one slot over")
    local all = CollectBlueprintOutputTask:new{ blueprint = blueprint, type = "coal", qty = 1000, all = true }
    local bot = player(Pickup.FREE_SLOTS + 1)
    all:tick{ player = bot, machine = GoalMachine:new() }
    T.eq(bot.get_main_inventory().get_item_count("coal"), 100, "a stack more, not all 90")
  end)

  T.it("a collect with no room gives up after one try at making some", function()
    local bot = player(0)
    local goals = GoalMachine:new()
    local task = CollectBlueprintOutputTask:new{ blueprint = blueprint, type = "coal", qty = 100 }
    goals:pushSingle(task)
    task:tick{ player = bot, machine = goals }
    T.eq(getmetatable(Fakes.goals(goals)[1]), MakeRoomTask, "makes room first")
    T.falsy(task:achieved{ player = bot })
    task:tick{ player = bot, machine = goals }
    T.truthy(task:achieved{ player = bot }, "then ends")
  end)
end)

T.describe("MilestoneGoalTask.step", function()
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

  -- a blueprint of ours that counts as built and working
  local function have(name, extra)
    local blueprint = { name = name }
    for k, v in pairs(extra or {}) do blueprint[k] = v end
    local sources = storage.resource_managers[1].sources
    sources[#sources + 1] = { blueprint = blueprint, is_valid = function() return true end }
  end

  local function step(taken)
    local tasks = MilestoneGoalTask.step(player, ORDER, taken)
    local task = tasks and tasks[1]
    if not task then return tasks and "wait" or "through" end
    return (getmetatable(task) == BuildBlueprintTask and ("build " .. task.blueprint.name)) or
      (getmetatable(task) == ResearchTask and ("research " .. task.tech)) or "?"
  end

  T.it("builds in order, the power blueprint before any research", function()
    local taken = {}
    local first, second, third = step(taken), step(taken), step(taken)
    T.same({ first, second, third }, { "build BurnerToFurnace", "build SteamPower", "build IronColumn4" })
    T.same(taken, { true, true, true }, "remembered")
  end)

  T.it("researches before the next blueprint once power stands, passing a locked one over", function()
    researched({ "steam-power", "electronics", "automation-science-pack" })
    have("SteamPower", { power = true })
    Lab.entity("lab", { 3, 3 })
    local research = step({ true, true })
    local without = MilestoneGoalTask.next_research(player)
    restore()
    T.eq(without, "automation", "automation comes first")
    T.eq(research, "research automation", "no science blueprint can be built yet")
  end)

  T.it("goes on to the science blueprint before researching with its packs", function()
    researched({ "steam-power", "electronics", "automation-science-pack", "automation" })
    have("SteamPower", { power = true })
    Lab.entity("lab", { 3, 3 })
    local taken = { true, true }
    local before, blueprint = step(taken), step(taken)
    have("RedScience", { powered = true, packs = { PACK } })
    local after = step(taken)
    restore()
    T.same({ before, blueprint, after }, { "build IronColumn4", "build RedScience", "research electric-mining-drill" })
  end)

  T.it("passes over a blueprint it gave up on", function()
    storage.failed_goals = { [1] = { "BurnerToFurnace" } }
    T.eq(step({}), "build SteamPower")
  end)

  T.it("is through once everything is started and researched", function()
    researched(MilestoneGoalTask.roadmap(game.forces.player, MilestoneGoalTask.RESEARCH))
    local result = step({ true, true, true, true, true })
    restore()
    T.eq(result, "through")
  end)
end)
