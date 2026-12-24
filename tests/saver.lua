--[[
  Saves from a headless run (tools/run-headless.ps1 -SaveAt). `--test-scenario` writes none whatever a script asks,
  a server does (game.server_save); but a server without a screen has no player, and the bot is one. So here the bot
  plays a character with no player: `game.get_player(1)` gives a stand-in, which answers as the player and passes the
  rest (inventory, crafting, walking, mining) on to the character: what a player does with it is LuaControl's, which
  the character has as well.

  Loaded by tests/scenario_test.lua, after the mod's own handlers. The script puts two globals before it:
   - AIMOD_SAVE_AT: {minutes of game time}; nil: no server, only a save made so is taken up (Saver.adopt)
   - AIMOD_SAVE_ONLY: end the run after the last save

  What a player's hands do and a character's don't is made up for here: what it crafts goes into the production
  statistics and sets off the research triggers (Saver.crafted; without it the first lab was made for ever). Not made up
  for: the events of hand mining and crafting (a record lacks its "craft", "pick" and "got" lines), and chance (what a rock
  gives): such a game is not the test's game of the same seed tick for tick, only one like it.

  storage.saver = {character= (LuaEntity), saved= {[minute] = true}, queue= {[recipe] = crafts queued}}, gone once a real player has the character: with
  `--test-save` there is one, who gets it on the first tick and plays on (as any run from a save).
]]
local Saver = {}

Saver.SPEED = 1000 -- a server keeps to the game's speed, a test does not

-- A stand-in for a player with `character`: its own answers, and the character's for everything else.
function Saver.stand_in(character)
  local own = {index = 1, name = "saver", connected = true, valid = true, controller_type = defines.controllers.character,
    print = function(message) log{"", "[player] ", message} end}
  return setmetatable({}, {
    __index = function(_, key)
      if own[key] ~= nil then return own[key] end
      if key == "character" then return character.valid and character or nil end
      return character[key]
    end,
    __newindex = function(_, key, value) character[key] = value end,
  })
end

-- `real` (the game) with `player` as its player 1.
function Saver.game_with(real, player)
  return setmetatable({}, {
    __index = function(_, key)
      if key == "get_player" then return function(index) return index == 1 and player or real.get_player(index) end end
      return real[key]
    end,
    __newindex = function(_, key, value) real[key] = value end,
  })
end

-- {[recipe] = crafts} of a craft queue (LuaControl.crafting_queue), those of the intermediate products too.
function Saver.queued(queue)
  local totals = {}
  for _, entry in pairs(queue or {}) do totals[entry.recipe] = (totals[entry.recipe] or 0) + entry.count end
  return totals
end

-- {[recipe] = crafts} done since the queue held `before` (nothing being added to it or cancelled meanwhile).
function Saver.crafted(before, now)
  local done = {}
  for recipe, count in pairs(before) do
    if count > (now[recipe] or 0) then done[recipe] = count - (now[recipe] or 0) end
  end
  return done
end

local function ready(tech)
  if tech.researched or not tech.enabled then return false end
  for _, prerequisite in pairs(tech.prerequisites) do
    if not prerequisite.researched then return false end
  end
  return true
end

-- Counts what the character has crafted since the last look as a player's crafts are counted.
local function count_crafts()
  local saver = storage.saver
  local character = saver.character
  if not character.valid then return end
  local now = Saver.queued(character.crafting_queue_size > 0 and character.crafting_queue)
  local force = character.force
  local statistics = force.get_item_production_statistics(character.surface)
  for name, crafts in pairs(Saver.crafted(saver.queue or {}, now)) do
    local recipe = prototypes.recipe[name]
    for _, ingredient in pairs(recipe.ingredients) do statistics.on_flow(ingredient.name, -crafts * ingredient.amount) end
    for _, product in pairs(recipe.products) do
      statistics.on_flow(product.name, crafts * product.amount)
      for _, tech in pairs(force.technologies) do
        local item, count = ResearchTriggerTask.trigger(tech)
        if item == product.name and ready(tech) and statistics.get_input_count(item) >= count then
          tech.researched = true
        end
      end
    end
  end
  saver.queue = now
end

-- The minutes of `at` due at `tick` and not in `saved`, and whether that leaves none.
function Saver.due(at, saved, tick)
  local due, left = {}, false
  for _, minute in ipairs(at) do
    if not saved[minute] then
      if tick >= minute * 3600 then due[#due + 1] = minute else left = true end
    end
  end
  return due, not left
end

-- The character a scenario's player starts with: where he does, with what he has, the map known as far (freeplay).
local function new_character()
  local surface, force = game.surfaces[1], game.forces.player
  local spawn = force.get_spawn_position(surface)
  force.chart(surface, {{spawn.x - 200, spawn.y - 200}, {spawn.x + 200, spawn.y + 200}})
  local at = surface.find_non_colliding_position("character", spawn, 32, 0.5) or spawn
  local character = surface.create_entity{name = "character", position = at, force = force}
  for name, count in pairs(remote.call("freeplay", "get_created_items")) do character.insert{name = name, count = count} end
  return character
end

-- A real player takes the character of a save over, in place of the one he came with.
function Saver.adopt(player)
  local character, came_with = storage.saver.character, player.character
  if not (character and character.valid) then return end
  player.set_controller{type = defines.controllers.character, character = character}
  if came_with and came_with.valid and came_with ~= character then came_with.destroy() end
  storage.saver = nil
  game.speed = 1
  log("[test] the player has the character of the save")
end

-- Before everything else of a tick: whose the character is.
local wrapped = false -- plain local: a save loads with the real game back
function Saver.tick_start()
  if wrapped then return count_crafts() end
  local player = game.get_player(1)
  if player then
    if storage.saver then Saver.adopt(player) end
    return
  end
  if not AIMOD_SAVE_AT then return end
  local fresh = not storage.saver
  if fresh then storage.saver = {character = new_character(), saved = {}} end
  game.speed = Saver.SPEED
  wrapped = true
  game = Saver.game_with(game, Saver.stand_in(storage.saver.character))
  if fresh then AIMod.setup_bot(game.get_player(1)) end
end

-- After everything else of a tick: the saves due. Whether the run is to end now: the tick after the last save, as the
-- game writes it once the tick is over, and would write the pause of Saver.finish into it.
local all_saved = false
function Saver.tick_end(tick)
  if not wrapped then return false end
  if all_saved then return AIMOD_SAVE_ONLY == true end
  count_crafts() -- (what was queued this tick is known from here on)
  local due, last = Saver.due(AIMOD_SAVE_AT, storage.saver.saved, tick)
  for _, minute in ipairs(due) do
    storage.saver.saved[minute] = true
    game.server_save("min" .. minute)
    log("[test] saved min" .. minute .. " at t=" .. tick)
  end
  all_saved = AIMOD_SAVE_ONLY == true and last
  return false
end

-- The run is over. A test ends by it; a server is told to stop by the script, which waits for this file.
function Saver.finish(passed)
  script.finish_test(passed)
  if not wrapped then return end
  helpers.write_file("ended.txt", passed and "passed" or "failed")
  game.tick_paused = true
end

return Saver
