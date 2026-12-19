local T = require 'tests/lib/testing'
local LIBRARY = require 'blueprints/library'

-- Red science on belts: a unit takes iron and copper plates at the heads of two belts of its own and sends
-- them on, so the bot no longer carries copper to the red machine and units chain off a furnace line.
T.describe("The red science line", function()
  local function port(blueprint, kind, item)
    for _, p in ipairs(blueprint.ports or {}) do
      if p.kind == kind and p.item == item then return p end
    end
  end

  T.it("is in the library without errors, powered, its packs going to its own lab", function()
    local unit = BlueprintLibrary.get("RedScienceLine")
    T.truthy(unit, "listed")
    T.same(BlueprintLibrary.checks("RedScienceLine").errors, {}, "errors")
    T.truthy(unit.powered, "runs on our power")
    T.same(unit.packs, { "automation-science-pack" }, "the lab's packs")
    T.same(unit.outputs, {}, "packs go to the lab, nothing for the bot to take")
  end)

  T.it("takes iron and copper plates at a head each and sends both on", function()
    local unit = BlueprintLibrary.get("RedScienceLine")
    T.eq(#unit.ports, 4, "two heads, two ends")
    for _, item in ipairs({ "iron-plate", "copper-plate" }) do
      local head, tail = port(unit, "in", item), port(unit, "out", item)
      T.truthy(head, item .. " head")
      T.truthy(tail, item .. " end")
      T.eq(unit.buildings[head.index].type, "transport-belt", item .. ": a belt head")
      T.eq(unit.buildings[tail.index].type, "transport-belt", item .. ": a belt end")
      T.truthy(head.index ~= tail.index, item .. ": head and end are two belts")
    end
  end)

  T.it("the iron head is the west belt (beside the gear machine), the copper head the east one", function()
    local unit = BlueprintLibrary.get("RedScienceLine")
    local function x(kind, item) return unit.buildings[port(unit, kind, item).index].position.x end
    T.truthy(x("in", "iron-plate") < x("in", "copper-plate"), "heads: iron west of copper")
    T.eq(x("in", "iron-plate"), x("out", "iron-plate"), "iron: head and end on one belt")
    T.eq(x("in", "copper-plate"), x("out", "copper-plate"), "copper: head and end on one belt")
  end)

  T.it("its machines are fed by the lines: copper into the red machine, iron into the gear machine", function()
    local unit = BlueprintLibrary.get("RedScienceLine")
    local fed = {}
    for _, input in ipairs(unit.inputs) do
      local recipe = unit.buildings[input.building].recipe
      fed[recipe .. ":" .. input.type] = input.line == true
    end
    T.eq(fed["automation-science-pack:copper-plate"], true, "copper by a line")
    T.eq(fed["iron-gear-wheel:iron-plate"], true, "iron by a line")
  end)

  T.it("a line counts as bringing an item only once the machine holds some", function()
    local fed, held, crafting = true, 0, false
    local machine = { valid = true, is_crafting = function() return crafting end,
      get_item_count = function() return held end }
    local blueprint = { entity = function() return machine end }
    local input = { building = 1, type = "copper-plate", slot = "input", line = true }
    local real = ConnectBelts.fed
    ConnectBelts.fed = function() return fed end
    local ok, err = pcall(function()
      T.eq(ConnectBelts.supplied(nil, blueprint, input), false, "joined, but nothing arrived: carry it")
      held = 3
      T.eq(ConnectBelts.supplied(nil, blueprint, input), true, "plates arrived")
      held, crafting = 0, true
      T.eq(ConnectBelts.supplied(nil, blueprint, input), true, "the craft has taken them")
      crafting, fed = false, false
      held = 5
      T.eq(ConnectBelts.supplied(nil, blueprint, input), false, "no line joins the head")
      fed = true
      T.eq(ConnectBelts.supplied(nil, blueprint, { building = 1, type = "copper-plate", slot = "input" }), false,
        "an input that is not from a belt")
      blueprint.entity = function() return nil end
      T.eq(ConnectBelts.supplied(nil, blueprint, input), false, "the machine is not built")
    end)
    ConnectBelts.fed = real
    if not ok then error(err, 0) end
  end)

  T.it("asks of a line what its machines take at full work: 0.2 iron and 0.1 copper a second", function()
    local unit = BlueprintLibrary.get("RedScienceLine")
    T.near(unit:portRate("in", "iron-plate"), 0.2, 1e-9, "the gear machine works as fast as the red machine takes gears")
    T.near(unit:portRate("in", "copper-plate"), 0.1, 1e-9, "one pack takes one copper plate, five seconds at half speed")
    T.eq(unit:portRate("out", "iron-plate"), nil, "a unit that passes plates on makes none")
  end)

  T.it("a furnace line makes its plates: 24 stone furnaces, 7.5 a second", function()
    local line = BlueprintLibrary.get("IronFurnaceLine")
    T.near(line:portRate("out", "iron-plate"), 7.5, 1e-6, "plates")
    T.eq(line:portRate("in", "iron-ore"), nil, "furnaces are not counted as takers")
  end)

  T.it("its ports say what carries them (a belt), and a lane when the entry names one", function()
    for _, p in ipairs(BlueprintLibrary.get("RedScienceLine").ports) do
      T.eq(p.carrier, "belt", p.kind .. " " .. p.item)
      T.eq(p.lane, nil, "both lanes")
    end
    local data = BlueprintString.parse{ name = "OnALane", blueprint = LIBRARY.blueprints["red-science-line"],
      takes = { "iron-plate", "copper-plate" }, sends = { "iron-plate", "copper-plate" },
      lanes = { ["copper-plate"] = "right" } }
    local lanes = {}
    for _, p in ipairs(data.ports) do lanes[p.item .. ":" .. p.kind] = p.lane or "-" end
    T.same(lanes, { ["iron-plate:in"] = "-", ["copper-plate:in"] = "right",
      ["iron-plate:out"] = "-", ["copper-plate:out"] = "right" }, "the lane of an item is its ports'")
  end)

  T.it("green science takes inserters and belts at one head, a lane each, and passes them on; the station takes them too", function()
    for _, name in ipairs({"GreenScience", "ScienceStation"}) do
      local unit = BlueprintLibrary.get(name)
      T.same(BlueprintLibrary.checks(name).errors, {}, name .. " errors")
      local inserters, belts = port(unit, "in", "inserter"), port(unit, "in", "transport-belt")
      T.truthy(inserters and belts, name .. " takes both")
      T.eq(inserters.index, belts.index, name .. ": one head")
      T.same({ inserters.lane, belts.lane }, { "left", "right" }, name .. ": a lane each")
    end
    local green = BlueprintLibrary.get("GreenScience")
    T.truthy(port(green, "out", "inserter") and port(green, "out", "transport-belt"), "passed on")
    T.truthy(green:portRate("in", "inserter") > 0, "asks inserters")
  end)

  T.it("the pack station takes four items at four heads, passes them on, and its labs take packs from a belt", function()
    local station = BlueprintLibrary.get("PackStation")
    T.truthy(station, "listed")
    local checks = BlueprintLibrary.checks("PackStation")
    T.same(checks.errors, {}, "errors")
    T.same(checks.warnings, {}, "warnings")
    for _, item in ipairs({"iron-plate", "copper-plate", "inserter", "transport-belt"}) do
      T.truthy(port(station, "in", item) and port(station, "out", item), item .. " in and out")
    end
    T.eq(port(station, "in", "inserter").index, port(station, "in", "transport-belt").index, "one head for inserters and belts")
    local labs, machines = 0, {}
    for _, b in ipairs(station.buildings) do
      if(b.type == "lab") then labs = labs + 1 end
      if(b.type == "assembling-machine-1") then machines[b.recipe or "?"] = true end
    end
    T.eq(labs, 4, "four labs")
    T.truthy(machines["automation-science-pack"] and machines["logistic-science-pack"] and machines["iron-gear-wheel"], "machines")
  end)

  T.it("the pre-green-science block takes iron and copper, passes both on, and sends inserters and belts on the two lanes of one belt", function()
    local mall = BlueprintLibrary.get("PreGreenScience")
    T.truthy(mall, "listed")
    T.same(BlueprintLibrary.checks("PreGreenScience").errors, {}, "errors")
    T.eq(#mall.ports, 6, "iron in, copper in, iron out, copper out, inserters out, belts out")
    T.truthy(port(mall, "in", "iron-plate") and port(mall, "in", "copper-plate") and port(mall, "out", "iron-plate")
      and port(mall, "out", "copper-plate"), "plates")
    local inserters, belts = port(mall, "out", "inserter"), port(mall, "out", "transport-belt")
    T.truthy(inserters and belts, "both products have a port")
    T.eq(inserters.index, belts.index, "one end of one belt")
    T.same({ inserters.lane, belts.lane }, { "left", "right" }, "a lane each")
    T.eq(#mall.outputs, 0, "no chest: nothing for the bot to take")
  end)
end)
