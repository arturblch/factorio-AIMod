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
