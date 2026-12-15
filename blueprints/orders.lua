--[[
  The build order of each speedrun plan: a chain of the replay's milestones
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
  of them as there is room for (`fill`, StageTask), at most `fill_max` pairs (the replay's drills: R44 30, R49 44, 9 a column). Left out: what there are no blueprints for, and most of R48's coal drills. The green science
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
      -- the replay's electric drills stand on the ore in columns, its furnaces off it: connect_belts joins them.
      -- A pair: two drill columns merged by a splitter into one ore belt, and the 24 furnaces it feeds (`fed_by`);
      -- the splitter needs logistics, the first research of R22
      -- (not moved ahead of R22: R23 then starts sooner, but steel-processing came at 53.5 against 38.7 min on
      -- seed 42 and 43.4 against 35.9 on seed 4, the research waiting while the pair is built)
      {id = "R23", build = {"IronDrillPair", "IronFurnaceLine"}, needs = {researched = {"electric-mining-drill", "logistics"}}},   -- up to 18 drills of 15, furnaces 24 (R24 with it)
      -- the replay's two small malls of 12 min (belt_mall#3, #4), each on an iron plate belt of its own from a
      -- furnace block: gears into chests, belts into a chest (the mod's own stage, no id in STAGES.md)
      {build = {"MiniMallGears", "MiniMallBelts"}, needs = {stages = {"R23"}}},
      {id = "R25", build = {"GearAssembler", "GearAssembler", "GearAssembler"}},
      {id = "R27", build = {"CopperDrills", "CopperFurnacesMerged"}, needs = {researched = {"electric-mining-drill"}}},   -- up to 9 drills of 8, furnaces 12 (R28 with it)
      -- the mod's own: red science on two belts, iron and copper plates from the furnace lines, the packs into a lab
      -- of each unit. Copper no longer goes to the red machines by hand (the leg's loss: the machines of
      -- RedScienceAtColumn stood without copper 61-78 % of the time while the bot carried it)
      {build = {"RedScienceLine", "RedScienceLine", "RedScienceLine"}, needs = {stages = {"R27"}}},
      {id = "R32", build = {"SteamPowerRow4"}},                                    -- boilers and engines 4 (R33 with it)
      {id = "R34", build = {"IronDrillPair", "IronFurnaceLine"}, needs = {researched = {"electric-mining-drill", "logistics"}}},   -- up to 18 drills of 15, furnaces 24 (R35 with it)
      {id = "R36", build = {"GearAssembler", "GearAssembler", "GearAssembler", "GearAssembler"}},
      {id = "R39", build = {"SteamPowerRow4", "CoalColumn", "CoalColumn"}, needs = {researched = {"electric-mining-drill"}}},   -- up to 18 drills; a power row of the mod's own, the columns draw more than the replay has by here
    }},
    {milestone = "logistic-science-pack", stages = {
      {id = "R41", research = {"logistic-science-pack"}, needs = {labs = 1, stages = {"R22"}}},
      -- boilers and engines 4 of the replay's 20 engines (R43 with it); optional: on seed 4 only two such rows find water
      {id = "R42", build = {"SteamPowerRow4"}, optional = true},
      -- as many drill pairs as the ore takes, two at most, a furnace line each (the replay: 30 drills, R45: 48 furnaces)
      {id = "R44", fill = {"IronDrillPair", "IronFurnaceLine"}, fill_max = 2, needs = {researched = {"electric-mining-drill", "logistics"}}},
      {id = "R46", build = {"GearAssembler", "GearAssembler"}},
      -- the replay takes its 24 burner coal drills down here (24:48) and puts 38 electric ones on their ground:
      -- up to three columns of 9, which with those of R39 is about what the base burns. The first sends its coal on
      -- a belt to the boilers (a line feeds 16; boilers fed by hand were more than half of the bot's refuel stops),
      -- the second to the furnace blocks, each passing on what it doesn't burn:
      -- here, since before it the burners hold the near coal and a column for the boilers went 430 belt tiles off
      {id = "R48", remove = {"CoalRing4"}, build = {"CoalBeltColumn", "CoalBeltColumn", "CoalColumn"}, optional = true,
        needs = {researched = {"electric-mining-drill"}}},
      -- the 8 burner copper drills go first, as in the replay (27:05), then as many electric ones as fit (44 there)
      {id = "R49", remove = {"CopperColumn4"}, fill = {"CopperDrillPair", "CopperFurnaceLine"}, fill_max = 2,
        needs = {researched = {"electric-mining-drill", "logistics"}}},
    }},
    {milestone = "oil-gathering", stages = {
      -- the mod's own: inserters and belts for the green science machines, which the leg to oil lacked (the green machines
      -- stood without inserters 43 % of the time while the bot had none to carry)
      {build = {"PreGreenScience"}, needs = {stages = {"R27"}}},
      -- the mod's own: stations on belts, each a red and a green machine and four labs on their pack belt, in place of
      -- GreenScience and ScienceStation (the second steam plant carries the electric mine). Five stations and a second
      -- PreGreenScience for the last two: oil 133.3 against 139.0 min with three (minute-60 save of seed 4,
      -- 2026-12-10, one run each)
      {build = {"SteamPower", "SteamPowerRow4", "PackStation", "PackStation", "PackStation", "PreGreenScience",
        "PackStation", "PackStation"}},
      -- steel off the iron plate belt (the replay builds these first on the way to oil, R51): last here, since
      -- nothing takes steel before the pumpjacks and the plates are short for the green science
      {id = "R51", build = {"SteelFurnaces"}, needs = {researched = {"steel-processing"}}},
      -- the first crude oil, whose mining researches oil processing: one pumpjack on the nearest well, powered by a
      -- line of poles (R85 of the route, of 16 there). It waits for the milestone's own research
      -- and the tank its crude is piped into, mostly underground (rule connect_pipes)
      {id = "R85", build = {"Pumpjack", "OilPort"}, needs = {researched = {"oil-gathering"}}},
      -- 3 refineries of the route's column of 10 on the crude of the port (as many as a few pumpjacks feed; user,
      -- 2026-12-11), then its 4 plastic plants on the petroleum,
      -- with a coal column of their own for the belt they take
      {id = "R87", build = {"Refinery"}, needs = {researched = {"oil-processing"}}},
      {id = "R76", research = {"plastics"}, needs = {researched = {"oil-processing"}}},
      {id = "R90", build = {"CoalBeltColumn", "SteamPowerRow4", "PlasticPlant"}, needs = {researched = {"plastics"}}},
      -- the rest of R85's 16 pumpjacks, after the plastic they feed: those the map has no well for are left out
      -- (seed 4: one well near, then 5 in a field 275 tiles from the port, which feeds the column)
      {id = "R85-more", build = {"Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack"},
        optional = true, needs = {researched = {"plastics"}}},
    }},
  },
};
