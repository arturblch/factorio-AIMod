local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'
local LIBRARY = require 'blueprints/library'

local function string_of(key) return LIBRARY.blueprints[key] end
local function production_block_of(key, resource, product)
  return Blueprint.parse{ name = key, blueprint = string_of(key), resource = resource, product = product }
end
-- a blueprint string made in game from `blueprint` (a table)
local function encode(blueprint)
  return "0" .. helpers.encode_string(helpers.table_to_json{ blueprint = blueprint })
end
local function sorted(list, by)
  local copy = {}
  for i, v in ipairs(list) do copy[i] = v end
  table.sort(copy, by)
  return copy
end

T.describe("Blueprint.decode", function()
  T.it("reads a blueprint string", function()
    local blueprint = Blueprint.decode(string_of("burner-furnace"))
    T.eq(#blueprint.entities, 2, "entities")
    T.eq(blueprint.entities[1].name, "burner-mining-drill", "first")
  end)

  T.it("says what is wrong with anything else", function()
    local blueprint, problem = Blueprint.decode("hello")
    T.eq(blueprint, nil, "blueprint")
    T.truthy(problem:find("not a blueprint string"), problem)
    T.eq(Blueprint.decode("0" .. helpers.encode_string('{"blueprint_book": {}}')), nil, "a book")
  end)

  T.it("the game takes every string in the library", function()
    local inventory = game.create_inventory(1)
    for key, text in pairs(LIBRARY.blueprints) do
      inventory[1].set_stack{ name = "blueprint" }
      T.eq(inventory[1].import_stack(text), 0, key .. " imported")
      T.eq(#inventory[1].get_blueprint_entities(), #Blueprint.decode(text).entities, key .. " entities")
    end
    inventory.destroy()
  end)
end)

T.describe("Blueprint.parse", function()
  T.it("makes the same furnace production block as the old hand-written one", function()
    local production_block = production_block_of("burner-furnace", "iron-ore", "iron-plate")
    local ore, free = {}, {}
    for _, tile in ipairs(production_block.geometry) do
      local list = tile.resource and ore or free
      list[#list + 1] = tile.position.x .. "," .. tile.position.y .. (tile.resource and (":" .. tile.resource) or "")
    end
    T.same(ore, { "0,0:iron-ore", "0,1:iron-ore", "1,0:iron-ore", "1,1:iron-ore" }, "ore tiles")
    T.same(free, { "2,0", "2,1", "3,0", "3,1" }, "free tiles")
    T.same(production_block.buildings, {
      { type = "burner-mining-drill", position = { x = 1, y = 1 }, direction = defines.direction.east },
      { type = "stone-furnace", position = { x = 3, y = 1 } },
    }, "buildings")
    T.same(production_block.inputs, {
      { building = 1, type = "coal", slot = "fuel", ongoing = true },
      { building = 2, type = "coal", slot = "fuel", ongoing = true },
    }, "inputs")
    T.same(production_block.outputs, { { building = 2, type = "iron-plate", slot = "output" } }, "outputs")
  end)

  T.it("makes the same coal production block as the old hand-written one", function()
    local production_block = production_block_of("coal-pair", "coal", "coal")
    T.eq(#production_block.geometry, 8, "tiles")
    for _, tile in ipairs(production_block.geometry) do T.eq(tile.resource, "coal", "all coal") end
    T.same(production_block.buildings, {
      { type = "burner-mining-drill", position = { x = 1, y = 1 }, direction = defines.direction.east },
      { type = "burner-mining-drill", position = { x = 3, y = 1 }, direction = defines.direction.west },
    }, "buildings")
    T.same(production_block.inputs, { { building = 1, type = "coal", slot = "fuel", ongoing = false } }, "only the first is fueled to start")
    T.same(production_block.outputs, {
      { building = 1, type = "coal", slot = "fuel", keep = 5 },
      { building = 2, type = "coal", slot = "fuel", keep = 5 },
    }, "outputs")
  end)

  T.it("a ring of coal drills is fueled once, to start", function()
    local production_block = production_block_of("coal-ring4", "coal", "coal")
    T.eq(#production_block.geometry, 16, "a 4x4 patch")
    for _, tile in ipairs(production_block.geometry) do T.eq(tile.resource, "coal", "all coal") end
    T.same(production_block.inputs, { { building = 1, type = "coal", slot = "fuel", ongoing = false } }, "only the first")
    T.eq(#production_block.outputs, 4, "every drill's fuel")
    for _, output in ipairs(production_block.outputs) do T.eq(output.slot, "fuel", "fuel slot") end
    local ring = ProductionBlock:new(production_block):productionRate("coal")
    local pair = ProductionBlock:new(production_block_of("coal-pair", "coal", "coal")):productionRate("coal")
    T.near(ring, 2 * pair, 1e-9, "twice a pair")
  end)

  T.it("a column is pairs of drill and furnace", function()
    local column = ProductionBlock:new(production_block_of("furnace-column4", "iron-ore", "iron-plate"))
    local pair = ProductionBlock:new(production_block_of("burner-furnace", "iron-ore", "iron-plate"))
    T.near(column:productionRate("iron-plate"), 4 * pair:productionRate("iron-plate"), 1e-9, "four pairs")
    T.eq(#column.inputs, 8, "every building fueled")
    T.eq(#column.outputs, 4, "a furnace each")
    local ore = 0
    for _, tile in ipairs(column.geometry) do
      if(tile.resource) then ore = ore + 1 end
    end
    T.eq(ore, 16, "ore only under the drills")
    T.eq(#column.geometry, 32, "8x4 tiles")
  end)

  T.it("doesn't care where the blueprint was drawn", function()
    local blueprint = Blueprint.decode(string_of("burner-furnace"))
    for _, entity in ipairs(blueprint.entities) do
      entity.position = { x = entity.position.x + 10, y = entity.position.y - 7 }
    end
    local moved = Blueprint.parse{ name = "moved", blueprint = encode(blueprint), resource = "copper-ore" }
    T.same(moved.buildings, production_block_of("burner-furnace", "copper-ore").buildings, "buildings")
  end)

  T.it("says when a blueprint doesn't make the product", function()
    local production_block, problem = production_block_of("burner-furnace", "iron-ore", "copper-plate")
    T.eq(production_block, nil, "production block")
    T.truthy(problem:find("copper%-plate"), problem)
  end)
end)

T.describe("ProductionBlockLibrary from blueprints", function()
  T.it("has every listed production block", function()
    T.eq(#ProductionBlockLibrary.listed(), #LIBRARY.entries, "none left out")
    T.eq(ProductionBlockLibrary.get("BurnerToFurnace"), BurnerToFurnaceBlock, "by name")
  end)
end)

T.describe("ProductionBlockPlan", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
  end)

  T.it("draws the ore, the buildings, an outline and the name, and takes them away", function()
    local objects = ProductionBlockPlan.draw(BurnerToFurnaceBlock, { x = 10.5, y = 4.5 }, Lab.surface())
    -- 4 ore tiles; per building a box and an icon; the drill's facing; outline; name
    T.eq(#objects, 4 + 2 * 2 + 1 + 1 + 1, "objects")
    ProductionBlockPlan.clear(objects)
    for _, object in ipairs(objects) do T.falsy(object.valid, "gone") end
  end)

  T.it("is drawn while a production block is built and gone when the bot gives up", function()
    Lab.patch("iron-ore", 10, 10, 11, 11)
    local player = Fakes.player{ surface = Lab.surface(), items = { ["burner-mining-drill"] = 1, ["stone-furnace"] = 1 } }
    local machine = GoalMachine:new()
    local task = BuildProductionBlockTask:new{ production_block = BurnerToFurnaceBlock }
    machine:pushSingle(task)
    task:tick{ player = player, machine = machine }
    T.truthy(task.location and task.plan and #task.plan > 0, "drawn at the spot")
    local objects = task.plan
    task:fail(player, "test")
    T.eq(task.plan, nil, "plan")
    T.falsy(objects[1].valid, "gone")
  end)
end)

-- A blueprint string of `entities`, numbered in order.
local function blueprint_of(entities)
  for i, entity in ipairs(entities) do entity.entity_number = i end
  return encode{ item = "blueprint", entities = entities }
end
local function drill(x, y, direction) return { name = "burner-mining-drill", position = { x = x, y = y }, direction = direction } end
local function belt(x, y, direction) return { name = "transport-belt", position = { x = x + 0.5, y = y + 0.5 }, direction = direction } end
local function inserter(x, y, direction) return { name = "burner-inserter", position = { x = x + 0.5, y = y + 0.5 }, direction = direction } end
local function chest(x, y) return { name = "wooden-chest", position = { x = x + 0.5, y = y + 0.5 } } end
local function check(entities, resource)
  return Blueprint.parse{ name = "test", blueprint = blueprint_of(entities), resource = resource or "iron-ore" }
end
local E, S, W = defines.direction.east, defines.direction.south, defines.direction.west

T.describe("Blueprint checks", function()
  T.it("a drill dropping on the ground is an error", function()
    local _, _, checks = check{ drill(1, 1, E) }
    T.truthy(checks.errors[1]:find("drops its iron%-ore on the ground"), checks.errors[1])
  end)

  T.it("an inserter with nothing on either side is an error", function()
    local _, _, checks = check{ drill(1, 1, E), chest(2, 0), inserter(5, 5, W) }
    T.truthy(checks.errors[1]:find("has nothing to take from"), checks.errors[1])
  end)

  T.it("nothing the bot can take is an error", function()
    local _, _, checks = check{ drill(1, 1, S), belt(1, 2, E) }
    T.truthy(table.concat(checks.errors, "; "):find("nothing ends where the bot can take it"), table.concat(checks.errors, "; "))
  end)

  T.it("a belt nobody takes from, and one carrying nothing, are warnings", function()
    local _, _, checks = check{ drill(1, 1, E), chest(2, 0), drill(5, 1, S), belt(5, 2, E), belt(9, 9, E) }
    local text = table.concat(checks.warnings, "; ")
    T.truthy(text:find("transport%-belt 4 ends with iron%-ore that no inserter takes"), text)
    T.truthy(text:find("transport%-belt 5 carries nothing"), text)
  end)

  T.it("a library entry with errors is left out", function()
    for _, production_block in ipairs(ProductionBlockLibrary.listed()) do
      T.same(ProductionBlockLibrary.checks(production_block.name).errors, {}, production_block.name)
    end
  end)
end)
