local T = require 'tests/lib/testing'
local Fakes = require 'tests/lib/fakes'
local Lab = require 'tests/lib/lab'

-- The block of tools/make-refinery-advanced.js: what stands on which pipe, and what the one fluid in and one fluid out
-- the library knows make of it. That it works: tests/science_run.lua, phase oil.
T.describe("Advanced oil processing", function()
  T.before_each(function()
    Lab.reset()
    storage.resource_managers[1] = ResourceManager:new()
    storage.pipes_laid, storage.pipes_broke, storage.bad_spots, storage.pipes_look = nil, nil, nil, nil
  end)

  local function stand(name, x, y)
    local blueprint = BlueprintLibrary.get(name):instantiate()
    for _, b in ipairs(blueprint.buildings) do
      b.entity = Lab.surface().create_entity{ name = b.type, position = { x + b.position.x, y + b.position.y },
        direction = b.direction, recipe = b.recipe, force = "player" }
      T.truthy(b.entity, b.type .. " stands")
    end
    storage.resource_managers[1]:register_source(BlueprintResourceSource:new{ blueprint = blueprint })
    return blueprint
  end

  -- every fluid box a recipe uses joined, each to one fluid's segment; the segments apart
  local function check(blueprints)
    local of, ids = {}, {}
    for _, blueprint in ipairs(blueprints) do
      for _, b in ipairs(blueprint.buildings) do
        if b.recipe then
          for box = 1, b.entity.fluids_count do
            local fluid = b.entity.get_fluid_filter(box).name
            local joined = false
            for _, connection in ipairs(b.entity.get_fluid_box_pipe_connections(box)) do
              if connection.target then
                joined = true
                local id = connection.target.get_fluid_segment_id(connection.target_fluidbox_index)
                T.eq(of[id] or fluid, fluid, "one fluid on a pipe")
                T.eq(ids[fluid] or id, id, "one pipe for " .. fluid)
                of[id], ids[fluid] = fluid, id
              end
            end
            T.truthy(joined, fluid .. " of " .. b.recipe .. " joined")
          end
        end
      end
    end
    return ids
  end
  local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

  T.it("keeps the six fluids apart, every fluid box in use on its own", function()
    T.eq(count(check({ stand("RefineryAdvanced", -10, -10) })), 6)
    Lab.reset()
    T.eq(count(check({ stand("RefineryAdvanced3", -10, -10) })), 6)
  end)

  T.it("is one refinery on basic processing first, the rest on the ground kept", function()
    local start = stand("RefineryStart", -10, -10)
    T.eq(count(check({ start })), 2, "crude and gas")
    local rest = stand("RefineryRest", -10, -10)
    for _, b in ipairs(start.buildings) do
      if b.recipe then b.entity.set_recipe("advanced-oil-processing") b.recipe = "advanced-oil-processing" end
    end
    T.eq(count(check({ start, rest })), 6)
  end)

  for _, name in ipairs({ "RefineryStart", "RefineryAdvanced" }) do
    T.it("takes its crude and sends its gas by the lines of connect_pipes: " .. name, function()
      local port = stand("OilPort", -35, -35)
      local block = stand(name, -15, -15)
      local plant = stand("PlasticPlant", 15, 20)
      local player = Fakes.player{ surface = Lab.surface() }
      local lines = 0
      for _ = 1, 4 do
        storage.pipes_look = nil
        local tasks = ConnectPipes:run{ player = player }
        if not tasks then break end
        lines = lines + 1
        for _, step in ipairs(tasks[1].path) do
          T.truthy(Lab.surface().create_entity{ name = step.type or "pipe", position = step.position, direction = step.direction, force = "player" })
        end
      end
      T.eq(lines, 2, "lines")
      local ids = check({ block })
      T.eq(ids["crude-oil"], port.buildings[1].entity.get_fluid_segment_id(1), "crude")
      T.eq(ids["petroleum-gas"], plant.buildings[4].entity.get_fluid_segment_id(1), "gas")
      if name == "RefineryStart" then -- the rest still finds its tiles
        local rest = stand("RefineryRest", -15, -15)
        for _, b in ipairs(block.buildings) do
          if b.recipe then b.entity.set_recipe("advanced-oil-processing") b.recipe = "advanced-oil-processing" end
        end
        T.eq(count(check({ block, rest })), 6)
      end
    end)
  end
end)
