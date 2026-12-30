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
    local first = MilestoneGoalTask.queue("base", "automation")
    local more = MilestoneGoalTask.queue("base", "electric-mining-drill")
    local oil = MilestoneGoalTask.queue("base", "oil-gathering")
    local all = MilestoneGoalTask.queue("base", "chemical-science-pack")
    T.eq(first[1], "BurnerToFurnace")
    T.eq(#more - #first, 5, "the mall of two gear machines, the red science machines and the steam row")
    local silo = MilestoneGoalTask.queue("base", "rocket-silo")
    local blue = MilestoneGoalTask.queue("base", "processing-unit")
    T.eq(blue[#all + 1], "BlueScienceLine2", "what waits for the milestone itself is of the next phase")
    local past = {}
    for i = #blue + 1, #silo do past[#past + 1] = silo[i] end
    T.same(past, { "Refinery", "AdvCircuitModules", "AdvCircuitModules", "ModuleLine", "SteelFurnaceLine",
      "SteamPowerRow8", "StoneDrills", "BrickSmelter", "ProductionScienceLine", "LowDensityLine",
      "AcidPlant", "ProcessorLine", "BatteryPlant", "WaterPort", "LubricantRefinery" },
      "past the first blue research: production science and what it needs first, and nothing else")
    local built = {}
    for _, name in ipairs(oil) do built[name] = (built[name] or 0) + 1 end
    T.truthy(built.GreenScienceColumn and built.SteelSmelter, "green science, and the steel the pumpjack is made of")
    T.eq(built.Pumpjack, nil, "it waits for oil-gathering")
  end)

  T.it("lists the stages up to the milestone, each with its blueprints", function()
    local stages = MilestoneGoalTask.stages("base", "electric-mining-drill")
    T.eq(stages[1].id, "R01")
    T.eq(stages[1].build[1], "BurnerToFurnace")
    T.eq(stages[#stages].id, "R13", "the research after the machines that make its packs")
    local research
    for _, stage in ipairs(stages) do if stage.id == "R13" then research = stage end end
    T.same(research.research, { "electric-mining-drill" }, "a research stage")
    T.same(research.build, {}, "with nothing to build")
    T.eq(research.milestone, "electric-mining-drill")
    local seen = {}
    for _, stage in ipairs(MilestoneGoalTask.stages("base", "oil-gathering")) do
      if stage.id then
        T.falsy(seen[stage.id], stage.id .. " is listed once")
        seen[stage.id] = true
      end
    end
  end)

  T.it("tells the plan which stages are placed last (on_top): production science, its bricks, the low density structures, the processing units, the batteries and the lubricant alone", function()
    local late = {}
    for _, stage in ipairs(MilestoneGoalTask.stages("base")) do if stage.on_top then late[#late + 1] = stage.key end end
    T.same(late, { "bricks", "production", "structures", "processors", "batteries", "lubricant" })
  end)

  T.it("researches what leads to a milestone, the earlier ones first", function()
    local research = MilestoneGoalTask.research_until("steel-processing")
    T.eq(research[1], "steam-power")
    T.eq(research[4], "automation")
    T.same({ research[#research - 2], research[#research - 1], research[#research] }, { "steel-processing", "gun-turret", "military" },
      "then what the replay researches and nothing of ours needs")
    T.same(MilestoneGoalTask.research_of("steel-processing"), { "logistics", "steel-processing" })
  end)
end)

-- blueprints/orders.lua is written by tools/make-order.js from blueprints/base.lua (docs/build-order.md). Here it is held
-- against the game's own prototypes, not against the tool: that an order is one that can be carried out.
T.describe("The order as a graph", function()
  local BASE = require 'blueprints/base'

  -- every stage of `plan` in the order played
  local function all(plan) return MilestoneGoalTask.stages(plan, nil) end

  local function with_prerequisites(name, into)
    if into[name] then return end
    into[name] = true
    for prerequisite in pairs(prototypes.technology[name].prerequisites) do with_prerequisites(prerequisite, into) end
  end

  T.it("has every stage after the stages it needs", function()
    for plan in pairs(BASE) do
      local before = {}
      for _, stage in ipairs(all(plan)) do
        for _, key in ipairs(stage.needs and stage.needs.stages or {}) do
          T.truthy(before[key], stage.key .. " needs " .. key .. ", which is not before it")
        end
        T.falsy(before[stage.key], stage.key .. " is listed once")
        before[stage.key] = true
      end
    end
  end)

  -- (seed 4, 2026-12-23: the engine lines stood 23 minutes without iron, which comes through the red circuit line)
  T.it("has the blocks on one line of belts wait for each other, and a copy for the first to work", function()
    for plan, base in pairs(BASE) do
      local waits, stages = {}, all(plan)
      for _, stage in ipairs(stages) do
        waits[stage.key] = {}
        for _, key in ipairs(stage.needs and stage.needs.stages or {}) do
          waits[stage.key][key] = true
          for other in pairs(waits[key]) do waits[stage.key][other] = true end
        end
      end
      for _, line in ipairs(base.lines) do
        local on, last = {}, nil
        for _, unit in ipairs(line.units) do on[unit] = true end
        for _, stage in ipairs(stages) do
          if on[(stage.key:gsub("%-%d+$", ""))] then
            if last then T.truthy(waits[stage.key][last], stage.key .. " waits for " .. last) end
            last = stage.key
          end
        end
        T.truthy(last, "a line of blocks that are built")
      end
      for _, unit in ipairs(base.kit) do
        if unit.proven then
          local seen = false
          for _, stage in ipairs(stages) do
            if stage.key:gsub("%-%d+$", "") == unit.key then
              if seen then T.truthy(stage.needs.made and stage.needs.made[unit.item], stage.key .. " waits for a product") end
              if not seen and #stage.build > 1 then T.truthy(stage.proof and stage.proof[unit.item], stage.key .. " proves its first copy") end
              seen = true
            end
          end
          T.truthy(seen, unit.key)
        end
      end
    end
  end)

  T.it("waits for the research that unlocks what a stage builds", function()
    -- what a recipe is unlocked by; those a craft unlocks the bot does itself when it needs them
    local unlocks, crafted = {}, {}
    for name, tech in pairs(prototypes.technology) do
      for _, effect in ipairs(tech.effects) do
        if effect.type == "unlock-recipe" then
          unlocks[effect.recipe] = unlocks[effect.recipe] or {}
          table.insert(unlocks[effect.recipe], name)
        end
      end
      if tech.research_trigger and tech.research_trigger.type == "craft-item" then crafted[name] = true end
    end
    for plan in pairs(BASE) do
      local known = {} -- [stage key] = the technologies researched for sure once it is started
      for _, stage in ipairs(all(plan)) do
        local have = {}
        for _, tech in ipairs(stage.needs and stage.needs.researched or {}) do with_prerequisites(tech, have) end
        for _, key in ipairs(stage.needs and stage.needs.stages or {}) do
          for tech in pairs(known[key]) do have[tech] = true end
        end
        known[stage.key] = have
        local function unlocked(recipe, what)
          if not prototypes.recipe[recipe] or prototypes.recipe[recipe].enabled then return end
          for _, tech in ipairs(unlocks[recipe] or {}) do
            if have[tech] or crafted[tech] then return end
          end
          T.truthy(false, stage.key .. ": " .. what .. " " .. recipe .. " is not unlocked by what it waits for")
        end
        for _, list in ipairs({ stage.build, stage.fill or {} }) do
          for _, name in ipairs(list) do
            for _, building in ipairs(BlueprintLibrary.get(name).buildings) do
              unlocked(building.type, "the building")
              if building.recipe then unlocked(building.recipe, "the recipe") end
            end
          end
        end
      end
    end
  end)

  T.it("researches each technology once, after its prerequisites, its milestone among them", function()
    for plan in pairs(BASE) do
      local done = {}
      for _, section in ipairs(MilestoneGoalTask.ORDERS[plan]) do
        for _, name in ipairs(section.research) do
          T.falsy(done[name], name .. " once")
          for prerequisite in pairs(prototypes.technology[name].prerequisites) do
            T.truthy(done[prerequisite], name .. " before its prerequisite " .. prerequisite)
          end
          done[name] = true
        end
        T.truthy(done[section.milestone], section.milestone)
      end
      for _, section in ipairs(MilestoneGoalTask.ORDERS[plan]) do
        for _, name in ipairs(section.spare or {}) do T.falsy(done[name], name .. " is needed, not spare") end
      end
    end
  end)

  T.it("builds what blueprints/base.lua says, no more and no less", function()
    for plan, base in pairs(BASE) do
      T.eq(#MilestoneGoalTask.ORDERS[plan], #base.start + #base.goals, plan)
      for i, goal in ipairs(base.goals) do
        local section = MilestoneGoalTask.ORDERS[plan][#base.start + i]
        T.eq(section.milestone, goal.milestone)
        if not goal.rate then
          T.eq(#section.stages, #(goal.stages or {}), goal.milestone .. " has no rate: nothing is built for it but its own stages")
        end
        local own, built = {}, {}
        for _, stage in ipairs(goal.stages or {}) do own[stage.key] = stage end
        for _, stage in ipairs(section.stages) do built[stage.key] = stage end
        for key, stage in pairs(own) do
          T.truthy(built[key], key .. ", the goal's own")
          T.same({ built[key].build, built[key].fill }, { stage.build, stage.fill }, key)
        end
        -- every other stage is of a unit of the kit, made of its blueprints and nothing else
        for _, stage in ipairs(section.stages) do
          local unit
          for _, u in ipairs(base.kit) do if stage.key == u.key or stage.key:gsub("%-%d+$", "") == u.key then unit = u end end
          if not own[stage.key] and not (stage.research and #stage.research > 0) then
            T.truthy(unit, stage.key .. " is of the kit")
            local names = {}
            for _, name in ipairs(unit.build or unit.fill) do names[name] = true end
            for _, name in ipairs(stage.build or stage.fill) do T.truthy(names[name], stage.key .. ": " .. name) end
          end
        end
      end
      for i, phase in ipairs(base.start) do
        local section, played = MilestoneGoalTask.ORDERS[plan][i], {}
        T.eq(section.milestone, phase.milestone)
        T.eq(#section.stages, #phase.stages, phase.milestone)
        for _, stage in ipairs(section.stages) do played[stage.id or stage.key] = stage end
        for _, stage in ipairs(phase.stages) do
          local key = stage.id or stage.key
          T.truthy(played[key], key)
          T.same({ played[key].build, played[key].fill, played[key].remove }, { stage.build, stage.fill, stage.replaces }, key)
        end
      end
    end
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

  -- the blue packs stay in a chest and get into no lab of the blueprint: with the engine lines waiting for their first
  -- engine the bot took to crafting them and waited for engines for good (seed 4, 2026-12-23)
  T.it("leaves packs a later blueprint puts in a chest to it, and does not craft them", function()
    local force = game.forces.player
    local enabled, names, seen = {}, {}, {}
    for name, recipe in pairs(force.recipes) do enabled[name] = recipe.enabled end
    local function before(name)
      for other in pairs(force.technologies[name].prerequisites) do
        if not seen[other] then seen[other] = true; before(other); names[#names + 1] = other end
      end
    end
    before("processing-unit")
    researched(names)
    have("SteamPower", { power = true })
    have("RedScience", { packs = { PACK, "logistic-science-pack" } })
    local goals = { "processing-unit" }
    local function due(ahead)
      local tasks = MilestoneGoalTask.step(player, {}, {}, goals, ahead)
      return tasks and tasks[1] and tasks[1].tech or tasks and "wait" or "through"
    end
    local ok, err = pcall(function()
      T.eq(due({ "EngineLine", "BlueScienceLine2" }), "wait", "the block ahead makes them")
      T.eq(due({ "EngineLine" }), "processing-unit", "nothing ahead does")
      have("BlueScienceLine2", { outputs = { { type = "chemical-science-pack", building = 1 } } })
      T.eq(due({ "BlueScienceLine2" }), "processing-unit", "one stands: its copy is not waited for")
    end)
    restore()
    for name, value in pairs(enabled) do force.recipes[name].enabled = value end
    if not ok then error(err, 0) end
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
