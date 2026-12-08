--[[
  A belt in a real game: tools/run-headless.ps1 -Belt copies the mod, appends
  `require 'tests/belt_run'` to the copy's control.lua and runs it like a
  scenario (headless, with a player). Not loaded by the mod itself.

  On the empty lab surface (tests/lib/lab.lua): a burner drill on iron ore, a
  burner inserter and a chest it drops into, ten tiles apart, a stone wall
  across the way, logistics researched. The line is the router's
  (ConnectBelts.route, Router) with an underground pair under the wall, laid by
  the character walking round it. The test passes when ore has gone along the
  belt into the chest.
]]
local Lab = require 'tests/lib/lab'

local LAY_LIMIT = 3600    -- ticks the bot has to lay the line
local CARRY_TICKS = 3600 -- ticks the belt has to carry ore into the chest

local state = { phase = "setup" }

local function say(text) log("[test] " .. text) end

local function chest_ore(chest)
  return chest.get_inventory(defines.inventory.chest).get_item_count("iron-ore")
end

local function fail(text)
  say(text)
  script.finish_test(false)
end

local function setup(player)
  Lab.reset()
  local surface = Lab.surface()
  storage.resource_managers = { [player.index] = ResourceManager:new() }
  storage.goal_machines = { [player.index] = GoalMachine:new() }
  Lab.patch("iron-ore", 0, 0, 1, 1)
  local drill = surface.create_entity{ name = "burner-mining-drill", position = { 1, 1 }, direction = defines.direction.east, force = "player" }
  drill.get_fuel_inventory().insert{ name = "coal", count = 20 }
  local inserter = surface.create_entity{ name = "burner-inserter", position = { 11.5, 1.5 }, direction = defines.direction.east, force = "player" }
  inserter.get_fuel_inventory().insert{ name = "coal", count = 10 }
  state.chest = surface.create_entity{ name = "wooden-chest", position = inserter.drop_position, force = "player" }
  player.force.technologies["logistics"].researched = true
  for y = -8, 10 do
    surface.create_entity{ name = "stone-wall", position = { 6.5, y + 0.5 }, force = "player" }
  end
  -- the line's own ends: a belt where the drill drops and one the inserter
  -- picks from (east of it: the line comes in from the north)
  local first = surface.create_entity{ name = "transport-belt", position = drill.drop_position, direction = defines.direction.east, force = "player" }
  local last = surface.create_entity{ name = "transport-belt", position = inserter.pickup_position, direction = defines.direction.south, force = "player" }
  player.teleport({ 3, 6 }, surface)
  player.get_main_inventory().insert{ name = "transport-belt", count = 40 }
  player.get_main_inventory().insert{ name = "underground-belt", count = 10 }
  local path = ConnectBelts.route(player, { entity = first }, { entity = last }, nil)
  if not path then fail("NO BELT: no route") return end
  path[#path].direction = last.direction
  local under = 0
  for _, step in ipairs(path) do if step.belt_end then under = under + 1 end end
  if under ~= 2 then fail("NO BELT: the route has " .. under .. " underground ends, not a pair") return end
  say("belt of " .. #path .. " tiles from " .. path[1].position.x .. ", " .. path[1].position.y ..
    " to " .. path[#path].position.x .. ", " .. path[#path].position.y)
  storage.goal_machines[player.index]:pushSingle(LayBeltTask:new{ path = path })
  state.phase, state.started = "laying", game.tick
end

script.on_event(defines.events.on_tick, function(event)
  local player = game.get_player(1)
  if not (player and player.valid and player.character) then return end
  if state.phase == "setup" then
    setup(player)
    return
  end
  local machine = storage.goal_machines[player.index]
  if state.phase == "laying" then
    if machine:achieved{ player = player } then
      state.phase, state.laid = "carrying", game.tick
      say("laid in " .. (game.tick - state.started) .. " ticks, belts left in hand: " ..
        player.get_main_inventory().get_item_count("transport-belt") .. ", underground " ..
        player.get_main_inventory().get_item_count("underground-belt"))
    elseif game.tick - state.started > LAY_LIMIT then
      fail("TIME LIMIT: the belt was not laid in " .. LAY_LIMIT .. " ticks")
    else
      AIMod.tick_bot(player, machine)
    end
  elseif state.phase == "carrying" then
    local ore = chest_ore(state.chest)
    if ore > 0 then
      say("ore in the chest at t=" .. game.tick .. ": " .. ore .. ", " .. (game.tick - state.laid) .. " ticks after the belt was laid")
      say("COMPLETED")
      script.finish_test(true)
    elseif game.tick - state.laid > CARRY_TICKS then
      fail("TIME LIMIT: no ore reached the chest in " .. CARRY_TICKS .. " ticks")
    end
  end
end)
