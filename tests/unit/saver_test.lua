local T = require 'tests/lib/testing'
local Lab = require 'tests/lib/lab'
local Saver = require 'tests/saver'

T.describe("Saves of a headless run", function()
  T.it("are due once their minute has come, each once, and the last is told", function()
    local at, saved = {5, 10}, {}
    local due, last = Saver.due(at, saved, 5 * 3600 - 1)
    T.eq(#due, 0, "too early"); T.falsy(last, "both to come")
    due, last = Saver.due(at, saved, 5 * 3600)
    T.eq(due[1], 5, "the first"); T.falsy(last, "one to come")
    saved[5] = true
    due, last = Saver.due(at, saved, 10 * 3600 + 7)
    T.eq(#due, 1, "not the first again"); T.eq(due[1], 10, "the second"); T.truthy(last, "none to come")
  end)

  T.it("count what the character crafts", function()
    local before = Saver.queued({{recipe = "copper-cable", count = 3, prerequisite = true}, {recipe = "electronic-circuit", count = 2},
      {recipe = "copper-cable", count = 1}})
    T.eq(before["copper-cable"], 4, "of one recipe together")
    local done = Saver.crafted(before, {["copper-cable"] = 1, ["electronic-circuit"] = 2})
    T.eq(done["copper-cable"], 3, "those gone from the queue")
    T.eq(done["electronic-circuit"], nil, "none of what is still in it")
    T.eq(Saver.crafted(before, Saver.queued(nil))["electronic-circuit"], 2, "all with the queue empty")
  end)

  T.it("are played by a character that answers as the player", function()
    local surface = Lab.surface()
    local character = surface.create_entity{name = "character", position = {0, 0}, force = "player"}
    local player = Saver.stand_in(character)
    player.insert{name = "iron-plate", count = 20}
    T.eq(player.get_main_inventory().get_item_count("iron-plate"), 20, "inventory")
    T.eq(player.begin_crafting{recipe = "iron-gear-wheel", count = 2}, 2, "crafts")
    T.eq(player.crafting_queue_size, 1, "craft queue")
    player.character_crafting_speed_modifier = 1
    T.eq(character.character_crafting_speed_modifier, 1, "what is set goes to the character")
    T.eq(player.index, 1, "index")
    T.truthy(AIMod.can_act(player), "the bot can act")
    local wrapped = Saver.game_with(game, player)
    T.eq(wrapped.get_player(1), player, "player 1 of the game")
    T.eq(wrapped.tick, game.tick, "the rest is the game's")
    character.destroy()
    T.falsy(AIMod.can_act(player), "not once it is dead")
  end)
end)
