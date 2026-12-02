-- Written by tools/speedrun-opening.js from zaspar-1-59-actions.jsonl: the burner
-- opening of a speedrun, which ends with its first boiler at minute 6.3.
-- What the opening test (tests/scenario_test.lua, an order with
-- `check = "opening"`) checks and when it stops.
--  - counted: burner mining drills by the ore under them, and stone furnaces,
--    standing (and, in brackets in the log, with fuel);
--  - at: the speedrun's counts at each minute, printed beside the bot's;
--  - goal: the counts at the end of the opening; `reached` the speedrun's
--    minute for each;
--  - stop: the run PASSES the moment every goal count stands; it FAILS at
--    `limit_minutes`, after `stall_minutes` with no counted building added,
--    when the bot gives up a module, dies, or storage can't be saved.
return {
  keys = {"iron", "copper", "coal", "stone", "furnaces"},
  at = {
    [1] = {iron=2, copper=0, coal=0, stone=0, furnaces=2},
    [2] = {iron=3, copper=0, coal=0, stone=0, furnaces=3},
    [3] = {iron=13, copper=0, coal=0, stone=0, furnaces=16},
    [4] = {iron=16, copper=0, coal=10, stone=0, furnaces=16},
    [5] = {iron=16, copper=0, coal=24, stone=0, furnaces=16},
    [6] = {iron=16, copper=8, coal=24, stone=4, furnaces=24},
  },
  goal = {iron=16, copper=8, coal=24, stone=4, furnaces=24},
  reached = {iron=3.1, copper=5.2, coal=4.6, stone=5.8, furnaces=5.3},
  stop = {limit_minutes = 15, stall_minutes = 3},
};
