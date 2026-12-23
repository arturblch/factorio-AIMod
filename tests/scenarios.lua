--[[
  The scenarios of tests/scenario_test.lua (run-headless.ps1 -Scenario): what
  the bot is to reach, and in how many minutes of game time. A run fails when
  the goal isn't reached by then, when the bot stalls (see `stall_minutes`), gives
  up on something, dies, or storage can't be saved.

   - milestones: the last of the replay's milestones (blueprints/milestones.lua)
     to reach; the ones before it come on the way
   - rocket: launch a rocket (every milestone up to the silo comes first)
   - neither: endless development; passes when the minutes are up
   - minutes: the time limit of the scenario
]]
return {
  stall_minutes = 20, -- a run with no blueprint placed and no twentieth of a technology researched for this long has hung
  default = "automation",
  list = {
    ["automation"] = {milestones = "automation", minutes = 25},
    ["electric-mining-drill"] = {milestones = "electric-mining-drill", minutes = 40},
    ["steel-processing"] = {milestones = "steel-processing", minutes = 75},
    ["logistic-science-pack"] = {milestones = "logistic-science-pack", minutes = 90},
    ["oil-gathering"] = {milestones = "oil-gathering", minutes = 150},
    ["chemical-science-pack"] = {milestones = "chemical-science-pack", minutes = 240},
    ["processing-unit"] = {milestones = "processing-unit", minutes = 200}, -- the blue science and its copies
    ["rocket"] = {rocket = true, minutes = 480},
    ["endless"] = {minutes = 60},
  },
};
