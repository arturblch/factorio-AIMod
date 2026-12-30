--[[
  What the base is to give, and what it is made of: the source of the build order. WRITTEN BY HAND; blueprints/orders.lua
  is made from it (`node tools/make-order.js`), and docs/build-order.md says how. Data only, no Lua code.

    {<plan> = {start = {<phase>, ...}, goals = {<goal>, ...}, kit = {<unit>, ...}, lines = {<line>, ...}}}

  The stages after the start are not listed anywhere: the tool works back from each goal (user, 2026-12-22: not the
  speedrun's list of stages any more, whose blocks stood long before anything needed them, or for nothing).

  start: the opening, stage by stage: the bot works by hand there, which no rate says anything of. A phase
    {milestone=, stages={...}} is what is there by its milestone; its stages are in the order WANTED, a stage goes after
    everything it takes from. A stage:
     - id (its stage in STAGES.md, "R23") or key: its name, which saved games and the plan of the base know it by
     - build: the blueprints, in the order built; or fill, fill_max, optional, reserve, expedition, at
       (blueprints/CLAUDE.md, "Build order")
     - research = true: researches here what the phase needs
     - replaces = {<blueprint>, ...}: those standing are taken down for the ones built here
     - reserve_for = {<unit>, ...}: ground kept from here for units of the kit, which take it when they are built
     - what no blueprint shows, always with why: after = {[<stage>] = <why>}, tech = {[<technology>] = <why>},
       by_hand = {[<item>] = <why>} (it does not wait for the belt that brings the item)
  goals: a milestone and `rate`, the packs a minute its research is to get (of the colour most asked for). A goal without a
    rate is one the kit has no blueprints for yet: nothing is built for it. research = true: a stage that feeds the labs.
    stages: stages of the goal's own, as those of the start, for what the kit cannot be worked back to yet; kept_from = <stage>:
    the ground of its blueprints is kept from that stage on (its `reserve`), so that what comes between does not close their belts'
    way. on_top = true: the plan of the base places its blueprints last, when the rest is finished, and moves nothing for them
    (Plan:place_on_top); not for a block with coal on a belt, labs or burners, nor what makes power (a shore block that makes none, as
    AcidPlant, may), nor with kept_from (make-order.js refuses it)
  kit: what gives an item, one unit of it, in the order wanted. A unit is added while the goal's rate takes more of `item`
    than what stands makes (or it is built of what nothing makes); it goes into the phase before its goal's when
    everything it takes is researched there, so that the bot builds it while the labs work, after what that phase's own goal asks for.
     - key: the stages are named after it: "iron-1", "iron-2"; with together = true all units of it are one stage, "green";
       with proven = true a copy waits until one before it has given its product (rule 3 of the root CLAUDE.md): in its stage by
       `proof`, in a later one by `made` of its `needs`. One stage all the same: with a stage for each engine line the plan of
       the base led the belts otherwise, 5-6 % more of them on two maps and none for red circuits to the first blue block on seed 42
     - item: what it gives; "labs" and "power" besides the items; "wells": more pumpjacks, once anything takes crude oil
     - with = {<unit>, ...}: units that come with each of it, with why; late = true: never in the phase before its goal's
     - the other fields are a stage's
  lines: blocks on the same belts, each passing on to the next what it does not take: {units = {<unit>, ...}, why=}. No blueprint
    shows it, the plan of the base leads the belts so (tools/planner/feed-order.js tells whether it does): each stage of
    these units goes after the one of them laid before it.
]]
return {
  base = {
  start = {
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
      -- its 10 packs are crafted by hand: no machine before automation
      {id = "R10", research = true},
    }},
    {milestone = "electric-mining-drill", stages = {
      -- the replay's gear machines (R14, R25, R36, R46: 11) fed its malls; ours were 11 single machines the bot emptied by
      -- hand, the first takers of the science lines' iron. Now two gear machines into chests here (fed by hand until the
      -- R23 line comes) and the belt mall after R23: 3 gear machines, the chests the stock (a second MiniMallGears at R36 took
      -- the second line's iron the inserter block is to have: game, seed 4, 2026-12-17)
      {id = "R14", build = {"MiniMallGears"}},                                     -- gears 2
      -- (no cable and pipe machine, R15 and R16: no rule fed them, both stood short of plates all game, 2026-12-22)
      -- red science at the west or east furnaces of a burner iron column, as the replay at 12 min: gears made
      -- beside each machine from the column's plates, copper carried by the bot
      {id = "R17", build = {"RedScienceAtColumn", "RedScienceAtColumn", "RedScienceAtColumn"}},   -- 3 red machines, 3 labs
      -- after the red machines (user, 2026-12-19; the replay queues it at 8:23 and builds them while the labs wait).
      -- Before them, the bot crafted all 25 packs by hand, 14.0 to 17.7 min (seed 4). Seed 4, one game each, before and
      -- after: electric-mining-drill 19.4 and 21.5, steel 46.3 and 38.9, logistic 47.9 and 45.1, oil 95.5 and 90.8
      {id = "R13", research = true},
      -- (no LabRow, R18, since 2026-12-23: four labs stand without it, SteamPower's and one at each red machine, and this leg's
      -- rate takes 2.1; no belt ever brought it packs, and its labs stood idle once the lab columns were there)
      {id = "R19", build = {"SteamPowerRow"}},                                     -- boilers and engines (R20 with it)
    }},
    {milestone = "steel-processing", stages = {
      -- (not moved behind R23: tried twice. Seed 4, one game each, 2026-12-17: R23 first starts at 24.5 min instead of 30.1,
      -- but takes 6.9 min instead of 3.1 (the drills and furnaces R22's wait precrafts are made by hand then), 41 furnaces stand at
      -- 34 min instead of 35, and steel-processing comes at 36.7 instead of 31.9: the bot stops carrying copper and packs. The first
      -- try (before RedScienceLine): 53.5 against 38.7 on seed 42, 43.4 against 35.9 on seed 4)
      {id = "R22", research = true},
      -- (user, 2026-12-18: no 12-furnace block in the order: it stood 14 deep among the 26-deep ones.) One column of
      -- drills (user, 2026-12-19): it needs no splitter, so it stands while logistics is researched. With the pair the block
      -- waited for logistics, copper came at 45.6 min instead of 20.8 and steel at 48.7 instead of 38.5 (seed 4)
      {id = "R27", build = {"CopperDrills", "CopperColumnLine"},
        by_hand = {coal = "stands while logistics is researched, before the coal belts"}},   -- up to 9 drills of 8, furnaces 24 (R28 with it)
      -- the replay's electric drills stand on the ore in columns, its furnaces off it: connect_belts joins them.
      -- A pair: two drill columns merged by a splitter into one ore belt, and the 24 furnaces it feeds (`fed_by`);
      -- the splitter needs logistics, the first research of R22
      {id = "R23", build = {"IronDrillPair", "IronFurnaceLine"}},                  -- up to 18 drills of 15, furnaces 24 (R24 with it)
      -- the replay's two small malls of 12 min (belt_mall#3, #4), each on an iron plate belt of its own from a
      -- furnace block: gears into chests, belts into a chest
      {key = "steel-processing/3", build = {"MiniMallBelts"}, after = {R14 = "its iron belt comes past the gear machines on three of the four maps"}},
      -- red science as the replay's column (2026-12-17): one gear machine on the iron belt and two red machines (the head),
      -- its gears and the copper belt past six more (three segments, stacked; eight in all, the gear machine keeps ten busy),
      -- the packs on a belt to a column of four labs for red packs (more would pass the section's power: 11.3 of 10.8 MW with
      -- ten red machines and eight labs, the stage check). Before: three RedScienceLine, each with a gear machine of its own
      -- for one red machine (10 % at work) and its own lab. Copper by belt, as before (the machines of RedScienceAtColumn stood
      -- without copper 61-78 % of the time while the bot carried it).
      -- One column (user, 2026-12-17): each block straight on the end of the one before, no belt between, and the ground
      -- below kept from here (`reserve_for`, the plan places it now) for the green segments and lab columns to come,
      -- which take it: the red packs pass through the green segments to the labs beside the green packs. The inserter
      -- block (logistic section) is placed next to the heads of the green column kept here, its two belts short
      {key = "steel-processing/5",
        build = {"RedScienceHead", "RedScienceColumn", "RedScienceColumn", "RedScienceColumn", "LabColumnRed"},
        after = {["steel-processing/3"] = "its iron belt comes past the belt mall"},
        reserve_for = {"green", "labs", "inserters"}},
      {id = "R32", build = {"SteamPowerRow8"}},                                    -- boilers 4, engines 8 (R33 with it), for two rows of 4 and 4 (2026-12-23)
      -- the burner coal drills go here, not in R48 as in the replay (24:48): they hold the near coal, without which the
      -- electric columns stood 240 tiles off (seed 4), and fuelling by hand was 44 of the 138 minutes to oil. Two columns
      -- with a belt each, to the boilers and to the furnace blocks, and a chest for the bot; the power row on them is R32
      {id = "R39", replaces = {"CoalRing4"}, build = {"CoalBeltColumn", "CoalBeltColumn"},
        tech = {logistics = "its coal belt branches to the power rows and the furnaces by splitters"}},   -- up to 18 drills (the replay: 14 here, 49 with R48)
    }},
  },

  -- red and green: 45 a minute, a little under the 48 of the red column's eight machines. Blue: 7.5 to begin with, one block of
  -- two machines on one well and one refinery (10.4 crude a second; the first well of seed 4 gave 12), which gives the first
  -- pack soonest. Then 16 (2026-12-23): utility-science-pack and rocket-fuel take no pack the kit has not, only 950 blue ones
  -- more, two hours at 7.5. A third line of circuits and of engines, a second blue block and another well, built while the labs
  -- are at processing-unit. Not more: 22.5 takes a second refinery too, and on seed 1 the third engine line gets no iron
  -- (planner, 2026-12-23); at 15 the third circuit line comes after the engines and gets no copper on two of them
  -- rocket-silo (2026-12-24): what production science needs first; no unit of the kit makes that pack yet, so no rate asks for it.
  -- modules: a pair of circuit lines that feed the module line and, past it, production alone, 30 red circuits a minute; one more line of the kit's instead
  -- ends in nothing and leaves blue science 15 of its 18 (planner). gas-2: the plastic of 45 circuits a minute takes a second
  -- refinery. steel-line: the steel on a belt, on what the second iron line has left; it passes no iron on, so it stays last on
  -- that belt, behind the modules. power-silo, bricks, production (2026-12-26): the first production packs, still without a rate.
  -- The iron of their sticks comes out of a chest: at minute 245 none got to the end of the second iron line.
  -- Under utility-science-pack the tool would count the pair as blue's and drop circuits-2. The ground of modules is kept from
  -- engines-3: without it 950356627 has no way for iron to the pair; that of steel-line too: without it one steel block of
  -- seed 1 goes ahead of its coal (feed-order.js). bricks and production are on_top (user, 2026-12-26): placed with the rest they
  -- moved nine older blocks of seed 1, the two blue ones among them (docs/build-order.md). structures (2026-12-26): the first thing of
  -- utility science, on plastic by belt (PlasticPlantBelt in the kit for it) and steel out of a chest. processors (2026-12-26): the
  -- second, one copy; its iron out of a chest (no iron line has a free end), its acid by the bot's pipe from the plant on the shore. batteries
  -- (2026-12-26): the third, on the same acid, both plates out of chests (one stack of each in 22 minutes at 6.7 packs a minute). lubricant
  -- (2026-12-27): the fourth, one refinery on advanced processing by the crude tank and a port on the shore for its water; the port has a spot in
  -- the plan, the refinery stands where the bot finds room by the tank, as `gas-2` does. Nothing is carried to it
  goals = {
    {milestone = "logistic-science-pack", rate = 45, research = true, after = {R22 = "the labs take one stage's research at a time"}},
    {milestone = "oil-gathering", rate = 45},
    {milestone = "chemical-science-pack", rate = 45, research = true},
    {milestone = "processing-unit", rate = 7.5},
    {milestone = "utility-science-pack", rate = 16},
    {milestone = "rocket-fuel", rate = 16},
    {milestone = "rocket-silo", stages = {
      {key = "gas-2", build = {"Refinery"},
        tech = {["processing-unit"] = "built sooner it held circuits-2 up by 5 minutes, and that research by 8 (seed 4)"}},
      {key = "modules", build = {"AdvCircuitModules", "AdvCircuitModules", "ModuleLine"}, 
        tech = {["processing-unit"] = "as gas-2, which goes first"}, kept_from = "engines-3"},
      {key = "steel-line", build = {"SteelFurnaceLine"}, kept_from = "engines-3"},
      {key = "power-silo", build = {"SteamPowerRow8"}, optional = true,
        after = {["steel-line"] = "the blocks that keep blue science and the modules going stand first", ["gas-2"] = "as steel-line"}},
      {key = "bricks", build = {"StoneDrills", "BrickSmelter"}, on_top = true,
        after = {["power-silo"] = "9.6 of 10.8 MW were drawn at minute 245 without these blocks (seed 4)"}},
      {key = "production", build = {"ProductionScienceLine"}, on_top = true,
        after = {modules = "its red circuits are the half the module machines are not given (takes_from)"}},
      {key = "structures", build = {"LowDensityLine"}, on_top = true,
        after = {production = "nothing takes the structures yet: what production science needs stands first"}},
      {key = "processors", build = {"AcidPlant", "ProcessorLine"}, on_top = true,
        after = {structures = "its copper comes past the structures", blue = "its red circuits come off the end of the blue block (seeds 4, 42, 950356627)"}},
      {key = "batteries", build = {"BatteryPlant"}, on_top = true,
        after = {processors = "its acid comes from the plant of that stage"}},
      {key = "lubricant", build = {"WaterPort", "LubricantRefinery"}, on_top = true,
        after = {batteries = "nothing takes lubricant before utility science"}}}},
  },

  kit = {
    -- the inserters and transport belts of the green science: one block, 1 of each a second, on belts past the green segments
    {key = "inserters", item = {"inserter", "transport-belt"}, build = {"InserterBlock"},
      after = {["steel-processing/5"] = "its copper belt comes past the red column"},
      with = {iron = "a furnace line has one plate end, and the first line's goes to the red science"}},
    -- green science on the ground the red stage keeps for it, in line below its labs: segments of two machines, their packs
    -- onto the right lane of the red pack belt (red on the left), and labs on its end
    {key = "green", item = "logistic-science-pack", build = {"GreenScienceColumn"}, together = true},
    {key = "labs", item = "labs", build = {"LabColumn"}, together = true, late = true, after = {green = "they stand at the end of its belt"}},
    -- steel: four drills on iron ore and six furnaces each handing its plates to a steel furnace
    {key = "steel", item = "steel-plate", build = {"SteelDrills", "SteelSmelter"}, after = {R27 = "its coal comes past the copper furnaces (seed 42)"}},
    -- the nearest well, whose crude researches oil processing, and the tank it is piped into (rule connect_pipes)
    {key = "crude", item = "crude-oil", build = {"Pumpjack", "OilPort"}},
    {key = "gas", item = "petroleum-gas", build = {"Refinery"}},
    -- the bot carries sulfur, plastic and steel on into the chests of the lines below (rule stock_chests) and the blue packs
    -- into the labs (carry_packs): a trip in some minutes at this rate
    {key = "sulfur", item = "sulfur", build = {"SulfurPlant"}},
    {key = "plastic", item = "plastic-bar", build = {"PlasticPlantBelt"}},
    {key = "circuits", item = "advanced-circuit", build = {"AdvCircuitLine"}, together = true, proven = true},
    {key = "engines", item = "engine-unit", build = {"EngineLine"}, together = true, proven = true},
    {key = "blue", item = "chemical-science-pack", build = {"BlueScienceLine2"}, together = true, proven = true},
    -- more wells, until the crude covers the rate; one trip (controllers/expedition.lua): the pumpjacks, their poles and
    -- pipes and some plates for what is crafted on the way are carried out first, and the base waits meanwhile
    {key = "wells", item = "wells", late = true, optional = true, after = {blue = "a far trip: the first well does for a start"},
      build = {"Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack", "Pumpjack"},
      expedition = {needed = "crude-oil", items = {["pipe-to-ground"] = 120, pipe = 30, ["small-electric-pole"] = 60, ["copper-plate"] = 60, ["iron-plate"] = 150}}},
    -- a pair: two drill columns merged by a splitter into one ore belt, and the 24 furnaces it feeds (`fed_by`)
    {key = "iron", item = "iron-plate", build = {"IronDrillPair", "IronFurnaceLine"}, after = {R23 = "a copy of it, and its coal comes past it (seed 1)"}},
    {key = "copper", item = "copper-plate", fill = {"CopperDrillPair", "CopperFurnaceLine"}, fill_max = 1,
      replaces = {"CopperColumn4"}},
    {key = "coal", item = "coal", build = {"CoalBeltColumn"}},
    -- (for twice what the goal's rate draws, make-order.js POWER_OVER; optional: on seed 4 only some rows find water)
    {key = "power", item = "power", build = {"SteamPowerRow8"}, optional = true},
  },

  lines = {
    -- (2026-12-23, seed 4: the engine lines were built at 57.9-64.6 min, while the red circuits waited for their research, and
    -- stood without iron until 87.9; the pumpjack, whose research was through at 58.9, waited for them)
    {units = {"inserters", "circuits", "engines", "modules", "steel-line"}, why = "iron and copper come past it"},
    {units = {"blue"}, why = "engines and red circuits come past it"},
  },
  },
};
