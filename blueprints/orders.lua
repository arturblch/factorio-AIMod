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
  machines, assemblers and boilers, electric drills in columns with furnace blocks; R44 and R49 build one
  pair each where there is room (`fill`, `fill_max`, StageTask) (the replay's drills: R44 30, R49 44, 9 a column). Left out: what there are no blueprints for, and
  most of R48's coal drills (its first ones are in R39). The green science
  near the end is the mod's own, not the replay's.

  WHAT HOLDS THE SEQUENCE (user, 2026-12-19; the "seq" lines below, and `seq [..]` in the code that enforces them).
  The list is not the sequence played: of the stages left, the first whose `needs` hold goes next, so a stage
  that waits lets later ones go ahead of it.
  Enforced:
    [needs]   the stage's `needs` (researched, stages through, labs): MilestoneGoalTask.pick
    [recipe]  a building, or the recipe set in it, not researched: the stage waits inside (MilestoneGoalTask.step)
    [on]      stands on another block: `fed_by` (a furnace line behind its drills), `shared` (red science at a
              burner iron column): BuildBlueprintTask
    [at]      a start time: the stage goes ahead of the rest once it has come
  NOT enforced, only the place in the list or nothing:
    [belt]    takes plates, coal or a part off a belt: built without it, then stands idle or is fed by hand until
              connect_belts lays the line
    [place]   should come after or before another stage, and only its place in the list says so
    [feed]    machines that nothing but the bot supplies: it carries to them only while a research stage runs
              (StageTask passes a build stage no research), so a research stage belongs after what makes its packs
  Blocks: burner (R01-R06), power (SteamPower*), the bot's mall (MiniMall*, cable, pipe), red science by hand
  (RedScienceAtColumn, LabRow) and by belt (RedScienceHead, RedScienceColumn, LabColumnRed), drills with their
  furnace line (Iron*/Copper*), coal columns (CoalBeltColumn), green science (InserterBlock, GreenScienceColumn,
  LabColumn), steel (SteelDrills, SteelSmelter), oil (Pumpjack, OilPort, Refinery, PlasticPlant, SulfurPlant), blue
  science (AdvCircuitLine, EngineLine, BlueScienceLine2). A later stage without a seq line has all in its `needs`.
]]
return {
  replay = {
    {milestone = "automation", stages = {
      -- the first BurnerToFurnace is the starting pair; the replay has 16 iron drills by 3:08. Its fuel comes
      -- from rocks broken by hand (not in the mod), so the first coal ring is built here, not in R03
      -- seq R01: first. Burner blocks: the bot fuels them by hand
      {id = "R01", build = {"BurnerToFurnace", "CoalRing4", "BurnerToFurnace", "BurnerToFurnace", "BurnerToFurnace",
        "IronColumn4", "IronColumn4", "IronColumn4"}},                              -- iron 16, coal 4
      -- seq R03 [place]: the coal of what follows
      {id = "R03", build = {"CoalRing4", "CoalRing4", "CoalRing4", "CoalRing4", "CoalRing4"}},   -- coal 24
      -- seq R04 [place]: copper for the labs' and the red machines' parts
      {id = "R04", build = {"CopperColumn4", "CopperColumn4"}},                    -- copper 8
      -- `at`: the replay's start (5:48), in game minutes: a stage still running then is set aside for it
      {id = "R06", at = 5.8, build = {"StoneToChest", "StoneToChest", "StoneToChest", "StoneToChest"}},   -- stone 4
      -- the mod's lab stands with SteamPower (the replay's R07-R09 and R11): the research starts then, and
      -- the stages after it go on while the labs work (a research stage is in the background once fed)
      -- seq R07 [place]: before any research (R10 needs a lab, which stands here); water
      {id = "R07", build = {"SteamPower"}},
      -- seq R10 [needs] a lab. Its 10 packs are crafted by hand: no machine before automation
      {id = "R10", research = {"steam-power", "electronics", "automation-science-pack", "automation"},
        needs = {labs = 1}},
    }},
    {milestone = "electric-mining-drill", stages = {
      -- the replay's gear machines (R14, R25, R36, R46: 11) fed its malls; ours were 11 single machines the bot emptied by
      -- hand, the first takers of the science lines' iron. Now two gear machines into chests here (fed by hand until the
      -- R23 line comes) and the belt mall after R23: 3 gear machines, the chests the stock (a second MiniMallGears at R36 took
      -- the second line's iron the inserter block is to have: game, seed 4, 2026-12-17)
      -- seq R14 [recipe] automation. [belt] iron plates: none until R23, fed by hand
      {id = "R14", build = {"MiniMallGears"}},                                     -- gears 2
      -- seq R15 [recipe] automation
      {id = "R15", build = {"CableAssembler"}},                                    -- cable 1
      -- seq R16 [recipe] automation
      {id = "R16", build = {"PipeAssembler"}},                                     -- pipes 1
      -- red science at the west or east furnaces of a burner iron column, as the replay at 12 min: gears made
      -- beside each machine from the column's plates, copper carried by the bot
      -- seq R17 [recipe] automation. [on] an IronColumn4 (R01). [feed] copper by hand
      {id = "R17", build = {"RedScienceAtColumn", "RedScienceAtColumn", "RedScienceAtColumn"}},   -- 3 red machines, 3 labs
      -- seq R18 [place]: labs for the research after it
      {id = "R18", build = {"LabRow"}},                                            -- labs 3
      -- after the red machines (user, 2026-12-19; the replay queues it at 8:23 and builds them while the labs wait).
      -- Before them, the bot crafted all 25 packs by hand, 14.0 to 17.7 min (seed 4). Seed 4, one game each, before and
      -- after: electric-mining-drill 19.4 and 21.5, steel 46.3 and 38.9, logistic 47.9 and 45.1, oil 95.5 and 90.8
      -- seq R13 [needs] a lab. [place] after R17: its packs from machines, not the craft queue
      {id = "R13", research = {"electric-mining-drill"}, needs = {labs = 1}},
      -- seq R19 [place]; water. [belt] coal: none until R39, fed by hand
      {id = "R19", build = {"SteamPowerRow"}},                                     -- boilers and engines 4 (R20 with it)
    }},
    {milestone = "steel-processing", stages = {
      -- seq R22 [needs] a lab. [feed] the red machines of R17; the belt-fed ones stand only after R27
      {id = "R22", research = {"logistics", "fast-inserter", "gun-turret", "military", "steel-processing"},
        needs = {labs = 1}},
      -- the replay's electric drills stand on the ore in columns, its furnaces off it: connect_belts joins them.
      -- A pair: two drill columns merged by a splitter into one ore belt, and the 24 furnaces it feeds (`fed_by`);
      -- the splitter needs logistics, the first research of R22
      -- (not moved ahead of R22: tried twice. Seed 4, one game each, 2026-12-17: R23 first starts at 24.5 min instead of 30.1,
      -- but takes 6.9 min instead of 3.1 (the drills and furnaces R22's wait precrafts are made by hand then), 41 furnaces stand at
      -- 34 min instead of 35, and steel-processing comes at 36.7 instead of 31.9: the bot stops carrying copper and packs. The first
      -- try (before RedScienceLine): 53.5 against 38.7 on seed 42, 43.4 against 35.9 on seed 4)
      -- seq R23 [needs] electric drills; logistics (the pair's splitter). [on] the line behind its pair. [belt] coal
      {id = "R23", build = {"IronDrillPair", "IronFurnaceLine"}, needs = {researched = {"electric-mining-drill", "logistics"}}},   -- up to 18 drills of 15, furnaces 24 (R24 with it)
      -- the replay's two small malls of 12 min (belt_mall#3, #4), each on an iron plate belt of its own from a
      -- furnace block: gears into chests, belts into a chest (the mod's own stage, no id in STAGES.md)
      -- seq mall [needs] R23: [belt] its iron plates
      {build = {"MiniMallBelts"}, needs = {stages = {"R23"}}},
      -- (user, 2026-12-18: no 12-furnace block in the order: it stood 14 deep among the 26-deep ones.) One column of
      -- drills (user, 2026-12-19): it needs no splitter, so it stands while logistics is researched. With the pair the block
      -- waited for logistics, copper came at 45.6 min instead of 20.8 and steel at 48.7 instead of 38.5 (seed 4)
      -- seq R27 [needs] electric drills (no splitter). [on] the line behind its column. [belt] coal
      {id = "R27", build = {"CopperDrills", "CopperColumnLine"}, needs = {researched = {"electric-mining-drill"}}},   -- up to 9 drills of 8, furnaces 24 (R28 with it)
      -- red science as the replay's column (2026-12-17): one gear machine on the iron belt and two red machines (the head),
      -- its gears and the copper belt past six more (three segments, stacked; eight in all, the gear machine keeps ten busy),
      -- the packs on a belt to a column of four labs for red packs (more would pass the section's power: 11.3 of 10.8 MW with
      -- ten red machines and eight labs, the stage check). Before: three RedScienceLine, each with a gear machine of its own
      -- for one red machine (10 % at work) and its own lab. Copper by belt, as before (the machines of RedScienceAtColumn stood
      -- without copper 61-78 % of the time while the bot carried it).
      -- One column (user, 2026-12-17): each block straight on the end of the one before, no belt between, and the ground
      -- below kept from here (`reserve`, the plan places it now) for the six green segments and five lab columns of the oil
      -- stage, which take it: the red packs pass through the green segments to the labs beside the green packs. The inserter
      -- block (logistic section) is placed next to the heads of the green column kept here, its two belts short
      -- seq red column [needs] R27: [belt] copper. [belt] iron from the mall, not in `needs`. [recipe] automation
      {build = {"RedScienceHead", "RedScienceColumn", "RedScienceColumn", "RedScienceColumn", "LabColumnRed"},
        needs = {stages = {"R27"}},
        reserve = {{name = "GreenScienceColumn", serves = {["oil-gathering/1"] = 6}},
          {name = "LabColumn", serves = {["oil-gathering/1"] = 5}},
          {name = "InserterBlock", serves = {["logistic-science-pack/2"] = 1}}}},
      -- seq R32 [place]: power for the section; water. [belt] coal
      {id = "R32", build = {"SteamPowerRow4"}},                                    -- boilers and engines 4 (R33 with it)
      -- seq R34 [needs] electric drills, logistics. [on] the line behind its pair. [belt] coal
      {id = "R34", build = {"IronDrillPair", "IronFurnaceLine"}, needs = {researched = {"electric-mining-drill", "logistics"}}},   -- up to 18 drills of 15, furnaces 24 (R35 with it)
      -- the burner coal drills go here, not in R48 as in the replay (24:48): they hold the near coal, without which the
      -- electric columns stood 240 tiles off (seed 4), and fuelling by hand was 44 of the 138 minutes to oil. Two columns
      -- with a belt each, to the boilers and to the furnace blocks, and a chest for the bot; then a power row for them
      -- seq R39 [needs] electric drills. [place]: takes the burner coal drills down, so the burners' coal is
      -- seq from its chest after it
      {id = "R39", remove = {"CoalRing4"}, build = {"CoalBeltColumn", "CoalBeltColumn", "SteamPowerRow4"},
        needs = {researched = {"electric-mining-drill"}}},   -- up to 18 drills (the replay: 14 here, 49 with R48)
      -- boilers and engines 4 of the replay's 20 engines (R43 with it); optional: on seed 4 only two such rows find water. Here and
      -- not in the logistic section (2026-12-18): with 18 copper drills at R27, as then, the section took 11.6 MW, without this row it has 10.8
      -- seq R42 [place]: power of the section; water. [belt] coal
      {id = "R42", build = {"SteamPowerRow4"}, optional = true},
    }},
    {milestone = "logistic-science-pack", stages = {
      -- seq R41 [needs] R22 and a lab. [feed] the red machines
      {id = "R41", research = {"logistic-science-pack"}, needs = {labs = 1, stages = {"R22"}}},
      -- the inserters and transport belts of the green column (below, oil section), built here so that the plan gives it the
      -- second iron line (R34), which stands by now: placed after R44 it was given R44's line, which on seed 4 was dropped
      -- (no spot for its drill pair), and its iron head stayed with no belt (game, 2026-12-17: green machines short of
      -- inserters 91 %, oil not reached in 150 min). Fast inserters where a flow is above 0.8 a second (researched in R22)
      -- seq inserters [needs] R34 (its iron line), fast inserters. [belt] copper plates
      {build = {"InserterBlock"}, needs = {stages = {"R34"}, researched = {"fast-inserter"}}},
      -- one drill pair with its furnace line (the replay: 30 drills, R45: 48 furnaces). A second one had no spot in the
      -- plan on seeds 1 and 4 or 4 drills far off: the bot walked 170 tiles to it, and no ore reached its furnaces
      -- seq R44 [needs] electric drills, logistics. [on] the line behind its pair
      {id = "R44", fill = {"IronDrillPair", "IronFurnaceLine"}, fill_max = 1, needs = {researched = {"electric-mining-drill", "logistics"}}},
      -- the 8 burner copper drills go first, as in the replay (27:05), then as many electric ones as fit (44 there)
      -- seq R49 [needs] the same. [on] the same. Takes the burner copper drills down
      {id = "R49", remove = {"CopperColumn4"}, fill = {"CopperDrillPair", "CopperFurnaceLine"}, fill_max = 1,
        needs = {researched = {"electric-mining-drill", "logistics"}}},
    }},
    {milestone = "oil-gathering", stages = {
      -- green science as the replay's (R55: 12 machines, 2026-12-17), on the ground the red stage keeps for it in line below its
      -- labs (`reserve` there): one block (InserterBlock, logistic section) makes the
      -- inserters and transport belts of all twelve (two cable machines into one circuit machine, a gear machine each for the inserter and the belt
      -- machine; 1.0 of each a second), on a belt each past six segments of two green machines; their packs on a belt to
      -- the lab column of the red stage, and 20 labs more on its end. Before: two PreGreenScience (5 machines each, at
      -- about a quarter of their work, short of their one inserter in) and five PackStation (a gear machine each at 10 %)
      -- for five green machines. Fast inserters where a flow is above 0.8 a second (researched in R22)
      -- seq green [recipe] green science (R41). [belt] red packs from the red column, inserters and belts from InserterBlock:
      -- seq neither in `needs`; [place] after the logistic section only by the list
      {build = {"SteamPower", "SteamPowerRow4", "GreenScienceColumn", "GreenScienceColumn", "GreenScienceColumn",
        "GreenScienceColumn", "GreenScienceColumn", "GreenScienceColumn", "LabColumn", "LabColumn", "LabColumn", "LabColumn", "LabColumn"},
        -- ground kept in the plan (user, 2026-12-17) for the labs the route builds later, in two columns beside the stations
        -- (Plan: kind lab, `reserve`): rows of 3 labs for the stages that add them, `serves` = rows each (STAGES.md: R129 +8
        -- labs, R157 +2, R158 +24: 3, 1 and 8 rows). Those stages take them, on the spot kept, when their `build` names
        -- `LabRow`; until one does they are never built
        reserve = {{name = "LabRow", serves = {R129 = 3, R157 = 1, R158 = 8}}}},
      -- steel (the replay builds these first on the way to oil, R51): last here, since nothing takes steel before the
      -- pumpjacks. A smelter of its own (user, 2026-12-18): four drills on iron ore and six stone furnaces, each handing its
      -- plates to a steel furnace, so the iron lines' plates are all for the science (the splitter needs logistics)
      {id = "R51", build = {"SteelDrills", "SteelSmelter"},
        needs = {researched = {"steel-processing", "electric-mining-drill", "logistics"}}},
      -- the first crude oil, whose mining researches oil processing: one pumpjack on the nearest well, powered by a
      -- line of poles (R85 of the route, of 16 there). It waits for the milestone's own research
      -- and the tank its crude is piped into, mostly underground (rule connect_pipes)
      {id = "R85", build = {"Pumpjack", "OilPort"}, needs = {researched = {"oil-gathering"}}},
      -- 3 refineries of the route's column of 10 on the crude of the port (as many as a few pumpjacks feed; user,
      -- 2026-12-11), then its 4 plastic plants on the petroleum,
      -- with a coal column of their own for the belt they take
      -- seq R87 [belt] crude by pipe from OilPort (R85), not in `needs`
      {id = "R87", build = {"Refinery"}, needs = {researched = {"oil-processing"}}},
      {id = "R76", research = {"plastics"}, needs = {researched = {"oil-processing"}}},
      {id = "R90", build = {"CoalBeltColumn", "SteamPowerRow4", "PlasticPlant"}, needs = {researched = {"plastics"}}},
      -- the rest of R85's 16 pumpjacks, after the plastic they feed: those the map has no well for are left out
      -- (seed 4: one well near, then 5 in a field 275 tiles from the port, which feeds the column)
      {id = "R85-more", build = {"Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack"},
        optional = true, needs = {researched = {"plastics"}},
        -- one trip (controllers/expedition.lua): the pumpjacks and their poles, the pipes and poles for the lines (seed 4: 67-75
        -- pieces a field, mostly underground) and some plates for what is crafted on the way are carried out first, and
        -- the base waits while the character is away. Before this each pumpjack was a trip: 2 in 41 minutes, 25 of them on the base
        expedition = {items = {["pipe-to-ground"] = 120, pipe = 30, ["small-electric-pole"] = 60, ["copper-plate"] = 60, ["iron-plate"] = 150}}},
    }},
    {milestone = "chemical-science-pack", stages = {
      -- what the replay's R76 still researches once plastics is in (its other techs are in the oil section)
      {research = {"advanced-circuit", "sulfur-processing", "chemical-science-pack"}, needs = {researched = {"plastics"}}},
      -- all three after the plastic plant (R90), as the replay builds them: engine is researched long before oil, and a
      -- game run (seed 4, 2026-12-17) started the engine lines at minute 84 with the oil stages still waiting for their
      -- research; they took the order and jammed on steel for 20 minutes (stall) before any pumpjack stood
      -- sulfur first, as the replay does (R89): a plant on the shore with its own pump, the gas by a pipe from the tank
      {id = "R89", build = {"SulfurPlant"}, needs = {researched = {"sulfur-processing"}, stages = {"R90"}}},
      -- circuits, engines, packs: of the six orders of the three, the base's plan (tools/planner/choose.js, four maps,
      -- docs/blue-science.md) fails nowhere more with this one and with the pack machines last; the two that put them
      -- between the two feeders each leave one pair of belts with no way. The replay builds 30 advanced circuit and
      -- 18 engine machines (R92, R94) for 18 pack machines (R95); a line of ours has one machine each, so four lines
      -- make 0.5 circuits and 0.30 engines a second against the 0.375 and 0.25 the four pack machines (two lines
      -- with a machine either side) take
      {id = "R92", build = {"AdvCircuitLine", "AdvCircuitLine", "AdvCircuitLine", "AdvCircuitLine"},
        needs = {researched = {"advanced-circuit"}, stages = {"R90"}}},
      {id = "R94", build = {"EngineLine", "EngineLine", "EngineLine", "EngineLine"},
        needs = {researched = {"engine"}, stages = {"R90"}}},
      -- the pack machine needs its recipe: built once chemical-science-pack is researched (the replay sets it at 55:26)
      {id = "R95", build = {"BlueScienceLine2", "BlueScienceLine2"}, needs = {researched = {"chemical-science-pack"}}},
    }},
    -- the labs the route adds after blue science (STAGES.md), on the ground the oil stage keeps for them (`reserve` there,
    -- `serves`): rows of 3 labs, one stage after another as the replay does, each once the one before it stands. The sections
    -- between have no stages yet; they are here so that a scenario that ends at their milestone does not build the labs after it
    {milestone = "processing-unit", stages = {
      {id = "R129", build = {"LabRow", "LabRow", "LabRow"}, needs = {stages = {"R95"}}},   -- the replay: 8 labs (now 43)
    }},
    {milestone = "utility-science-pack", stages = {}},
    {milestone = "rocket-fuel", stages = {}},
    {milestone = "rocket-silo", stages = {
      {id = "R157", build = {"LabRow"}, needs = {stages = {"R129"}}},                      -- 2 labs (now 45)
      {id = "R158", build = {"LabRow", "LabRow", "LabRow", "LabRow", "LabRow", "LabRow", "LabRow", "LabRow"},
        needs = {stages = {"R157"}}},                                                      -- 24 labs (now 69)
    }},
  },
};
