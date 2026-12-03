--[[
  The build order of each speedrun plan: a chain of the solver's milestones
  (blueprints/milestones.lua), each with the stages leading to it, a stage
  with the blueprints it builds or the technologies it researches:
    {<plan> = {{milestone=<technology>, stages={{id=<stage>, build={<blueprint name>, ...}, research={<technology>, ...}, needs=}, ...}}, ...}}
  `needs` is a Condition (controllers/condition.lua): the stage starts once it
  holds, whatever its action is; of the stages left, the first whose needs hold
  goes next.
  A stage is a stage of STAGES.md (`id`, "R03"), or one of the mod's own (no
  `id`). MilestoneGoalTask plays them one StageTask each, up to the milestone
  of its scenario (MilestoneGoalTask.stages, .queue). Only a research stage
  researches (R10, R13); where a section has none, what its milestone still
  needs is researched once the stages are through (MilestoneGoalTask.research_until).
  "replay", the default, follows the speedrun replay of STAGES.md (the waves
  of factorio_solver's replay Gantt chart). The mod takes only the order, not
  the times. The first blueprint is the one the starting drill and furnace
  make. Nothing here says how to keep the base running: that is the rules'.

  The replay as far as the mod has the blueprints: its burner drills in its
  sequence (a stage's blueprints make the counts of the comment: the
  blueprints are bigger than the replay's waves) and as many red science
  machines, assemblers and boilers, electric drills one to a smelter or a coal chest in place of the
  replay's fifteen. Left out, for want of blueprints: what needs belts between blueprints, and most of R48's coal drills. The green science
  near the end is the mod's own, not the replay's.
]]
return {
  replay = {
    {milestone = "automation", stages = {
      -- the first BurnerToFurnace is the starting pair; the replay has 16 iron drills by 3:08. Its fuel comes
      -- from rocks broken by hand (not in the mod), so the first coal ring is built here, not in R03
      {id = "R01", build = {"BurnerToFurnace", "CoalRing4", "BurnerToFurnace", "BurnerToFurnace", "BurnerToFurnace",
        "IronColumn4", "IronColumn4", "IronColumn4"}},                              -- iron 16, coal 4
      {id = "R03", build = {"CoalRing4", "CoalRing4", "CoalRing4", "CoalRing4", "CoalRing4"}},   -- coal 24
      {id = "R04", build = {"CopperColumn4", "CopperColumn4"}},                    -- copper 8
      {id = "R06", build = {"StoneToChest", "StoneToChest", "StoneToChest", "StoneToChest"}},   -- stone 4
      -- the mod's lab stands with SteamPower (the replay's R07-R09 and R11): the research starts then, and
      -- the stages after it go on while the labs work (a research stage is in the background once fed)
      {id = "R07", build = {"SteamPower"}},
      {id = "R10", research = {"steam-power", "electronics", "automation-science-pack", "automation"},
        needs = {labs = 1}},
    }},
    {milestone = "electric-mining-drill", stages = {
      {id = "R13", research = {"electric-mining-drill"}, needs = {labs = 1}},
      {id = "R14", build = {"GearAssembler", "GearAssembler"}},                    -- gears 2
      {id = "R15", build = {"CableAssembler"}},                                    -- cable 1
      {id = "R16", build = {"PipeAssembler"}},                                     -- pipes 1
      {id = "R17", build = {"RedScience", "RedScience2", "RedScience"}},           -- 3 red machines
      {id = "R18", build = {"LabRow"}},                                            -- labs 3
      {id = "R19", build = {"SteamPowerRow"}},                                     -- boilers and engines 4 (R20 with it)
    }},
    {milestone = "steel-processing", stages = {
      {id = "R22", research = {"logistics", "fast-inserter", "gun-turret", "military", "steel-processing"},
        needs = {labs = 1}},
      -- the electric drills of the replay (15 at a time) are one drill to a smelter here: two smelters hold the
      -- 24 furnaces of R24, and so on
      {id = "R23", build = {"IronSmelterEarly", "IronSmelterEarly"}, needs = {researched = {"electric-mining-drill"}}},   -- furnaces 24 (R24 with it)
      {id = "R25", build = {"GearAssembler", "GearAssembler", "GearAssembler"}},
      {id = "R26", build = {"BeltAssembler"}},
      {id = "R27", build = {"CopperSmelterEarly"}, needs = {researched = {"electric-mining-drill"}}},                          -- furnaces 12 on copper (R28 with it)
      {id = "R29", build = {"PipeAssembler"}},
      {id = "R30", build = {"CircuitAssembler", "CircuitAssembler", "CircuitAssembler", "CircuitAssembler"}},   -- cable 4, circuits 4 (R31)
      {id = "R32", build = {"SteamPowerRow4"}},                                    -- boilers and engines 4 (R33 with it)
      {id = "R34", build = {"IronSmelterEarly"}, needs = {researched = {"electric-mining-drill"}}},   -- furnaces 12 (R35 with it); the iron patch of seed 4 holds three smelters
      {id = "R36", build = {"GearAssembler", "GearAssembler", "GearAssembler", "GearAssembler"}},
      {id = "R37", build = {"InserterAssembler", "InserterAssembler"}},
      {id = "R38", build = {"BeltAssembler"}},
      {id = "R39", build = {"CoalMineEarly"}, needs = {researched = {"electric-mining-drill"}}},        -- one of the replay's 14 coal drills (the coal patch of seed 1 holds one)
    }},
    {milestone = "logistic-science-pack", stages = {
      {id = "R41", research = {"logistic-science-pack"}, needs = {labs = 1, stages = {"R22"}}},
      {id = "R42", build = {"SteamPowerRow4"}},                                    -- boilers and engines 4 of the replay's 20 engines (R43 with it)
      {id = "R44", build = {"IronDrillFurnace"}, needs = {researched = {"electric-mining-drill"}}},   -- one of its 30 drills, with a furnace (R45); on seed 4 a second may find no spot (see CLAUDE.md, base layout)
      {id = "R46", build = {"GearAssembler", "GearAssembler"}},
      {id = "R47", build = {"PipeAssembler", "PipeAssembler", "PipeAssembler"}},
      -- a column of up to 7 of the replay's 38 coal drills, those the patch has room for
      {id = "R48", build = {"CoalColumn"}, needs = {researched = {"electric-mining-drill", "logistics"}}},
      {id = "R49", build = {"CopperDrillFurnace"}, needs = {researched = {"electric-mining-drill"}}},                          -- one of its 44 drills
    }},
    {milestone = "oil-gathering", stages = {
      {build = {"SteamPower", "GreenScience", "ScienceStation"}},                 -- the mod's own; the second steam plant carries the electric mine
    }},
  },
};
