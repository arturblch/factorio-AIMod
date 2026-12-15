local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- how far x, y goes along the lines of orientation `o`
local function along(o, x, y)
  local v = Orientation.line(o)
  return x * v.x + y * v.y
end

local LIBRARY = require 'blueprints/library'

local ORIENTATIONS = {}
for turns = 0, 3 do
  for _, mirror in ipairs({ false, true }) do
    ORIENTATIONS[#ORIENTATIONS + 1] = { turns = turns, mirror = mirror }
  end
end
local function name_of(o) return "turns " .. o.turns .. (o.mirror and ", mirrored" or "") end

-- every layout of the library entry, parsed in orientation `o`
local function parse(entry, layout, o)
  return BlueprintString.parse{
    name = entry.name, blueprint = LIBRARY.blueprints[layout] or layout, resource = entry.resource,
    product = entry.product, partial = entry.partial, sends = entry.sends, takes = entry.takes,
    shared = entry.shared, turns = o and o.turns, mirror = o and o.mirror }
end

-- whether a blueprint has a burner drill
local function burner_drill(data)
  for _, building in ipairs(data.buildings) do
    if(building.type == "burner-mining-drill") then return true end
  end
  return false
end

local function extent(data)
  local w, h = 0, 0
  for _, tile in ipairs(data.geometry) do
    w, h = math.max(w, tile.position.x + 1), math.max(h, tile.position.y + 1)
  end
  return w, h
end

-- the set of "x,y" of the geometry tiles satisfying `pick`
local function tiles(data, pick)
  local set = {}
  for _, tile in ipairs(data.geometry) do
    if(not pick or pick(tile)) then set[tile.position.x .. "," .. tile.position.y] = true end
  end
  return set
end

T.describe("Orientation", function()
  T.it("turns a point a quarter clockwise and a direction with it", function()
    T.same(Orientation.point({ x = 1, y = 0 }, { turns = 1 }), { x = 0, y = 1 }, "east to south")
    T.same(Orientation.point({ x = 0, y = -1 }, { turns = 1 }), { x = 1, y = 0 }, "north to east")
    T.eq(Orientation.direction(defines.direction.north, { turns = 1 }), defines.direction.east)
    T.eq(Orientation.direction(defines.direction.west, { turns = 1 }), defines.direction.north)
  end)

  T.it("mirrors left-right: x flips, east and west swap, north and south stay", function()
    T.same(Orientation.point({ x = 3, y = 2 }, { mirror = true }), { x = -3, y = 2 })
    T.eq(Orientation.direction(defines.direction.east, { mirror = true }), defines.direction.west)
    T.eq(Orientation.direction(defines.direction.south, { mirror = true }), defines.direction.south)
    T.eq(Orientation.direction(defines.direction.north, { mirror = true }), defines.direction.north)
  end)

  T.it("mirrors before it turns, and four turns are none", function()
    T.same(Orientation.point({ x = 3, y = 2 }, { turns = 1, mirror = true }), { x = -2, y = -3 })
    for _, o in ipairs(ORIENTATIONS) do
      local p = { x = 5, y = -2 }
      local q = p
      for i = 1, 4 do q = Orientation.point(q, { turns = 1 }) end
      T.same(q, p, "four turns")
    end
  end)

  T.it("makes the lines run south, west, north, east for turns 0..3", function()
    T.same(Orientation.line({ turns = 0 }), { x = 0, y = 1 })
    T.same(Orientation.line({ turns = 1 }), { x = -1, y = 0 })
    T.same(Orientation.line({ turns = 2 }), { x = 0, y = -1 })
    T.same(Orientation.line({ turns = 3 }), { x = 1, y = 0 })
    for _, o in ipairs(ORIENTATIONS) do
      T.eq(along(o, Orientation.line(o).x, Orientation.line(o).y), 1, "along its own line: " .. name_of(o))
      T.eq(Orientation.across(o, Orientation.side(o).x, Orientation.side(o).y), 1, "across its own side")
    end
  end)
end)

T.describe("A blueprint made turned and mirrored", function()
  T.it("is the same blueprint: buildings, flows, ports and checks, in every orientation", function()
    for _, entry in ipairs(LIBRARY.entries) do
      local layouts = type(entry.blueprint) == "table" and entry.blueprint or { entry.blueprint }
      local layout = layouts[1]
      local straight, problem, straight_check = parse(entry, layout, nil)
      T.truthy(straight, entry.name .. ": " .. tostring(problem))
      local ports = {}
      for _, port in ipairs(straight.ports or {}) do ports[#ports + 1] = port.kind .. ":" .. port.item end
      table.sort(ports)
      for _, o in ipairs(ORIENTATIONS) do
        local data, why, check = parse(entry, layout, o)
        if(not data and o.mirror and burner_drill(straight)) then
          -- (a burner drill drops to the left of its front: no mirrored form, the library turns it only)
          T.eq(BlueprintLibrary.get(entry.name, o).mirror, false, entry.name .. " falls back on the turned one")
          T.eq(BlueprintLibrary.get(entry.name, o).turns, o.turns, entry.name .. " keeps the turn")
          goto continue
        end
        T.truthy(data, entry.name .. " in " .. name_of(o) .. ": " .. tostring(why))
        T.eq(#check.errors, #straight_check.errors, entry.name .. " errors, " .. name_of(o))
        T.eq(#check.flows, #straight_check.flows, entry.name .. " flows, " .. name_of(o))
        T.eq(#data.buildings, #straight.buildings, entry.name .. " buildings, " .. name_of(o))
        T.eq(#data.geometry, #straight.geometry, entry.name .. " tiles, " .. name_of(o))
        T.eq(#data.inputs, #straight.inputs, entry.name .. " inputs, " .. name_of(o))
        T.eq(#data.outputs, #straight.outputs, entry.name .. " outputs, " .. name_of(o))
        local mine = {}
        for _, port in ipairs(data.ports or {}) do mine[#mine + 1] = port.kind .. ":" .. port.item end
        table.sort(mine)
        T.same(mine, ports, entry.name .. " ports, " .. name_of(o))
        T.eq(data.turns, o.turns, "its turns")
        T.eq(data.mirror, o.mirror, "its mirror")
        ::continue::
      end
    end
  end)

  T.it("has its tiles where the turn puts them (planner.js: a tile x, y of a w x h shape goes to h-1-y, x)", function()
    for _, name in ipairs({ "IronFurnaces", "IronDrills", "SteamPowerRow4", "LabRow" }) do
      local entry
      for _, e in ipairs(LIBRARY.entries) do if(e.name == name) then entry = e end end
      local layout = type(entry.blueprint) == "table" and entry.blueprint[1] or entry.blueprint
      local straight = parse(entry, layout, nil)
      local w, h = extent(straight)
      local turned = parse(entry, layout, { turns = 1 })
      local expected = {}
      for key in pairs(tiles(straight)) do
        local x, y = key:match("(-?%d+),(-?%d+)")
        expected[(h - 1 - tonumber(y)) .. "," .. tonumber(x)] = true
      end
      T.same(tiles(turned), expected, name .. " turned a quarter")
      local mirrored = parse(entry, layout, { mirror = true })
      local flipped = {}
      for key in pairs(tiles(straight)) do
        local x, y = key:match("(-?%d+),(-?%d+)")
        flipped[(w - 1 - tonumber(x)) .. "," .. tonumber(y)] = true
      end
      T.same(tiles(mirrored), flipped, name .. " mirrored")
    end
  end)

  T.it("keeps the water in front of an offshore pump: the water tiles turn with the layout", function()
    local entry
    for _, e in ipairs(LIBRARY.entries) do if(e.name == "SteamPowerRow4") then entry = e end end
    local layout = type(entry.blueprint) == "table" and entry.blueprint[1] or entry.blueprint
    local straight = parse(entry, layout, nil)
    local _, h = extent(straight)
    local turned = parse(entry, layout, { turns = 1 })
    local expected = {}
    for key in pairs(tiles(straight, function(tile) return tile.tile == "water" end)) do
      local x, y = key:match("(-?%d+),(-?%d+)")
      expected[(h - 1 - tonumber(y)) .. "," .. tonumber(x)] = true
    end
    T.truthy(next(expected), "it needs water")
    T.same(tiles(turned, function(tile) return tile.tile == "water" end), expected, "the water tiles")
  end)

  T.it("sends and takes by belts that face the way the layout was turned", function()
    local straight = BlueprintLibrary.get("IronFurnaces", { turns = 0 })
    local head = straight.buildings[straight.port_in]
    T.eq(head.direction, defines.direction.south, "a belt line running south")
    local function facing(blueprint) return blueprint.buildings[blueprint.port_in].direction or defines.direction.north end
    for turns, expected in pairs({ [1] = defines.direction.west, [2] = defines.direction.north, [3] = defines.direction.east }) do
      local turned = BlueprintLibrary.get("IronFurnaces", { turns = turns })
      T.eq(facing(turned), expected, "its head after " .. turns .. " turns")
    end
    local mirrored = BlueprintLibrary.get("IronFurnaces", { mirror = true })
    T.eq(mirrored.buildings[mirrored.port_in].direction, defines.direction.south, "a mirror keeps the way the line runs")
  end)
end)

T.describe("BlueprintLibrary orientation", function()
  T.it("gives the blueprint of the base's orientation by default, the library's own with none", function()
    local own = BlueprintLibrary.get("IronFurnaces")
    T.falsy(own.turns ~= 0, "not turned")
    storage.orientation = { turns = 3, mirror = false }
    local east = BlueprintLibrary.get("IronFurnaces")
    T.eq(east.turns, 3, "turned for the base")
    T.eq(east.buildings[east.port_in].direction, defines.direction.east, "its head faces east")
    T.eq(BlueprintLibrary.listed()[1].turns, 3, "the whole list")
    T.eq(BlueprintLibrary.get("IronFurnaces", { turns = 0 }).turns, 0, "asked for the straight one")
    storage.orientation = nil
    T.eq(BlueprintLibrary.get("IronFurnaces").turns, 0, "straight again")
  end)

  T.it("makes each orientation once", function()
    T.truthy(BlueprintLibrary.get("IronDrills", { turns = 1 }) == BlueprintLibrary.get("IronDrills", { turns = 1 }), "the same table")
    T.truthy(BlueprintLibrary.get("IronDrills", { turns = 1 }) ~= BlueprintLibrary.get("IronDrills", { turns = 1, mirror = true }), "mirrored is another")
  end)
end)

T.describe("Blueprints in lines, the base turned", function()
  local manager

  T.before_each(function()
    Lab.reset()
    manager = ResourceManager:new()
    storage.resource_managers[1] = manager
    storage.belt_tries, storage.connect_belts_check, storage.rules_off = nil, nil, nil
    storage.orientation = nil
  end)

  local function stand(name, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    for _, building in ipairs(blueprint.buildings) do
      building.entity = Lab.surface().create_entity{ name = building.type, force = "player",
        position = { x + building.position.x, y + building.position.y }, direction = building.direction }
    end
    manager:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return blueprint
  end

  -- ore exactly under the drills of the blueprint standing at (x, y)
  local function ore_under(blueprint, x, y)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, tile in ipairs(blueprint.geometry) do
      if(tile.resource) then
        x0, x1 = math.min(x0, tile.position.x), math.max(x1, tile.position.x)
        y0, y1 = math.min(y0, tile.position.y), math.max(y1, tile.position.y)
      end
    end
    Lab.patch("iron-ore", x + x0, y + y0, x + x1, y + y1)
  end

  for turns, way in pairs({ [1] = "west", [2] = "north", [3] = "east" }) do
    T.it("puts a furnace block in line after a drill column in the way the lines run: " .. way, function()
      storage.orientation = { turns = turns, mirror = false }
      local o = Orientation.base()
      local column = BlueprintLibrary.get("IronDrills")
      ore_under(column, 0, 0)
      local player = Fakes.player{ surface = Lab.surface(), position = { x = 0, y = 0 } }
      stand("IronDrills", 0, 0)
      local task = BuildBlueprintTask:new{ blueprint = BlueprintLibrary.get("IronFurnaces") }
      local position = task:findLocation(player)
      T.truthy(position, "a spot")
      local placed = BuildBlueprintTask.corner_of(manager.sources[1].blueprint)
      T.truthy(placed, "the column's corner")
      local head = task.blueprint.buildings[task.blueprint.port_in]
      local tail = manager.sources[1].blueprint:entity(manager.sources[1].blueprint.port_out).position
      local at = { x = math.floor(position.x) + head.position.x, y = math.floor(position.y) + head.position.y }
      T.eq(Orientation.across(o, at.x, at.y), Orientation.across(o, tail.x, tail.y), "the same belt line")
      T.truthy(along(o, at.x, at.y) - along(o, tail.x, tail.y) >= 1, "beyond its end, the way the lines run")
      storage.orientation = nil
    end)
  end
end)
