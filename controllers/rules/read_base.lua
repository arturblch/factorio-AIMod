require 'controllers/rules/rule'
require 'util/logger'
require 'controllers/base_reading'

local log = Logger.makeLogger("BaseReading");

--[[
  ReadBase: the bot reads the base itself: what holds the next milestone, who brings it, how long the stock lasts
  (controllers/base_reading.lua), and writes it to its log. One rule acts on it, UpkeepQueue, by storage.base_feeds (what
  only the bot carries); with that one off the game is the same with this rule and without.
  Every `every` ticks one read of what the machines are at; every `window` ticks, on the full window, the conclusion, as
  the shares need some minutes to say anything: the five of tools/read-base.js. The window begins anew after each.
]]
ReadBase = Rule:new{name="read_base", where="AIMod.tick_bot",
  does="writes to the log what holds the next milestone, and keeps what only the bot carries for upkeep_queue",
  levels={every=600, window=18000}};

function ReadBase.tick(player, machine)
  if(game.tick % ReadBase.levels.every ~= 0 or not Rules.on(player, "read_base")) then return; end
  storage.base_reading = storage.base_reading or {};
  local state = storage.base_reading[player.index];
  if(state and game.tick > state.from) then BaseReading.sample(state, player); end
  if(state and game.tick % ReadBase.levels.window == 0) then
    -- (the order's own task, at the bottom of the stack, says which plan)
    local entry = machine.goals;
    while(entry and entry.next) do entry = entry.next; end
    local result = BaseReading.conclude(state, player, entry and entry.current.order);
    storage.base_feeds = storage.base_feeds or {};
    storage.base_feeds[player.index] = result and {want=result.goal.want, labs=result.lab_entities, feeds=result.feeds};
    for i, line in ipairs(BaseReading.lines(result)) do
      log(string.format("%.1f min: %s", game.tick / 3600, line), "INFO");
    end
    state = nil;
  end
  storage.base_reading[player.index] = state or BaseReading.new(player);
end
