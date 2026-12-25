local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

--[[
  BaseReading: one base for each kind of cause. The machines, inserters and
  belts are real, so the way an item comes is traced as in a game; what the
  machines were at is given (`at`), as a test runs on one tick.
]]
T.describe("BaseReading", function()
  local player, state, want, kept
  local NORTH, EAST, SOUTH, WEST = defines.direction.north, defines.direction.east, defines.direction.south, defines.direction.west
  local RED, GREEN = "automation-science-pack", "logistic-science-pack"

  T.before_each(function()
    Lab.reset()
    player = Fakes.player{ surface = Lab.surface() }
    player.get_main_inventory = player.get_main_inventory or function() return player.inventory end
    kept = kept or { goal = BaseReading.goal, status = BaseReading.status, locked = BaseReading.locked }
    for name, plain in pairs(kept) do BaseReading[name] = plain end
    want = { [RED] = 10 }
    BaseReading.goal = function() return { tech = "steel-processing", rate = 10, want = want, left = want, deeds = {} } end
    state = { from = game.tick - 3600, reads = 10, made = {}, lay = {}, machines = {} }
  end)

  local function put(name, x, y, direction)
    local entity = Lab.surface().create_entity{ name = name, position = { x, y }, direction = direction, force = "player" }
    T.truthy(entity, name .. " stands")
    return entity
  end
  local function maker(recipe, x, y)
    local entity = put("assembling-machine-2", x, y)
    entity.set_recipe(recipe)
    return entity
  end
  -- what a machine was at in the ten reads: {work=, full=, dark=, why=, lacks={item}}
  local function at(entity, seen)
    local lacks = {}
    for _, item in ipairs(seen.lacks or {}) do lacks[item] = 10 - (seen.work or 0) end
    state.machines[entity.unit_number] = { n = 10, work = seen.work or 0, full = seen.full or 0, dark = seen.dark or 0,
      why = seen.why or {}, lacks = lacks }
  end
  -- an inserter at (x, y) that moves things east
  local function hand_on(x, y) return put("inserter", x, y, WEST) end
  -- a red machine at (0.5, 0.5) whose packs go over a belt to a lab
  local function red_to_lab()
    local red, lab = maker(RED, 0.5, 0.5), put("lab", 10.5, 0.5)
    hand_on(2.5, 0.5)
    for x = 3.5, 7.5 do put("transport-belt", x, 0.5, EAST) end
    hand_on(8.5, 0.5)
    at(lab, { work = 2, lacks = { RED } })
    return red, lab
  end
  local function read()
    local result = BaseReading.conclude(state, player)
    local kinds = {}
    for i, step in ipairs(result.chains[1] and result.chains[1].steps or {}) do kinds[i] = step.kind .. " " .. step.item end
    return kinds, result.chains[1] and result.chains[1].steps, result
  end

  T.it("machines: the makers work all the time and a belt leads there", function()
    local red = red_to_lab()
    at(red, { work = 10 })
    local kinds, steps, result = read()
    T.same(kinds, { "machines " .. RED })
    T.eq(steps[1].how, "belt", "what brings it")
    T.near(result.chains[1].share, 0.8, 1e-9, "the share of the time the labs lack it")
    T.near(result.labs, 0.2, 1e-9, "the labs' own work")
  end)

  T.it("delivery: a belt leads there and the makers stand with full output", function()
    at(red_to_lab(), { work = 3, full = 7 })
    T.same(read(), { "delivery " .. RED })
  end)

  T.it("supply: the makers have no power", function()
    at(red_to_lab(), { work = 2, dark = 8, why = { low_power = 3, no_power = 5 } })
    local kinds, steps = read()
    T.same(kinds, { "supply " .. RED })
    T.eq(steps[1].dark, "no_power", "what they stood for most")
  end)

  T.it("waits: goes on to what the makers lack, and to who brings it", function()
    local red = red_to_lab()
    local gear = maker("iron-gear-wheel", -3.5, 0.5)
    hand_on(-1.5, 0.5)
    at(red, { work = 4, lacks = { "iron-gear-wheel" } })
    at(gear, { work = 10 })
    local kinds, steps = read()
    T.same(kinds, { "waits " .. RED, "machines iron-gear-wheel" })
    T.eq(steps[2].how, "direct", "the machine beside it")
    T.eq(steps[2].to, RED)
  end)

  T.it("gap: the makers have it and only the bot brings it", function()
    local red, lab = maker(RED, 0.5, 0.5), put("lab", 10.5, 0.5)
    at(lab, { lacks = { RED } })
    at(red, { work = 2, full = 8 })
    local kinds, steps, result = read()
    T.same(kinds, { "gap " .. RED })
    T.eq(steps[1].how, "hand")
    T.falsy(steps[1].kept, "the makers stand full: the bot does not keep up")
    local text = table.concat(BaseReading.lines(result), "\n")
    T.truthy(text:find("is held by automation-science-pack: gap; brought by the bot, by hand", 1, true), text)
    T.truthy(text:find("only the bot brings: ", 1, true), text)
  end)

  T.it("gap the bot keeps up with: goes on to the makers", function()
    local red, lab = maker(RED, 0.5, 0.5), put("lab", 10.5, 0.5)
    at(lab, { lacks = { RED } })
    at(red, { work = 10 })
    local kinds, steps = read()
    T.same(kinds, { "gap " .. RED, "machines " .. RED })
    T.truthy(steps[1].kept)
  end)

  T.it("gap the bot does not keep up with: enough lay ready all the window, in a chest and on it", function()
    local red, lab = maker(RED, 0.5, 0.5), put("lab", 10.5, 0.5)
    at(lab, { lacks = { RED } })
    at(red, { work = 10 })
    put("wooden-chest", 20.5, 20.5).insert{ name = RED, count = 40 }
    player.inventory.insert{ name = RED, count = 20 }
    state.lay[RED] = 55
    local kinds, steps = read()
    T.same(kinds, { "gap " .. RED })
    T.eq(steps[1].ready, 55, "the least of the window's two ends: 55 and 60")
    state.lay[RED] = 0
    kinds, steps = read()
    T.truthy(steps[1].kept, "brought in just now: it did not lie there")
  end)

  T.it("chest: how long what is in it and in the machine lasts", function()
    local red = red_to_lab()
    local chest = put("wooden-chest", -2.5, 0.5)
    hand_on(-1.5, 0.5)
    maker("iron-gear-wheel", -20.5, -20.5)
    chest.insert{ name = "iron-gear-wheel", count = 27 }
    red.insert{ name = "iron-gear-wheel", count = 3 }
    at(red, { work = 5, lacks = { "iron-gear-wheel" } })
    local _, steps, result = read()
    T.eq(steps[2].how, "chest")
    T.near(steps[2].lasts, 30 / (60 * red.crafting_speed / 5), 1e-6, "minutes at full work")
    local gears
    for _, load in ipairs(result.carried) do if load.item == "iron-gear-wheel" then gears = load end end
    T.truthy(gears, "told among what the bot carries")
    T.same({ gears.to, gears.machines, gears.of }, { RED, 1, 1 })
    local feed
    for _, entry in ipairs(result.feeds) do if entry.item == "iron-gear-wheel" then feed = entry end end
    T.same({ feed.to, feed.chest, #feed.holds, feed.packs }, { RED, true, 2, { RED } }, "for the queue: the machine and the chest")
    T.near(feed.eats, 60 * red.crafting_speed / 5, 1e-6)
    T.eq(#result.lab_entities, 1)
  end)

  T.it("nobody: the pack is needed, open, and nothing of ours makes it", function()
    want = { [RED] = 10, [GREEN] = 10 }
    BaseReading.locked = function() return "" end
    at(red_to_lab(), { work = 10 })
    local _, _, result = read()
    T.same({ result.chains[1].pack, result.chains[1].steps[1].kind }, { GREEN, "nobody" })
  end)

  T.it("research and locked: no recipe yet, or no machine for it", function()
    local function force(open)
      local recipes = {}
      for _, name in ipairs(open) do recipes[name] = { enabled = true } end
      return { recipes = recipes }
    end
    T.eq(BaseReading.locked(force{}, "engine-unit"), "research")
    T.eq(BaseReading.locked(force{ "engine-unit" }, "engine-unit"), "locked")
    T.eq(BaseReading.locked(force{ "engine-unit", "assembling-machine-1" }, "engine-unit"), "")
    want = { [GREEN] = 10 }
    local lab = put("lab", 10.5, 0.5)
    at(lab, { lacks = { GREEN } })
    for _, kind in ipairs{ "research", "locked" } do
      BaseReading.locked = function() return kind end
      T.same(read(), { kind .. " " .. GREEN })
    end
  end)

  T.it("counts the need back to the ore and takes one recipe where several give the item", function()
    local need = BaseReading.demand{ [RED] = 10 }
    T.near(need["iron-ore"], 20, 1e-6, "two plates a gear, one gear a pack")
    T.near(need["copper-ore"], 10, 1e-6)
    T.truthy(BaseReading.demand{ ["plastic-bar"] = 1 }["crude-oil"], "gas by basic processing")
  end)

  T.it("a read notes what each machine is at and what it is short of", function()
    local red = maker(RED, 0.5, 0.5)
    red.insert{ name = "copper-plate", count = 5 }
    local lab = put("lab", 10.5, 0.5)
    local window = BaseReading.new(player)
    BaseReading.status = function(entity) return entity == red and "item_ingredient_shortage" or "full_output" end
    BaseReading.sample(window, player)
    BaseReading.status = function(entity) return entity == red and "working" or "no_power" end
    BaseReading.sample(window, player)
    T.same(window.machines[red.unit_number], { n = 2, work = 1, full = 0, dark = 0, why = {}, lacks = { ["iron-gear-wheel"] = 1 } })
    T.same(window.machines[lab.unit_number], { n = 2, work = 0, full = 1, dark = 1, why = { no_power = 1 }, lacks = {} })
  end)

  T.it("names the next milestone, its packs and the deeds that open a technology", function()
    local goal = kept.goal(game.forces.player)
    T.truthy(goal.tech, "a milestone")
    local most = 0
    for _, rate in pairs(goal.want) do most = math.max(most, rate) end
    T.near(most, goal.rate, 1e-6, "the pack most needed comes at the goal's rate")
  end)

  T.it("is read by a rule that can be left out and acts on nothing", function()
    T.falsy(ReadBase.run, "not asked for tasks")
    storage.base_reading = nil
    storage.rules_off = { [1] = { read_base = true } }
    local every = ReadBase.levels.every
    ReadBase.levels.every = 1
    ReadBase.tick(player, {})
    T.eq(storage.base_reading, nil, "off: nothing kept")
    storage.rules_off = nil
    ReadBase.tick(player, {})
    ReadBase.levels.every = every
    T.truthy(storage.base_reading[1], "on: a window begun")
    storage.base_reading = nil
    for name, plain in pairs(kept) do BaseReading[name] = plain end
  end)
end)
