--[[
  The build order of each speedrun plan: a chain of the solver's milestones
  (blueprints/milestones.lua), each with the stages leading to it, a stage
  with the blueprints it builds or the technologies it researches:
    {<plan> = {{milestone=<technology>, stages={{id=<stage>, build={<blueprint name>, ...}, research={<technology>, ...}, needs=}, ...}}, ...}}
  `needs` is a Condition (controllers/condition.lua): the stage starts once it
  holds, whatever its action is; of the stages left, the first whose needs hold
  goes next.
  `at` (game minutes, the replay's start of the stage) puts a stage ahead of the
  rest once that time has come: the stage running is set aside between two of
  its steps and goes on afterwards.
  A stage is a stage of STAGES.md (`id`, "R03"), or one of the mod's own (no
  `id`). MilestoneGoalTask plays them one StageTask each, up to the milestone
  of its scenario (MilestoneGoalTask.stages, .queue). Only a research stage
  researches (R10, R13); where a section has none, what its milestone still
  needs is researched once the stages are through (MilestoneGoalTask.research_until).
  "replay", the default, follows the speedrun replay of STAGES.md (the waves
  of factorio_solver's replay Gantt chart). The mod takes the order, and of
  the times only the `at` of a stage that has one. The first blueprint is the one the starting drill and furnace
  make. Nothing here says how to keep the base running: that is the rules'.

  The replay as far as the mod has the blueprints: its burner drills in its
  sequence (a stage's blueprints make the counts of the comment: the
  blueprints are bigger than the replay's waves) and as many red science
  machines, assemblers and boilers, electric drills in columns with furnace blocks; R44 and R49 build as many
  of them as there is room for (`fill`, StageTask). Left out, for want of blueprints: what needs belts between blueprints, and most of R48's coal drills. The green science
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
      -- `at`: the replay's start (5:48), in game minutes: a stage still running then is set aside for it
      {id = "R06", at = 5.8, build = {"StoneToChest", "StoneToChest", "StoneToChest", "StoneToChest"}},   -- stone 4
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
      -- red science at the west or east furnaces of a burner iron column, as the replay at 12 min: gears made
      -- beside each machine from the column's plates, copper carried by the bot
      {id = "R17", build = {"RedScienceAtColumn", "RedScienceAtColumn", "RedScienceAtColumn"}},   -- 3 red machines, 3 labs
      {id = "R18", build = {"LabRow"}},                                            -- labs 3
      {id = "R19", build = {"SteamPowerRow"}},                                     -- boilers and engines 4 (R20 with it)
    }},
    {milestone = "steel-processing", stages = {
      {id = "R22", research = {"logistics", "fast-inserter", "gun-turret", "military", "steel-processing"},
        needs = {labs = 1}},
      -- the replay's electric drills stand on the ore in columns, its furnaces off it: connect_belts joins them;
      -- the columns have no underground belts, so they go up right after electric-mining-drill, as in the replay (10:37)
      {id = "R23", build = {"IronDrills", "IronFurnaces", "IronDrills", "IronFurnaces"}, needs = {researched = {"electric-mining-drill"}}},   -- up to 18 drills of 15, furnaces 24 (R24 with it)
      {id = "R25", build = {"GearAssembler", "GearAssembler", "GearAssembler"}},
      {id = "R26", build = {"BeltAssembler"}},
      {id = "R27", build = {"CopperDrills", "CopperFurnaces"}, needs = {researched = {"electric-mining-drill"}}},   -- up to 9 drills of 8, furnaces 12 (R28 with it)
      {id = "R29", build = {"PipeAssembler"}},
      {id = "R30", build = {"CircuitAssembler", "CircuitAssembler", "CircuitAssembler", "CircuitAssembler"}},   -- cable 4, circuits 4 (R31)
      {id = "R32", build = {"SteamPowerRow4"}},                                    -- boilers and engines 4 (R33 with it)
      {id = "R34", build = {"IronDrills", "IronFurnaces", "IronDrills", "IronFurnaces"}, needs = {researched = {"electric-mining-drill"}}},   -- up to 18 drills of 15, furnaces 24 (R35 with it)
      {id = "R36", build = {"GearAssembler", "GearAssembler", "GearAssembler", "GearAssembler"}},
      {id = "R37", build = {"InserterAssembler", "InserterAssembler"}},
      {id = "R38", build = {"BeltAssembler"}},
      {id = "R39", build = {"SteamPowerRow4", "CoalColumn", "CoalColumn"}, needs = {researched = {"electric-mining-drill", "logistics"}}},   -- up to 14 drills of 14; a power row of the mod's own, the columns draw more than the replay has by here
    }},
    {milestone = "logistic-science-pack", stages = {
      {id = "R41", research = {"logistic-science-pack"}, needs = {labs = 1, stages = {"R22"}}},
      -- boilers and engines 4 of the replay's 20 engines (R43 with it); optional: on seed 4 only two such rows find water
      {id = "R42", build = {"SteamPowerRow4"}, optional = true},
      -- as many drill columns as the ore takes, a furnace block each (the replay: 30 drills, R45: 48 furnaces)
      {id = "R44", fill = {"IronDrills", "IronFurnaces"}, needs = {researched = {"electric-mining-drill"}}},
      {id = "R46", build = {"GearAssembler", "GearAssembler"}},
      {id = "R47", build = {"PipeAssembler", "PipeAssembler", "PipeAssembler"}},
      -- the replay takes its 24 burner coal drills down here (24:48) and puts 38 electric ones on their ground:
      -- up to three columns of 7, which with those of R39 is about what the base burns
      {id = "R48", remove = {"CoalRing4"}, build = {"CoalColumn", "CoalColumn", "CoalColumn"}, optional = true,
        needs = {researched = {"electric-mining-drill", "logistics"}}},
      -- the 8 burner copper drills go first, as in the replay (27:05), then as many electric ones as fit (44 there)
      {id = "R49", remove = {"CopperColumn4"}, fill = {"CopperDrills", "CopperFurnaces"},
        needs = {researched = {"electric-mining-drill"}}},
    }},
    {milestone = "oil-gathering", stages = {
      {build = {"SteamPower", "GreenScience", "ScienceStation"}},                 -- the mod's own; the second steam plant carries the electric mine
    }},
  },
};
