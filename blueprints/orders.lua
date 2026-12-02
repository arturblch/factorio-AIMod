--[[
  Build orders: the queue of modules BuildOrderTask builds. "replay", the
  default, follows the plan factorio_solver (the neighbouring project) found
  for a speedrun replay's blocks (STAGES.md); the "steel" orders its
  plans on the modules of blueprints/library.lua (docs/mod-port.md
  there). The mod takes only the order, not the solver's times.

  {<name> = {<module name>, ..., research = {<technology>, ...}}}, the modules
  in the order to start them; `research` (optional, default
  BuildOrderTask.RESEARCH) what to research, prerequisites coming by
  themselves. The first module is the one the starting drill and furnace make.
]]
local MILESTONES = require 'blueprints/milestones';

-- the technologies of the first `count` milestones, in the plan's sequence
local function research(count)
  local result = {};
  for i = 1, count do
    for _, name in ipairs(MILESTONES[i].research) do result[#result + 1] = name end
  end
  return result;
end

local orders = {
  -- The plan as far as the mod has the blocks: its burner drills in its sequence
  -- (the stages beside; a module goes in once the plan's count calls for it),
  -- as many red science machines, and the research of its first four
  -- milestones. Left out, for want of modules: its electric drills, smelters,
  -- circuits and belts (from R29 on), and most of its power (7200-10800 kW),
  -- which feeds them. Not in the mod yet: breaking rocks by hand (R02).
  replay = {
    research = research(4),
    "BurnerToFurnace",                                       -- R01: the starting pair, iron 1
    "BurnerToFurnace", "BurnerToFurnace",                    -- R03: iron 3
    "CoalRing4",                                             -- R04: coal 4
    "BurnerToFurnaceCopper", "BurnerToFurnaceCopper",        -- R05: copper 2
    "IronColumn4",                                           -- R07: iron 7
    "CoalRing4",                                             -- R08: coal 8
    "BurnerToFurnace", "BurnerToFurnace",                    -- R09: iron 9
    "CoalRing4",                                             -- R10: coal 12
    "BurnerToFurnace", "BurnerToFurnace",                    -- R11: iron 11
    "CoalRing4", "CoalRing4",                                -- R12: coal 20
    "BurnerToFurnace", "BurnerToFurnace",                    -- R13: iron 13
    "CoalRing4",                                             -- R14: coal 24
    "BurnerToFurnace", "BurnerToFurnace",                    -- R15: iron 15
    "SteamPower",                                            -- R18
    "StoneToChest", "StoneToChest", "StoneToChest", "StoneToChest", -- R20: stone 4
    "CopperColumn4", "BurnerToFurnaceCopper", "BurnerToFurnaceCopper", -- R21: copper 8
    "BurnerToFurnace", "BurnerToFurnace",                    -- R22: iron 17
    "RedScience", "RedScience2", "RedScience",               -- R27: 3 red machines
  },
  -- From the start to steel processing, "the same base as the old bot's" (the
  -- median count of each module standing in its runs): 25.5 minutes to steel
  -- in the solver's model. Its modules from about the 12th minute on run
  -- almost no cycle in the model: they are there because they were required.
  steel = {
    "BurnerToFurnace",
    "IronColumn4", "BurnerToFurnaceCopper", "BurnerToBurner", "CopperColumn4",
    "SteamPower",
    "IronColumn4", "IronColumn4",
    "RedScience",
    "IronColumn4", "IronColumn4",
    "CoalRing4", "CoalRing4",
    "RedScience2",
    "CoalRing4", "CoalRing4", "CoalRing4",
    "IronColumn4", "IronColumn4", "IronColumn4",
    "CoalRing4",
    "IronColumn4", "IronColumn4",
    "CoalRing4",
    "IronColumn4", "IronColumn4",
    "CopperColumn4", "CopperColumn4", "CopperColumn4", "CopperColumn4", "CopperColumn4",
  },
  -- The solver's smallest base to steel, no modules required of it: 25:21 in
  -- its model.
  ["steel-lean"] = {
    "BurnerToFurnace",
    "BurnerToFurnaceCopper", "BurnerToFurnace", "BurnerToBurner", "IronColumn4",
    "SteamPower",
    "RedScience",
  },
  -- steel-lean and a second science module (not the solver's): the model
  -- crafts packs by hand beside the one machine, the bot doesn't.
  ["steel-lean2"] = {
    "BurnerToFurnace",
    "BurnerToFurnaceCopper", "BurnerToFurnace", "BurnerToBurner", "IronColumn4",
    "SteamPower",
    "RedScience", "RedScience2",
  },
};

-- Not the solver's modules: "replay" with the mod's green science after it, to
-- research what the plan does up to oil-gathering. Far short of the plan's
-- buildings there (3 green machines of 12; blueprints/stages.lua).
local oil = {}
for i, name in ipairs(orders.replay) do oil[i] = name end
oil[#oil + 1] = "GreenScience"
oil[#oil + 1] = "ScienceStation"
oil.research = research(5)
orders.oil = oil

-- Not the solver's: a big base on burner blueprints, electricity aside (drawn
-- for plate and coal numbers that turned out not to be the solver's
-- milestones). Stone first, then iron, copper and coal grow together, a column
-- of plates needing about a quarter of a ring of coal. Far longer than the bot
-- gets through, and without power it reaches no milestone.
local burners = {"BurnerToFurnace", "BurnerToFurnaceCopper", "BurnerToBurner",
  "StoneToChest", "CoalRing8", "StoneToChest"}
for i = 1, 15 do
  for _, name in ipairs({"IronColumn8", "CoalRing8", "CopperColumn8", "CopperColumn8"}) do
    burners[#burners + 1] = name
  end
  -- one ring in two more: 22 rings for the 45 columns and the 900
  if i % 2 == 1 then burners[#burners + 1] = "CoalRing8" end
end
orders["red-burners"] = burners

-- The burner opening of a speedrun (Zaspar's 1:59), in the mod's modules and
-- in the replay's sequence (its minutes beside): burner drills and stone
-- furnaces only, nothing researched. Modules of four at most: the bot places
-- nothing until it has all a module takes, where the speedrunner places each
-- drill as soon as it can. `check`: the run is judged and stopped by
-- tests/opening.lua, whose goal these modules add up to.
orders.opening = {
  check = "opening",
  rules = "opening",
  research = {},
  "BurnerToFurnace",                                    -- 0.4: the starting pair
  "BurnerToFurnace", "BurnerToFurnace",                 -- 0.5-1.2: 3 iron
  "IronColumn4", "IronColumn4", "IronColumn4", "BurnerToFurnace", -- 2.5-3.1: 16 iron
  "CoalRing4", "CoalRing4", "CoalRing4", "CoalRing4", "CoalRing4", "CoalRing4", -- 3.7-4.6: 24 coal
  "CopperColumn4", "CopperColumn4",                     -- 5.2: 8 copper
  "StoneToChest", "StoneToChest", "StoneToChest", "StoneToChest", -- 5.8
}

return orders;
