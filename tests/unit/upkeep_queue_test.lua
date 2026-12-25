local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- In what order the upkeep rules are asked (rule upkeep_queue).
T.describe("UpkeepQueue", function()
  local player, whole, plain, asked

  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.upkeep_queue, storage.base_feeds, storage.rules_off = nil, nil, nil
    storage.chests_look, storage.chests_round, storage.packs_look, storage.upkeep_done = nil, nil, nil, nil
    player = Fakes.player{ surface = Lab.surface() }
    whole, plain = whole or Rules.LIST, plain or { dry = UpkeepQueue.dry, on = Rules.on }
    Rules.LIST, UpkeepQueue.dry, Rules.on = whole, plain.dry, plain.on
    asked = {}
  end)

  -- made-up upkeep rules: {name, has= (gives a round each time), urgent=}
  local function rules(list, dry)
    Rules.LIST = {}
    for i, entry in ipairs(list) do
      Rules.LIST[i] = Rule:new{ name = entry[1], kind = "upkeep", urgent = entry.urgent and function() return entry.urgent end,
        run = function() asked[#asked + 1] = entry[1]; return entry.has ~= false and { {} } or nil end }
    end
    Rules.on = function(_, name) return not (storage.rules_off and storage.rules_off[1][name]) end
    UpkeepQueue.dry = function() return dry or {}, dry or {} end
  end
  local function round() asked = {}; Rules.run("upkeep", { player = player }); return asked end

  T.it("asks what the labs lose first, before what is higher in the list", function()
    rules({ { "poles" }, { "chests" }, { "packs" } }, { chests = 1.5, packs = 0.5 })
    T.same(round(), { "packs" })
  end)

  T.it("leaves the list's order to what lasts longer than a round", function()
    rules({ { "poles" }, { "chests" }, { "packs" } }, { chests = 9, packs = 2.5 }) -- (a round: 2 minutes at least)
    T.same(round(), { "poles" })
    storage.upkeep_queue[1].took = { poles = 3600, chests = 7200 }
    T.near(UpkeepQueue.round(player), 3, 1e-9, "what each rule's last round took")
    storage.upkeep_queue[1].given = nil
    T.same(round(), { "packs" }, "now less than a round")
  end)

  T.it("never puts anything before what is urgent", function()
    rules({ { "stash", urgent = true }, { "refuel", urgent = true }, { "packs" } }, { packs = 0 })
    storage.upkeep_queue = { [1] = { rounds = 50, asked = { packs = 0 }, own = {}, took = {} } }
    T.same(round(), { "stash" })
  end)

  T.it("goes on to the next one when a rule has nothing", function()
    rules({ { "poles" }, { "chests" }, { "packs", has = false } }, { packs = 0, chests = 1 })
    T.same(round(), { "packs", "chests" })
  end)

  T.it("lets no rule wait for good, however much there is to do", function()
    rules({ { "a" }, { "b" }, { "c" }, { "d" }, { "e" }, { "dry" } }, { dry = 0 })
    local last, longest = {}, 0
    for i = 1, 200 do
      local name = round()[1]
      last[name] = i
      for _, rule in ipairs(Rules.LIST) do longest = math.max(longest, i - (last[rule.name] or 0)) end
    end
    T.truthy(longest <= UpkeepQueue.levels.turns + #Rules.LIST, "rounds between two turns of a rule: " .. longest)
  end)

  T.it("switched off, asks in the list's order and keeps nothing", function()
    rules({ { "a", has = false }, { "b" }, { "packs" } }, { packs = 0 })
    storage.rules_off = { [1] = { upkeep_queue = true } }
    T.same(round(), { "a", "b" })
    T.eq(storage.upkeep_queue, nil)
  end)

  T.it("notes how long a round took, once its tasks are off the stack", function()
    rules{ { "a" } }
    round()
    local kept, every = storage.upkeep_queue[1], UpkeepQueue.levels.every
    UpkeepQueue.levels.every = 1
    kept.given.tick = game.tick - 900
    UpkeepQueue.tick(player, { goals = { current = {}, next = { current = { upkeep = true } } } })
    T.eq(kept.took.a, nil, "still at it")
    UpkeepQueue.tick(player, { goals = { current = {} } })
    UpkeepQueue.levels.every = every
    T.eq(kept.took.a, 900)
    T.eq(kept.given, nil)
    round()
    kept.given.tick = game.tick - 300
    round()
    T.eq(kept.took.a, 300, "or once the next one begins")
  end)

  T.it("counts the minutes to a dry lab: packs in the labs, and behind a chest the packs made too", function()
    local lab = Lab.entity("lab", { 0.5, 0.5 })
    local chest = Lab.entity("wooden-chest", { 5.5, 0.5 })
    local BLUE = "chemical-science-pack"
    lab.insert{ name = BLUE, count = 8 }
    chest.insert{ name = "plastic-bar", count = 30 }
    local packs, at_hand = CarryPacks.packs, StockChests.at_hand
    CarryPacks.packs, StockChests.at_hand = function() return { BLUE } end, function() return 32 end
    storage.base_feeds = { [1] = { want = { [BLUE] = 16 }, labs = { lab }, feeds = {
      { item = BLUE, to = "lab", eats = 16, chest = false, holds = { lab }, packs = {} },
      { item = "plastic-bar", to = "advanced-circuit", eats = 10, chest = true, holds = { chest }, packs = { BLUE } },
      { item = "coal", to = "steel-plate", eats = 10, chest = true, holds = { chest }, packs = {} } } } }
    local minutes, items = UpkeepQueue.dry(player)
    CarryPacks.packs, StockChests.at_hand = packs, at_hand
    T.near(minutes.carry_packs, 0.5, 1e-9)
    T.near(minutes.stock_chests, 0.5 + 2 + 3, 1e-9, "the coal ends in no pack")
    T.same(items, { carry_packs = BLUE, stock_chests = "plastic-bar" })
  end)

  T.it("without a reading nothing goes ahead", function()
    T.same({ UpkeepQueue.dry(player) }, { {}, {} })
  end)

  T.it("the chests do not wait for an upkeep that never ends", function()
    storage.upkeep_queue = { [1] = { rounds = 2 + UpkeepQueue.levels.turns, asked = {}, own = { stock_chests = 3 }, took = {} } }
    T.falsy(UpkeepQueue.waited(player, "stock_chests"), "one round of others short")
    storage.upkeep_queue[1].rounds = 3 + UpkeepQueue.levels.turns
    T.truthy(UpkeepQueue.waited(player, "stock_chests"), "enough of them")
    storage.rules_off = { [1] = { upkeep_queue = true } }
    T.falsy(UpkeepQueue.waited(player, "stock_chests"), "off: as before")
    storage.rules_off, storage.upkeep_queue = nil, nil
  end)
end)
