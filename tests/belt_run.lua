--[[
  A belt in a real game: tools/run-headless.ps1 -Belt copies the mod, appends
  `require 'tests/belt_run'` to the copy's control.lua and runs it like a
  scenario (headless, with a player). Not loaded by the mod itself.

  On the empty lab surface (tests/lib/lab.lua): a burner drill on iron ore, a
  burner inserter and a chest it drops into, ten tiles apart. The bot lays the
  belt line between the drill and the inserter (LayBeltTask.connect, the
  character walks and places every belt), then the game runs for a while. The
  test passes when ore has gone along the belt into the chest.
]]
local Lab = require 'tests/lib/lab'

local LAY_LIMIT = 3600    -- ticks the bot has to lay the line
local CARRY_TICKS = 3600 -- ticks the belt has to carry ore into the chest

local state = { phase = "setup" }

local function say(text) log("[test] " .. text) end

local function chest_ore(chest)
  return chest.get_inventory(defines.inventory.chest).get_item_count("iron-ore")
end

local function setup(player)
  local surface = Lab.surface()
  Lab.reset()
  storage.resource_managers = { [player.index] = ResourceManager:new() }
  storage.goal_machines = { [player.index] = GoalMachine:new() }
  Lab.patch("iron-ore", 0, 0, 1, 1)
  local drill = surface.create_entity{ name = "burner-mining-drill", position = { 1, 1 }, direction = defines.direction.east, force = "player" }
  drill.get_fuel_inventory().insert{ name = "coal", count = 20 }
  local inserter = surface.create_entity{ name = "burner-inserter", position = { 11.5, 1.5 }, direction = defines.direction.east, force = "player" }
  inserter.get_fuel_inventory().insert{ name = "coal", count = 10 }
  state.chest = surface.create_entity{ name = "wooden-chest", position = inserter.drop_position, force = "player" }
  player.teleport({ 6, 6 }, surface)
  player.get_main_inventory().insert{ name = "transport-belt", count = 40 }
  local task, reason = LayBeltTask.connect(drill, inserter)
  if not task then
    say("NO BELT: " .. tostring(reason))
    script.finish_test(false)
    return
  end
  say("belt of " .. #task.path .. " tiles from " .. task.path[1].position.x .. ", " .. task.path[1].position.y ..
    " to " .. task.path[#task.path].position.x .. ", " .. task.path[#task.path].position.y)
  storage.goal_machines[player.index]:pushSingle(task)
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
        player.get_main_inventory().get_item_count("transport-belt"))
    elseif game.tick - state.started > LAY_LIMIT then
      say("TIME LIMIT: the belt was not laid in " .. LAY_LIMIT .. " ticks")
      script.finish_test(false)
    else
      AIMod.tick_bot(player, machine)
    end
  elseif state.phase == "carrying" then
    local ore = chest_ore(state.chest)
    if ore > 0 then
      say("COMPLETED at t=" .. game.tick .. ": " .. ore .. " iron ore in the chest, " .. (game.tick - state.laid) .. " ticks after the belt was laid")
      script.finish_test(true)
    elseif game.tick - state.laid > CARRY_TICKS then
      say("TIME LIMIT: no ore reached the chest in " .. CARRY_TICKS .. " ticks")
      script.finish_test(false)
    end
  end
end)
