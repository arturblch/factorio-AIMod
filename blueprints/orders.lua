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
  researches (R25, R31); where a section has none, what its milestone still
  needs is researched once the stages are through (MilestoneGoalTask.research_until).
  "replay", the default, follows the plan factorio_solver (the neighbouring
  project) found for a speedrun replay's blocks (STAGES.md). The mod takes only
  the order, not the solver's times. The first blueprint is the one the
  starting drill and furnace make. Nothing here says how to keep the base
  running: that is the rules'.

  The plan as far as the mod has the blueprints: its burner drills in its
  sequence (a stage's blueprints make the counts of the comment: the
  blueprints are bigger than the plan's blocks) and as many red science
  machines. Left out, for want of blueprints: its electric drills, smelters,
  circuits and belts (from R29 on), and most of its power (7200-82800 kW),
  which feeds them. Not in the mod yet: breaking rocks by hand (R02). The
  green science near the end is the mod's own, not the plan's.
]]
return {
  replay = {
    {milestone = "automation", stages = {
      {id = "R01", build = {"BurnerToFurnace"}},                                   -- the starting pair, iron 1
      {id = "R03", build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 3
      {id = "R04", build = {"CoalRing4"}},                                         -- coal 4
      {id = "R05", build = {"BurnerToFurnaceCopper", "BurnerToFurnaceCopper"}},    -- copper 2
      {id = "R07", build = {"IronColumn4"}},                                       -- iron 7
      {id = "R08", build = {"CoalRing4"}},                                         -- coal 8
      {id = "R09", build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 9
      {id = "R10", build = {"CoalRing4"}},                                         -- coal 12
      {id = "R11", build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 11
      {id = "R12", build = {"CoalRing4", "CoalRing4"}},                            -- coal 20
      {id = "R13", build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 13
      {id = "R14", build = {"CoalRing4"}},                                         -- coal 24
      {id = "R15", build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 15
      {id = "R18", build = {"SteamPower"}},
      -- the mod's lab stands with SteamPower, earlier than the plan's R23: the research starts then, and the
      -- stages after it go on while the labs work (a research stage is in the background once fed)
      {id = "R25", research = {"steam-power", "electronics", "automation-science-pack", "automation"},
        needs = {labs = 1}},
      {id = "R20", build = {"StoneToChest", "StoneToChest", "StoneToChest", "StoneToChest"}}, -- stone 4
      {id = "R21", build = {"CopperColumn4", "BurnerToFurnaceCopper", "BurnerToFurnaceCopper"}}, -- copper 8
      {id = "R22", build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 17
    }},
    {milestone = "electric-mining-drill", stages = {
      {id = "R27", build = {"RedScience", "RedScience2", "RedScience"}},           -- 3 red machines
      {id = "R31", research = {"electric-mining-drill"}, needs = {labs = 1}},
    }},
    {milestone = "steel-processing", stages = {
      {id = "R42", research = {"logistics", "fast-inserter", "gun-turret", "military", "steel-processing"},
        needs = {labs = 1}},
      {id = "R33", build = {"IronSmelterEarly"}, needs = {researched = {"electric-mining-drill"}}},   -- one drill and six furnaces in place of the plan's iron_smelter_early
    }},
    {milestone = "logistic-science-pack", stages = {
      {id = "R49", research = {"logistic-science-pack"}, needs = {labs = 1, stages = {"R42"}}},
    }},
    {milestone = "oil-gathering", stages = {
      {build = {"SteamPower", "GreenScience", "ScienceStation"}},                 -- the mod's own; the second steam plant carries the electric mine
    }},
  },
};
