local T = require 'tests/lib/testing'

-- Production science and its modules (blueprints/src, made by tools/make-production-science.js).
T.describe("The production science blueprints", function()
  local function recipes(blueprint)
    local made = {}
    for _, building in ipairs(blueprint.buildings) do
      if building.recipe then made[building.recipe] = (made[building.recipe] or 0) + 1 end
    end
    return made
  end
  local function types(list)
    local out = {}
    for _, entry in ipairs(list) do out[#out + 1] = entry.type end
    return out
  end

  -- what the bot stocks into chests (`inputs` has the belts' items too: by hand until their line comes)
  local function stocked(blueprint)
    local chests = {}
    for _, input in ipairs(blueprint.inputs) do
      if input.slot == "chest" then chests[#chests + 1] = input end
    end
    return types(chests)
  end

  T.it("are in the library without errors, powered", function()
    for _, name in ipairs({ "ProductionScienceLine", "ModuleLine", "StoneDrills", "BrickSmelter" }) do
      local unit = BlueprintLibrary.get(name)
      T.truthy(unit, name .. " listed")
      T.same(BlueprintLibrary.checks(name).errors, {}, name .. " errors")
      -- (the top of the drills' belt carries nothing: the first drill drops on its second tile)
      T.same(BlueprintLibrary.checks(name).warnings, name == "StoneDrills" and { "transport-belt 1 carries nothing" } or {}, name .. " warnings")
      T.truthy(unit.powered, name .. " runs on our power")
    end
  end)

  T.it("two pack machines, the rails and furnaces made beside them; the bot brings the modules and takes the packs", function()
    local unit = BlueprintLibrary.get("ProductionScienceLine")
    T.same(recipes(unit), { ["production-science-pack"] = 2, rail = 1, ["iron-stick"] = 1, ["electric-furnace"] = 2 })
    local chests = stocked(unit)
    table.sort(chests)
    T.same(chests, { "iron-plate", "productivity-module", "productivity-module" }, "modules, a chest each, the plates of the sticks, and nothing else")
    T.same(types(unit.outputs), { "production-science-pack", "production-science-pack" })
    -- the chest of plates is the stick machine's, under it, those of the modules the pack machines'
    for _, input in ipairs(unit.inputs) do
      if input.slot == "chest" then
        T.eq(unit.buildings[input.building].position.y, input.type == "iron-plate" and 15.5 or 11.5, input.type)
      end
    end
    for _, port in ipairs(unit.ports) do T.truthy(port.item ~= "iron-plate", "no belt of iron, in or out") end
    -- a second, two machines at 0.75 of 21 s a craft
    local rates = { ["steel-plate"] = 1.786, stone = 1.071, ["stone-brick"] = 0.714, ["advanced-circuit"] = 0.357 }
    for item, rate in pairs(rates) do T.near(unit:portRate("in", item), rate, 0.01, item) end
  end)

  T.it("stone and bricks ride one belt, a lane each", function()
    local lanes, belts = {}, {}
    for _, port in ipairs(BlueprintLibrary.get("ProductionScienceLine").ports) do
      if port.kind == "in" and (port.item == "stone" or port.item == "stone-brick") then
        lanes[port.item], belts[port.item] = port.lane, port.index
      end
    end
    T.same(lanes, { stone = "left", ["stone-brick"] = "right" })
    T.eq(belts.stone, belts["stone-brick"])
  end)

  T.it("the module line: plates and advanced circuits by belt, the modules into chests", function()
    local unit = BlueprintLibrary.get("ModuleLine")
    T.same(recipes(unit), { ["productivity-module"] = 2, ["electronic-circuit"] = 1, ["copper-cable"] = 1 })
    T.same(stocked(unit), {}, "no chest to stock")
    T.same(types(unit.outputs), { "productivity-module", "productivity-module" })
  end)

  T.it("the module line sends its red circuits on from the splitter's other side, where no inserter takes any", function()
    local unit, at = BlueprintLibrary.get("ModuleLine"), {}
    for i, building in ipairs(unit.buildings) do
      local x, y = building.position.x, building.position.y
      if building.type == "splitter" then
        at[math.floor(x) .. "," .. (y - 1)], at[math.floor(x) .. "," .. y] = i, i
      else
        at[math.floor(x) .. "," .. math.floor(y)] = i
      end
    end
    local head, tail
    for _, port in ipairs(unit.ports) do
      if port.item == "advanced-circuit" then
        if port.kind == "in" then head = port.index else tail = port.index end
      end
    end
    -- the tiles from the head east on each side of the splitter
    local function run(y)
      local belts, x = {}, 2
      while at[x .. "," .. y] and unit.buildings[at[x .. "," .. y]].type == "transport-belt" do
        belts[#belts + 1] = at[x .. "," .. y]
        x = x + 1
      end
      return belts
    end
    local on, own = run(11), run(12)
    T.eq(at["0,11"], head)
    T.eq(unit.buildings[at["1,11"]].type, "splitter")
    T.eq(at["1,11"], at["1,12"], "a side each")
    T.eq(on[#on], tail, "the end is on the side that goes on")
    local taken = {} -- belt index -> how many inserters take from it
    for _, building in ipairs(unit.buildings) do
      local proto = prototypes.entity[building.type]
      if proto.type == "inserter" then
        local reach = building.type == "long-handed-inserter" and 2 or 1
        local step = ({ [defines.direction.north] = { 0, -1 }, [defines.direction.east] = { 1, 0 },
          [defines.direction.south] = { 0, 1 }, [defines.direction.west] = { -1, 0 } })[building.direction or defines.direction.north]
        local from = at[math.floor(building.position.x + step[1] * reach) .. "," .. math.floor(building.position.y + step[2] * reach)]
        if from then taken[from] = (taken[from] or 0) + 1 end
      end
    end
    local function takers(belts) local n = 0 for _, i in ipairs(belts) do n = n + (taken[i] or 0) end return n end
    T.eq(takers(on), 0, "none takes from it")
    T.eq(takers(own), 2, "a module machine each on the other")
  end)

  T.it("the circuit line of the modules is the circuit line, and the module line takes everything from it", function()
    local unit, line, own = BlueprintLibrary.get("ModuleLine"), BlueprintLibrary.get("AdvCircuitLine"), BlueprintLibrary.get("AdvCircuitModules")
    T.same(BlueprintLibrary.checks("AdvCircuitModules").errors, {}, "errors")
    T.same(recipes(own), recipes(line), "machines")
    T.same(stocked(own), stocked(line), "chests")
    local function ports(blueprint, kind)
      local list = {}
      for _, port in ipairs(blueprint.ports) do
        if port.kind == kind then list[#list + 1] = port.item .. " " .. blueprint.buildings[port.index].position.y end
      end
      table.sort(list)
      return list
    end
    T.same(ports(own, "in"), ports(line, "in"), "heads")
    T.same(ports(own, "out"), ports(line, "out"), "ends")
    T.eq(unit.fed_by, "AdvCircuitModules")
    local given, heads = {}, 0
    for _, port in ipairs(own.ports) do if port.kind == "out" then given[port.item] = true end end
    for _, port in ipairs(unit.ports) do
      if port.kind == "in" then
        heads = heads + 1
        T.truthy(given[port.item], port.item .. " from the pair")
      end
    end
    T.eq(heads, 3, "iron, copper, red circuits")
  end)

  T.it("the brick smelter: stone at its one head, coal out of a chest, bricks and the stone left over out at one end, a lane each", function()
    local unit, at = BlueprintLibrary.get("BrickSmelter"), {}
    for _, port in ipairs(unit.ports) do at[port.kind .. " " .. port.item] = port end
    T.truthy(at["in stone"], "stone by belt")
    T.eq(at["in coal"], nil, "no belt of coal")
    T.eq(at["out coal"], nil, "and none sent on")
    T.same(stocked(unit), { "coal" })
    T.eq(at["out stone"].index, at["out stone-brick"].index, "one end")
    T.eq(at["out stone"].lane, "left")
    T.eq(at["out stone-brick"].lane, "right")
    T.near(unit:portRate("out", "stone-brick"), 1.25, 1e-6, "four furnaces")
    T.eq(unit.fed_by, "StoneDrills")
  end)

  T.it("every belt that comes in goes on along its row, so copies stack", function()
    for _, name in ipairs({ "ProductionScienceLine", "ModuleLine" }) do
      local unit, heads, ends = BlueprintLibrary.get(name), {}, {}
      for _, port in ipairs(unit.ports) do
        (port.kind == "in" and heads or ends)[port.item] = unit.buildings[port.index].position.y
      end
      T.same(heads, ends, name)
    end
  end)
end)
