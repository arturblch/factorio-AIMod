local T = require 'tests/lib/testing'
require 'util/stage_check'

T.describe("Stage check", function()
  local reports
  local function report(name)
    reports = reports or StageCheck.run()
    for _, r in ipairs(reports) do
      if r.name == name then return r end
    end
  end

  T.it("logs where every stage stands", function()
    for _, stage in ipairs(StageCheck.STAGES) do
      for _, line in ipairs(StageCheck.lines(report(stage.name))) do log("[unit] " .. line) end
    end
  end)

  -- the gate: no build order for a stage the mod lacks something for
  T.it("finds nothing missing for a stage that has a build order", function()
    for _, stage in ipairs(StageCheck.STAGES) do
      if stage.order then
        T.same(report(stage.name).missing, {}, stage.name)
      end
    end
  end)

  T.it("has each stage's order research its milestone", function()
    for _, stage in ipairs(StageCheck.STAGES) do
      local order = stage.order and BuildOrderTask.ORDERS[stage.order]
      if order then
        local researched = {}
        for _, name in ipairs(order.research or BuildOrderTask.RESEARCH) do researched[name] = true end
        T.truthy(researched[stage.name], stage.name)
      end
    end
  end)

  T.it("follows the solver's milestones, each stage taking what no earlier one did", function()
    T.same(report("automation").technologies,
      { "steam-power", "electronics", "automation-science-pack", "automation" })
    T.eq(StageCheck.STAGES[#StageCheck.STAGES].name, "rocket-silo")
    local total = 0
    for _, stage in ipairs(StageCheck.STAGES) do total = total + #report(stage.name).technologies end
    -- what the replay researched up to the silo, optional technologies with it
    T.eq(total, 64)
  end)

  T.it("has the solver's buildings in the order that plays a stage", function()
    local checked = 0
    for _, stage in ipairs(StageCheck.STAGES) do
      if stage.order then
        local has = StageCheck.counts(stage.order)
        for key, wanted in pairs(stage.need) do
          if not (stage.short or {})[key] then
            T.truthy(has[key] >= wanted, stage.name .. ": " .. has[key] .. " of " .. wanted .. " " .. key)
          end
        end
        checked = checked + 1
      end
    end
    T.eq(checked, 5)
  end)

  -- the plan's burner part, which the mod has block for block
  T.it("counts the burner drills and furnaces of the replay order as the plan's", function()
    local has = StageCheck.counts("replay")
    T.same({ has.iron, has.copper, has.coal, has.stone, has.furnaces, has.red },
      { 17, 8, 24, 4, 25, 3 })
  end)

  T.it("has the make-up of every block of the solver's plans", function()
    for _, milestone in ipairs(StageCheck.MILESTONES) do
      for name in pairs(milestone.blocks or {}) do
        T.truthy(StageCheck.BLOCKS[name], milestone.tech .. ": " .. name)
      end
    end
    for name, block in pairs(StageCheck.BLOCKS) do
      for part in pairs(block.parts) do
        T.truthy(prototypes.entity[part] or prototypes.item[part], name .. ": " .. part)
      end
    end
  end)

  T.it("says what the bot lacks to build a block of the plans", function()
    T.same(StageCheck.block_needs("burner_iron"), {})
    T.same(StageCheck.block_needs("iron_mine"), { "belts between blocks" })
    T.same(StageCheck.block_needs("oil_refinery"), { "belts between blocks", "fast belts", "fluids" })
    T.same(StageCheck.block_needs("iron_smelter_early"), { "belts between blocks" })
  end)

  T.it("says where an item comes from", function()
    local unlocked = { ["iron-plate"] = true, ["iron-gear-wheel"] = true, ["steel-plate"] = true,
      ["stone-brick"] = true, ["automation-science-pack"] = true }
    local function source(item) return (StageCheck.source(item, unlocked)) end
    T.same({ source("iron-plate"), source("automation-science-pack"), source("iron-gear-wheel"), source("wood"),
      source("stone-brick"), source("steel-plate") },
      { "module", "machine", "craft", "mine", "smelt", "missing" })
  end)

  T.it("counts the packs and the hand work of the way to oil-gathering", function()
    local oil = report("oil-gathering")
    T.same(oil.packs, { ["automation-science-pack"] = 745, ["logistic-science-pack"] = 685 })
    T.eq(oil.items["inserter"].source, "craft")
    T.eq(oil.items["inserter"].count, 685)
    T.truthy(oil.hand_seconds > 685, "more than a second a pair")
    T.eq(oil.labs, 4)
  end)

  T.it("finds what chemical packs still lack", function()
    local chemical = report("chemical-science-pack")
    T.falsy(chemical.ready)
    local missing = table.concat(chemical.missing, ", ")
    T.truthy(missing:find("trigger mine%-entity of oil%-processing"), missing)
  end)
end)
