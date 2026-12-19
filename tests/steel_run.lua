--[[
  The steel smelter in a real game: tools/run-headless.ps1 -Steel (with -Save <zip> to put it on the ground of a
  save, else on the start of a new map) copies the mod, appends `require 'tests/steel_run'` to the copy's control.lua
  and runs it. Not loaded by the mod itself.

  SteelSmelter is put on the first free ground found around the player (ground a save's base has left), on an
  electric energy interface beside one of its poles. Ore is put on its ore belt's head and coal on its coal head by
  the script, a belt's worth as the lines empty (as drills and a coal column would), and the chest at the end of
  the steel belt is emptied of what it has after each count. The test passes when, once the belts have filled, steel
  comes into the chest at 0.3 a second or more (six furnaces: 0.375) and every steel furnace has made some.
]]
local WARM, MEASURE = 7200, 7200 -- ticks for the belts to fill, then to count over
local PASS = 0.3                 -- steel a second

local state = { phase = "setup" }

local function say(text) log("[test] " .. text) end
local function fail(text) say(text); script.finish_test(false) end

-- every entity of the blueprint placed at (x, y), or nothing (and nothing left behind) if one does not fit
local function try_build(surface, blueprint, x, y)
  for _, building in ipairs(blueprint.buildings) do
    if not surface.can_place_entity{ name = building.type, force = "player",
      position = { x + building.position.x, y + building.position.y }, direction = building.direction } then
      return false
    end
  end
  for _, building in ipairs(blueprint.buildings) do
    building.entity = surface.create_entity{ name = building.type, force = "player",
      position = { x + building.position.x, y + building.position.y }, direction = building.direction }
  end
  return true
end

local function power(blueprint, surface)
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

-- the instantiated blueprint's positions are shifted from the source's: its tile (-9, 2), where the coal comes in,
-- is the belt with the lowest x and y; the other tiles are found from it (the source's tile coordinates)
local function origin(blueprint)
  local best
  for _, building in ipairs(blueprint.buildings) do
    if building.type == "transport-belt" then
      local p = building.position
      if not best or p.x < best.x or (p.x == best.x and p.y < best.y) then best = p end
    end
  end
  return best
end

-- the entity of a blueprint building at a tile of the blueprint (the source's tile coordinates)
local function at_tile(blueprint, x, y, kind)
  local o = origin(blueprint)
  for _, building in ipairs(blueprint.buildings) do
    if building.type == kind and math.floor(building.position.x - o.x + 0.01) == x + 9 and
      math.floor(building.position.y - o.y + 0.01) == y - 2 then
      return building.entity
    end
  end
end

local function setup(player)
  local surface = player.surface
  local blueprint = BlueprintLibrary.get("SteelSmelter"):instantiate()
  local centre = player.position
  local placed
  for ring = 1, 30 do
    for dx = -ring, ring do
      for dy = -ring, ring do
        if not placed and math.max(math.abs(dx), math.abs(dy)) == ring then
          if try_build(surface, blueprint, math.floor(centre.x) + dx * 4, math.floor(centre.y) + dy * 4) then
            placed = { x = math.floor(centre.x) + dx * 4, y = math.floor(centre.y) + dy * 4 }
          end
        end
      end
    end
    if placed then break end
  end
  if not placed then return fail("NO GROUND for the smelter around the player") end
  if not power(blueprint, surface) then return fail("NO POWER spot") end
  state.surface, state.blueprint, state.at = surface, blueprint, placed
  state.ore_head = at_tile(blueprint, 2, 2, "transport-belt")
  state.coal_head = at_tile(blueprint, -9, 2, "transport-belt")
  state.chest = nil
  state.iron, state.steel = {}, {}
  for _, building in ipairs(blueprint.buildings) do
    if building.type == "wooden-chest" then state.chest = building.entity end
    if building.type == "stone-furnace" then
      -- iron furnaces stand east of the plate belt (x >= -2), steel furnaces west of it
      if building.position.x - origin(blueprint).x > 5 then state.iron[#state.iron + 1] = building.entity
      else state.steel[#state.steel + 1] = building.entity end
    end
  end
  if not (state.ore_head and state.coal_head and state.chest) then return fail("NO HEAD or CHEST found in the blueprint") end
  state.phase, state.started = "running", game.tick
  say("smelter of " .. #blueprint.buildings .. " buildings at " .. placed.x .. ", " .. placed.y .. ", " ..
    #state.iron .. " iron and " .. #state.steel .. " steel furnaces")
end

local function feed(belt, item)
  for index = 1, 2 do
    local line = belt.get_transport_line(index)
    if line.can_insert_at_back() then line.insert_at_back({ name = item, count = 1 }) end
  end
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

local function made(list)
  local worked = 0
  for _, furnace in ipairs(list) do
    if furnace.products_finished > 0 then worked = worked + 1 end
  end
  return worked
end

local function belt_contents(blueprint, x, ys)
  local parts = {}
  for _, y in ipairs(ys) do
    local belt = at_tile(blueprint, x, y, "transport-belt")
    if belt then
      local items = {}
      for index = 1, 2 do
        for _, stack in ipairs(belt.get_transport_line(index).get_contents()) do
          items[#items + 1] = index .. ":" .. stack.name .. "=" .. stack.count
        end
      end
      table.sort(items)
      parts[#parts + 1] = y .. "[" .. table.concat(items, " ") .. "]"
    end
  end
  return table.concat(parts, " ")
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
  -- the lines the drills and the coal column would fill
  feed(state.ore_head, "iron-ore")
  feed(state.coal_head, "coal")
  local elapsed = event.tick - state.started
  if elapsed == WARM then state.before = state.chest.get_inventory(defines.inventory.chest).get_item_count("steel-plate") end
  if elapsed == WARM + MEASURE then
    local steel = state.chest.get_inventory(defines.inventory.chest).get_item_count("steel-plate")
    local rate = (steel - state.before) / (MEASURE / 60)
    say(string.format("%.3f steel/s, %d of %d steel furnaces and %d of %d iron furnaces made something", rate,
      made(state.steel), #state.steel, made(state.iron), #state.iron))
    say("iron furnaces: " .. statuses(state.iron))
    say("steel furnaces: " .. statuses(state.steel))
    say("plate belt (x -4): " .. belt_contents(state.blueprint, -4, { 3, 4, 5, 6, 7, 10, 14, 16 }))
    say("steel belt (x -9): " .. belt_contents(state.blueprint, -9, { 5, 10, 16, 17 }))
    local ok = rate >= PASS and made(state.steel) == #state.steel
    say(ok and "COMPLETED" or "TOO LITTLE STEEL")
    script.finish_test(ok)
  end
end)
