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

  T.it("has the order's chain name each stage's milestone", function()
    for _, stage in ipairs(StageCheck.STAGES) do
      if stage.order then
        local found
        for _, section in ipairs(MilestoneGoalTask.ORDERS[stage.order]) do
          found = found or section.milestone == stage.name
        end
        T.truthy(found, stage.name)
      end
    end
  end)

  T.it("follows the replay's milestones, each stage taking what no earlier one did", function()
    T.same(report("automation").technologies,
      { "steam-power", "electronics", "automation-science-pack", "automation" })
    T.eq(StageCheck.STAGES[#StageCheck.STAGES].name, "rocket-silo")
    local total = 0
    for _, stage in ipairs(StageCheck.STAGES) do total = total + #report(stage.name).technologies end
    -- what the replay researched up to the silo, optional technologies with it
    T.eq(total, 64)
  end)

  T.it("has the replay's buildings in the order that plays a stage", function()
    local checked = 0
    for _, stage in ipairs(StageCheck.STAGES) do
      if stage.order then
        local has = StageCheck.counts(stage.order, stage.name)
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
    local has = StageCheck.counts("base", "electric-mining-drill")
    T.same({ has.iron, has.copper, has.coal, has.stone, has.furnaces, has.red },
      { 16, 8, 24, 4, 24, 3 })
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
      ["stone-brick"] = true, ["automation-science-pack"] = true, ["plastic-bar"] = true }
    local function source(item) return (StageCheck.source(item, unlocked)) end
    T.same({ source("iron-plate"), source("automation-science-pack"), source("iron-gear-wheel"), source("wood"),
      source("stone-brick"), source("steel-plate"), source("plastic-bar") },
      { "block", "machine", "block", "mine", "smelt", "block", "block" }, "gears: the gear assembler, plastic: its plant")
  end)

  T.it("counts the packs and the hand work of the way to oil-gathering", function()
    local oil = report("oil-gathering")
    T.same(oil.packs, { ["automation-science-pack"] = 745, ["logistic-science-pack"] = 685 })
    T.eq(oil.items["inserter"].source, "machine", "the inserter block makes them on a belt")
    T.eq(oil.items["inserter"].count, 685)
    T.truthy(oil.hand_seconds >= 0, "hand work counted")
    T.eq(oil.labs, 21, "the steam plant's lab, the lab columns four each (one with the red column, four with the green)")
  end)

  T.it("asks for the engines the order says its goal's rate needs, by full work where it has no rate", function()
    local oil, steel = report("oil-gathering"), report("steel-processing")
    local section
    for _, s in ipairs(MilestoneGoalTask.ORDERS.base) do
      if s.milestone == "oil-gathering" then section = s end
    end
    T.truthy(section.power, "oil-gathering has a rate")
    T.eq(oil.power.needed, section.power)
    T.truthy(oil.power.needed <= oil.power.supply and oil.power.supply < oil.power.usage, "enough for the rate, not for full work")
    T.eq(steel.power.needed, steel.power.usage, "the start has no rate")
    local was, short = section.power, nil
    section.power = oil.power.supply + 1
    for _, r in ipairs(StageCheck.run()) do
      if r.name == "oil-gathering" then short = r.missing end
    end
    section.power = was
    T.same(short, { "power" }, "too few engines are told")
  end)

  T.it("finds what chemical packs still lack", function()
    local chemical = report("chemical-science-pack")
    T.falsy(chemical.ready)
    local missing = table.concat(chemical.missing, ", ")
    T.truthy(missing:find("trigger mine%-entity of oil%-processing"), missing)
  end)
end)
