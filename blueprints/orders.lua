--[[
  The build order of each speedrun plan: a chain of the solver's milestones
  (blueprints/milestones.lua), each with the production blocks built on the way to it,
  {<plan> = {{milestone=<technology>, build={<blueprint name>, ...}}, ...}}.
  "replay", the default, follows the plan factorio_solver (the neighbouring
  project) found for a speedrun replay's blocks (STAGES.md). The mod takes only
  the order, not the solver's times. A scenario or the game's default goal names
  the milestone to reach; the sections up to it are played
  (BuildOrderTask.queue), and its research is BuildOrderTask.research_until.
  The first blueprint is the one the starting drill and furnace make. Nothing
  here says how to keep the base running: that is the rules'.

  The plan as far as the mod has the blocks: its burner drills in its
  sequence (the stages beside; a blueprint goes in once the plan's count
  calls for it) and as many red science machines. Left out, for want of
  blueprints: its electric drills, smelters, circuits and belts (from R29 on),
  and most of its power (7200-82800 kW), which feeds them. Not in the mod yet:
  breaking rocks by hand (R02). The green science near the end is the mod's own,
  not the plan's.
]]
return {
  replay = {
    {milestone = "automation", build = {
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
    }},
    {milestone = "electric-mining-drill", build = {
      "RedScience", "RedScience2", "RedScience",               -- R27: 3 red machines
    }},
    {milestone = "steel-processing", build = {}},
    {milestone = "logistic-science-pack", build = {}},
    {milestone = "oil-gathering", build = {
      "GreenScience", "ScienceStation",
    }},
  },
};
