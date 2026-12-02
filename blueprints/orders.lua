--[[
  The build order of each speedrun plan: a chain of the solver's milestones
  (blueprints/milestones.lua), each with the stages leading to it, a stage
  with the blueprints it builds, the technologies it researches or the recipe
  it queues by hand (`craft = {recipe=, qty=}`, not waited for):
    {<plan> = {{milestone=<technology>, stages={{id=<stage>, build={<blueprint name>, ...}, research={<technology>, ...}, craft=, needs=}, ...}}, ...}}
  `ends` is the minute the plan finishes the stage (STAGES.md, its end time);
  nothing reads it yet.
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
      {id = "R03", ends = 1.65, build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 3
      {id = "R04", ends = 2.37, build = {"CoalRing4"}},                                         -- coal 4
      {id = "R05", ends = 2.82, build = {"BurnerToFurnaceCopper", "BurnerToFurnaceCopper"}},    -- copper 2
      {id = "R07", ends = 3.82, build = {"IronColumn4"}},                                       -- iron 7
      {id = "R08", ends = 4.37, build = {"CoalRing4"}},                                         -- coal 8
      {id = "R09", ends = 4.65, build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 9
      {id = "R10", ends = 4.87, build = {"CoalRing4"}},                                         -- coal 12
      {id = "R11", ends = 5.07, build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 11
      {id = "R12", ends = 5.87, build = {"CoalRing4", "CoalRing4"}},                            -- coal 20
      {id = "R13", ends = 6.07, build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 13
      {id = "R14", ends = 6.28, build = {"CoalRing4"}},                                         -- coal 24
      {id = "R15", ends = 6.48, build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 15
      {id = "R18", ends = 7.33, build = {"SteamPower"}},
      {id = "R20", ends = 7.63, build = {"StoneToChest", "StoneToChest", "StoneToChest", "StoneToChest"}}, -- stone 4
      {id = "R21", ends = 8.15, build = {"CopperColumn4", "BurnerToFurnaceCopper", "BurnerToFurnaceCopper"}}, -- copper 8
      {id = "R22", ends = 8.32, build = {"BurnerToFurnace", "BurnerToFurnace"}},                -- iron 17
      {id = "R25", ends = 10.57, research = {"steam-power", "electronics", "automation-science-pack", "automation"}},
    }},
    {milestone = "electric-mining-drill", stages = {
      {id = "R27", ends = 10.75, build = {"RedScience", "RedScience2", "RedScience"}},           -- 3 red machines
      {id = "R31", ends = 15.98, research = {"electric-mining-drill"}},
    }},
    {milestone = "steel-processing", stages = {}},
    {milestone = "logistic-science-pack", stages = {}},
    {milestone = "oil-gathering", stages = {
      {build = {"GreenScience", "ScienceStation"}},                                -- the mod's own
    }},
  },
};
