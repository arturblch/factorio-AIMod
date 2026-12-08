--[[
  The drill pair and its furnace line in a real game: tools/run-headless.ps1
  -Smelter copies the mod, appends `require 'tests/smelter_run'` to the copy's
  control.lua and runs it like a scenario. Not loaded by the mod itself.

  On the empty lab surface IronDrillPair stands on a patch of iron ore and
  IronFurnaceLine twelve tiles after it, off to the side; the belt between is the
  one connect_belts would route. Both run on electric energy interfaces, the
  furnaces on coal put into them. The test passes when, once the belts have
  filled, 24 furnaces' worth of plates comes off the plate belt's end: more than
  one drill column alone could give (4.5 ore/s), so the splitter merges both.
]]
local Lab = require 'tests/lib/lab'

local WARM, MEASURE = 5400, 3600 -- ticks for the belts to fill, then to count over
local PASS = 7.2                 -- plates a second (24 stone furnaces: 7.5)

local state = { phase = "setup" }

local function say(text) log("[test] " .. text) end
local function fail(text) say(text); script.finish_test(false) end

local function build(name, x, y)
  local surface = Lab.surface()
  local blueprint = BlueprintLibrary.get(name):instantiate()
  for _, building in ipairs(blueprint.buildings) do
    building.entity = surface.create_entity{ name = building.type, force = "player",
      position = { x + building.position.x, y + building.position.y }, direction = building.direction }
    if not building.entity then
      fail("NO ENTITY: " .. building.type .. " of " .. name .. " at " .. building.position.x .. ", " .. building.position.y)
      return nil
    end
  end
  return blueprint
end

-- an electric energy interface beside one of the blueprint's poles
local function power(blueprint)
  local surface = Lab.surface()
  for _, building in ipairs(blueprint.buildings) do
    if building.type == "small-electric-pole" then
      local at = building.entity.position
      for r = 2, 3 do
        for dx = -r, r do
          for dy = -r, r do
            local where = { name = "electric-energy-interface", force = "player", position = { at.x + dx, at.y + dy } }
            if surface.can_place_entity(where) then
              local source = surface.create_entity(where)
              if source.is_connected_to_electric_network() then
                source.power_production = 5000000 / 60
                return true
              end
              source.destroy()
            end
          end
        end
      end
    end
  end
  return false
end

local function setup(player)
  local surface = Lab.surface()
  Lab.reset()
  Lab.patch("iron-ore", 0, 0, 15, 17)
  local pair = build("IronDrillPair", 0, 0)
  if not pair then return end
  local out = pair:entity(pair.port_out)
  -- the furnace line below and east: the head's behind tile three tiles east of the end's line
  local line_at = { x = math.floor(out.position.x) - 2, y = math.floor(out.position.y) + 12 }
  local line = build("IronFurnaceLine", line_at.x, line_at.y)
  if not line then return end
  local head = line:entity(line.port_in)
  local here = { surface = surface, force = player.force, index = player.index }
  player.force.technologies["logistics"].researched = true
  local path = ConnectBelts.route(here, { entity = out }, { entity = head })
  if not path then return fail("NO WAY from the drills to the furnaces") end
  path[#path].direction = head.direction
  for _, step in ipairs(path) do
    surface.create_entity{ name = step.type or "transport-belt", force = "player", position = step.position,
      direction = step.direction, type = step.belt_end }
  end
  if not ConnectBelts.reaches(out, head) then return fail("THE BELT does not reach the head") end
  if not (power(pair) and power(line)) then return fail("NO POWER spot") end
  state.furnaces = {}
  for _, building in ipairs(line.buildings) do
    if building.type == "stone-furnace" then
      building.entity.get_fuel_inventory().insert{ name = "coal", count = 30 }
      state.furnaces[#state.furnaces + 1] = building.entity
    end
  end
  state.pair, state.line = pair, line
  state.phase, state.started = "running", game.tick
  say("pair of " .. #pair.buildings .. " and line of " .. #line.buildings .. " buildings, a belt of " .. #path)
end

local function plates()
  return game.forces.player.get_item_production_statistics(Lab.surface()).get_input_count("iron-plate")
end

local function statuses(list)
  local counts, parts = {}, {}
  for _, entity in ipairs(list) do
    for name, value in pairs(defines.entity_status) do
      if value == entity.status then counts[name] = (counts[name] or 0) + 1 end
    end
  end
  for name, n in pairs(counts) do parts[#parts + 1] = name .. " " .. n end
  table.sort(parts)
  return table.concat(parts, ", ")
end

script.on_event(defines.events.on_tick, function(event)
  local player = game.get_player(1)
  if not (player and player.valid and player.character) then return end
  if state.phase == "setup" then
    state.phase = "broken"
    setup(player)
    return
  end
  if state.phase ~= "running" then return end
  -- the plate belt's end is emptied, as if its plates went on
  if event.tick % 10 == 0 then
    local last = state.line:entity(state.line.port_out)
    last.get_transport_line(1).clear()
    last.get_transport_line(2).clear()
  end
  if event.tick - state.started == WARM then state.before = plates() end
  if event.tick - state.started == WARM + MEASURE then
    local rate = (plates() - state.before) / (MEASURE / 60)
    local worked = 0
    for _, furnace in ipairs(state.furnaces) do
      if furnace.products_finished > 0 then worked = worked + 1 end
    end
    local drills = {}
    for _, building in ipairs(state.pair.buildings) do
      if building.type == "electric-mining-drill" then drills[#drills + 1] = building.entity end
    end
    say(string.format("%.2f plates/s, %d of %d furnaces smelted", rate, worked, #state.furnaces))
    say("furnaces: " .. statuses(state.furnaces))
    say("drills: " .. statuses(drills))
    local ok = rate >= PASS and worked == #state.furnaces
    say(ok and "COMPLETED" or "TOO FEW PLATES")
    script.finish_test(ok)
  end
end)
