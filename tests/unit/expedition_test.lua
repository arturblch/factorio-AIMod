local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

T.describe("Expedition: a stage carried out in one trip", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.failed_goals = nil
    storage.expedition = nil
    storage.rules_off = nil
    storage.pipes_laid, storage.pipes_broke = nil, nil
  end)

  local function never() return false end

  T.it("wants the buildings of the entries not started, and the extra items, plates last", function()
    local wanted = Expedition.wanted({ "Pumpjack", "Pumpjack", "Pumpjack" }, { [1] = true }, never,
      { pipe = 30, ["iron-plate"] = 150, ["small-electric-pole"] = 60 })
    local by = {}
    for i, want in ipairs(wanted) do by[want.name] = { count = want.count, at = i } end
    T.eq(by["pumpjack"].count, 2, "two pumpjacks not started")
    -- (a pumpjack's blueprint has a pole of its own)
    T.eq(by["small-electric-pole"].count, 62, "their poles and the extra")
    T.eq(by["pipe"].count, 30)
    T.eq(wanted[#wanted].name, "iron-plate", "plates last: what is crafted before takes some")
    T.eq(by["pipe"].at < by["pumpjack"].at, true, "the same order on every run: by name")
  end)

  T.it("leaves out a blueprint given up on", function()
    local wanted = Expedition.wanted({ "Pumpjack", "Pumpjack" }, {}, function(name) return false end, nil)
    local one = Expedition.wanted({ "Pumpjack", "Pumpjack" }, {}, function(name) return true end, nil)
    T.eq(#one, 0, "nothing is carried for what is given up on")
    T.truthy(#wanted > 0)
  end)

  T.it("carries for no more wells than are wanted", function()
    local wanted = Expedition.wanted({ "Pumpjack", "Pumpjack", "Pumpjack" }, {}, function() return false end, nil, 1)
    local by = {}
    for i, want in ipairs(wanted) do by[want.name] = want.count end
    T.eq(by["pumpjack"], 1)
    T.eq(by["small-electric-pole"], 1)
  end)

  -- A blueprint of ours standing with its (0, 0) tile at (x, y); its buildings by type.
  local function stand(name, x, y)
    local blueprint, by_type = BlueprintLibrary.get(name):instantiate(), {}
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
        position = { x + building.position.x, y + building.position.y }, direction = building.direction }
      T.truthy(building.entity, name .. ": " .. building.type)
      if building.recipe then building.entity.set_recipe(building.recipe) end
      by_type[building.type] = building.entity
    end
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return by_type
  end

  -- A pumpjack of ours on a well of `percent` yield, its tile (0, 0) at (x, y).
  local function well(x, y, percent)
    local at = BlueprintLibrary.get("Pumpjack").buildings[1].position
    Lab.surface().create_entity{ name = "crude-oil", position = { x + at.x, y + at.y }, amount = percent * 3000 }
    return stand("Pumpjack", x, y)["pumpjack"]
  end

  -- (the recipes are locked in a new game)
  local function oil(name, test)
    T.it(name, function()
      game.forces.player.research_all_technologies()
      local ok, err = pcall(test)
      game.forces.player.reset()
      if not ok then error(err, 0) end
    end)
  end

  local function wells_stage()
    return StageTask:new{ id = "R85-more", build = { "Pumpjack", "Pumpjack", "Pumpjack" }, taken = {},
      expedition = { needed = "crude-oil", items = {} } }
  end

  oil("builds wells until they give what the refineries take", function()
    local player = Fakes.player{ surface = Lab.surface() }
    stand("Refinery", -10, -10)
    well(-30, -30, 75)
    local flow = Expedition.flow(player, "crude-oil")
    T.near(flow.takes, 20, 0.01, "a refinery, basic processing")
    T.near(flow.gives, 7.5, 0.01)
    local stage = wells_stage()
    T.eq(Expedition.supply(player, stage), "more")
    T.eq(stage.stock_wells, 2, "12.5 short, at 7.5 a well")
    well(-30, -20, 90)
    T.eq(Expedition.supply(player, stage), "more", "16.5 of 20")
    T.eq(stage.stock_wells, 1)
    well(-30, -10, 50)
    T.eq(Expedition.supply(player, stage), "enough")
    T.truthy(stage.taken[1] and stage.taken[2] and stage.taken[3], "the rest is not to be built")
    T.truthy(stage:through({ player = player }))
  end)

  oil("builds no more wells than the rate of the plan takes, whatever the refinery could", function()
    local player = Fakes.player{ surface = Lab.surface() }
    stand("Refinery", -10, -10)
    well(-30, -30, 120)
    local stage = wells_stage()
    stage.expedition.rate = 10.5
    T.eq(Expedition.supply(player, stage), "enough", "12 of the 10.5 wanted, though the refinery takes 20")
  end)

  oil("waits for a well being piped, and goes on to another when its line has no way", function()
    local player = Fakes.player{ surface = Lab.surface() }
    stand("Refinery", -10, -10)
    stand("OilPort", -40, -10)
    local pumpjack = well(-30, -30, 700)
    local stage = wells_stage()
    T.eq(Expedition.supply(player, stage), "wait", "70 a second, not in the port yet")
    T.falsy(stage.taken[1])
    storage.pipes_laid = { [pumpjack.unit_number] = { tries = 1, again = game.tick + 100, path = {} } }
    T.eq(Expedition.supply(player, stage), "more", "no way: the well gives nothing")
    T.eq(stage.stock_wells, 2, "20 short, at 10 a well")
  end)

  T.it("is away from the base only while an expedition runs and the character is far from the origin", function()
    local near, far = Fakes.player{ position = { x = 40, y = 40 } }, Fakes.player{ position = { x = 300, y = 160 } }
    T.falsy(Expedition.away(far), "no expedition running")
    Expedition.set(far, "R85-more")
    T.truthy(Expedition.active(far))
    T.truthy(Expedition.away(far), "300 tiles out")
    T.falsy(Expedition.away(near), "on the base")
    Expedition.set(far, nil)
    T.falsy(Expedition.active(far), "cleared")
    T.falsy(Expedition.away(far))
  end)

  T.it("asks for each item of the stock once, then leaves", function()
    local player = Fakes.player{ position = { x = 0, y = 0 } }
    local stage = StageTask:new{ id = "R85-more", build = { "Pumpjack", "Pumpjack" }, taken = {},
      expedition = { items = { pipe = 30 } } }
    local asked = {}
    for i = 1, 6 do
      local task = Expedition.stock(player, stage)
      if not task then break end
      T.eq(getmetatable(task), GatherResourceTask)
      asked[#asked + 1] = task.type .. " " .. task.qty
    end
    T.same(asked, { "pipe 30", "pumpjack 2", "small-electric-pole 2" }, "by name, each once")
    T.truthy(stage.stocked, "nothing more to ask for")
    T.eq(Expedition.stock(player, stage), nil)
  end)

  T.it("asks for nothing the inventory already holds", function()
    local player = Fakes.player{ items = { pipe = 30, pumpjack = 2, ["small-electric-pole"] = 2 } }
    local stage = StageTask:new{ id = "R85-more", build = { "Pumpjack", "Pumpjack" }, taken = {},
      expedition = { items = { pipe = 30 } } }
    T.eq(Expedition.stock(player, stage), nil)
    T.truthy(stage.stocked)
  end)

  T.it("leaves when the time for the stock is up", function()
    local player = Fakes.player{}
    local stage = StageTask:new{ id = "R85-more", build = { "Pumpjack" }, taken = {},
      expedition = { items = {} }, stock_until = game.tick - 1 }
    T.eq(Expedition.stock(player, stage), nil, "no more asking")
    T.truthy(stage.stocked)
  end)

  T.it("the stage keeps the flag while it runs and clears it when it is through", function()
    local player = Fakes.player{ surface = Lab.surface() }
    local task = StageTask:new{ id = "R85-more", key = "R85-more", build = {}, taken = {}, result = {},
      expedition = { items = {} } }
    Expedition.set(player, task.key)
    T.truthy(task:achieved{ player = player }, "nothing to build: through")
    T.falsy(Expedition.active(player), "cleared")
  end)

  T.it("the upkeep of the base waits while the character is away, the field rules go on", function()
    local base, field = Refuel, ConnectPipes
    local saved = { when = base.when, run = base.run, pipe_when = field.when, pipe_run = field.run }
    base.when = function() return true end
    base.run = function() return { "a refuel round" } end
    field.when = function() return true end
    field.run = function() return { "a pipe" } end
    local function ask(position)
      local player = Fakes.player{ position = position }
      return Rules.run("upkeep", { player = player })
    end
    local ok, result = pcall(function()
      Expedition.set({ index = 1 }, "R85-more")
      return { away = ask({ x = 300, y = 160 })[1], home = ask({ x = 10, y = 10 })[1] }
    end)
    base.when, base.run, field.when, field.run = saved.when, saved.run, saved.pipe_when, saved.pipe_run
    Expedition.set({ index = 1 }, nil)
    T.truthy(ok, tostring(result))
    T.eq(result.away, "a pipe", "away: the field rule's task")
    T.eq(result.home, "a refuel round", "on the base: the first rule's task as before")
  end)
end)
