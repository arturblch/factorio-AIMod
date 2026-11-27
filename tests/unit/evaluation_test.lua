local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

local function m(name) return ModuleLibrary.get(name) end

T.describe("Evaluation: the parts", function()
  T.it("adds up milestones, what was invested and used, surplus, idle and shortage", function()
    local r = Evaluation.summary(
      { { name = "power", minute = 8 }, { name = "automation", minute = 12 }, { name = "electric-mining-drill" } },
      30,
      { ["iron-plate"] = 3000, ["copper-plate"] = 1000, stone = 600 },
      { ["iron-plate"] = 300, ["copper-plate"] = 0, stone = 900 },
      { working = 60, ["no fuel"] = 25, ["output full"] = 15 },
      { stone = 2, ["iron-plate"] = 1.5 },
      { ["iron-plate"] = 240, stone = 360, coal = 1000 })
    T.same({ r.reached, r.of }, { 2, 3 }, "two of three")
    T.near(r.minutes, 8 + 12 + 30, 1e-9, "the one not reached counts as the whole run")
    T.near(r.invested, (240 + 360) / 30, 1e-9, "invested a minute, plates and stone only")
    T.same({ r.invested_items["iron-plate"], r.invested_items["copper-plate"] }, { 8, 0 }, "by item")
    -- stone used beyond what was made (from the start kit) counts as made
    T.near(r.used, (300 + 0 + 600) / 30, 1e-9, "used a minute")
    T.near(r.used_items["iron-plate"], 10, 1e-9, "iron a minute")
    -- surplus: what was made and not invested (used counts gears lying in a chest)
    T.near(r.surplus, (4600 - 240 - 360) / 4600, 1e-9, "surplus")
    T.same({ r.surplus_items["iron-plate"], r.surplus_items["copper-plate"], r.surplus_items.stone }, { 0.92, 1, 0.4 }, "by item")
    local by_use = Evaluation.summary({}, 30, { stone = 600 }, { stone = 900 }, {}, {})
    T.near(by_use.surplus, 0, 1e-9, "with nothing invested given: by what was used, as before")
    T.near(r.idle, 0.25, 1e-9, "idle drills: a full output isn't idle")
    T.same(r.idle_reasons, { ["no fuel"] = 0.25, ["output full"] = 0.15 }, "why")
    T.near(r.short, 3.5, 1e-9, "bot short")
    local line = Evaluation.line(r)
    T.truthy(line:find("milestones 2 of 3", 1, true) and line:find("electric-mining-drill -", 1, true), line)
    T.truthy(line:find("invested 20.0/min (iron-plate 8.0, copper-plate 0.0, stone 12.0)", 1, true), line)
    T.truthy(Evaluation.key(r):find("reached=2 of=3 minutes=50.00 invested=20.00 used=30.00", 1, true), Evaluation.key(r))
  end)

  T.it("compares milestones first, within a share of their minutes, then what was invested, then surplus and idle", function()
    local base = { reached = 3, minutes = 40, invested = 30, used = 30, surplus = 0.5, idle = 0.2 }
    local function with(changes)
      local r = {}
      for k, v in pairs(base) do r[k] = v end
      for k, v in pairs(changes) do r[k] = v end
      return r
    end
    T.truthy(Evaluation.better(with{ reached = 4, minutes = 90 }, base), "more milestones")
    T.truthy(Evaluation.better(with{ minutes = 37, invested = 1 }, base), "sooner by more than the share")
    T.truthy(Evaluation.better(with{ minutes = 41.5, invested = 40 }, base), "within the share: more invested")
    T.falsy(Evaluation.better(with{ minutes = 41.5, used = 90 }, base), "used isn't compared")
    T.truthy(Evaluation.better(with{ invested = 30.3, surplus = 0.4 }, base), "near even again: less surplus")
    T.truthy(Evaluation.better(with{ idle = 0.1 }, base), "then less idle")
    T.falsy(Evaluation.better(base, base), "not better than itself")
  end)

  T.it("counts the research at the raw cost of its packs, the one under way as far as it has come", function()
    local pack = { { name = "automation-science-pack", amount = 1 } }
    local force = { technologies = {
      a = { researched = true, research_unit_ingredients = pack, research_unit_count = 10 },
      b = { researched = true, research_unit_ingredients = {}, research_unit_count = 0 },
      c = { researched = false, research_unit_ingredients = pack, research_unit_count = 50 },
    } }
    force.current_research, force.research_progress = force.technologies.c, 0.2
    local total = Evaluation.research(force, { stone = 5 })
    -- a red pack: a copper plate and a gear (two iron plates)
    T.same(total, { stone = 5, ["iron-plate"] = 2 * (10 + 10), ["copper-plate"] = 10 + 10 }, "a and a fifth of c; triggers nothing")
  end)
end)

T.describe("Evaluation: watching the base", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.evaluation = nil
  end)

  T.it("sorts the drills by why they stand", function()
    local s = defines.entity_status
    local module = m("CoalRing4"):instantiate()
    local statuses = { s.working, s.no_fuel, s.waiting_for_space_in_destination, s.no_minable_resources }
    local i = 0
    for _, building in ipairs(module.buildings) do
      i = i + 1
      building.entity = { valid = true, type = "mining-drill", status = statuses[i] }
    end
    T.same(Evaluation.drills({ module }), { working = 1, ["no fuel"] = 1, ["output full"] = 1, ["ore gone"] = 1 }, "categories")
  end)

  T.it("notes when a milestone is reached, once", function()
    local player = Fakes.player{ surface = Lab.surface() }
    Evaluation.look(player)
    local names = storage.evaluation[1].names
    T.same({ names[1], names[2] }, { "power", "science" }, "the modules first")
    T.truthy(#names >= 4, "then the research: " .. table.concat(names, ", "))
    T.eq(storage.evaluation[1].milestones.power, nil, "no power yet")
    local sources = storage.resource_managers[1].sources
    sources[#sources + 1] = { module = { name = "SteamPower", power = true, buildings = {}, outputs = {} }, is_valid = function() return true end }
    Evaluation.look(player)
    local at = storage.evaluation[1].milestones.power
    T.eq(at, game.tick, "power now")
    Evaluation.look(player)
    T.eq(storage.evaluation[1].milestones.power, at, "kept")
    local report = Evaluation.report(player)
    T.same({ report.reached, report.milestones[1].minute }, { 1, 0 }, "in the report")
  end)

  T.it("counts the buildings of the force at what they are crafted from", function()
    local force = game.forces.player
    local before = Evaluation.invested(force)
    Lab.entity("burner-mining-drill", { 0, 0 })
    Lab.entity("stone-furnace", { 4, 0 })
    local after = Evaluation.invested(force)
    -- a burner drill: 3 gears, 3 plates and a stone furnace (5 stone)
    T.near((after["iron-plate"] or 0) - (before["iron-plate"] or 0), 9, 1e-9, "iron")
    T.near((after.stone or 0) - (before.stone or 0), 10, 1e-9, "stone")
    T.near((after["copper-plate"] or 0) - (before["copper-plate"] or 0), 0, 1e-9, "no copper")
  end)
end)
