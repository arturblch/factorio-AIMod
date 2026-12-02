# Stages of the plan

Written by `tools/solver-stages.py` from `factorio_solver/results/zaspar-1-59-full.json`; don't edit by
hand. The plan is the solver's schedule for the blocks of Zaspar's 1:59 speedrun,
from the landing to the rocket. It is a model: not checked in the game, not proven
optimal.

## Entities

- **Stage** (`R01`..): a step of the speedrun route, an object of its own that the table
  below shows one to a line, in order of start time. Its parts: what stands before it,
  the action (its kind) and what stands after it. The numbers stay as long as the
  solution isn't recomputed. Consecutive builds of one block are one stage. In the
  mod a stage is a task of the goal machine (`StageTask`) for the stages the mod has
  blueprints for (blueprints/orders.lua).
  - Kinds: `start` (the starting pair), `hand` (hand work), `build` (blocks built),
    `research` (one research), `done` (a research finishing), and the bold
    `milestone` (below).
- **Milestone**: the research that closes the stages above it; the table marks it with a
  bold stage of kind `milestone`. In the mod it is no task but a check: only reached
  or not, with how far it is until it is (`controllers/milestone.lua`). No time is
  kept for it.
- **Block**: the solver's unit, machine counts and rates, not a layout (the
  catalogue at the end). A stage builds blocks; the mod builds blueprints for them.
- Time is minutes:seconds of game time in the plan. Rates are at full work, not what
  is actually produced.

| Stage | Plan time | Kind | What | Details |
|---|---|---|---|---|
| R01 | 0:00 | start | `starter_start` starting drill and furnace | 16 iron plates a minute |
| R02 | 0:00 | hand | break rocks | 350 fuel, 462 stone over the plan; last at 6:30 |
| R03 | 1:30–1:39 | build | `burner_iron` burner drills with furnaces, iron ×1 (now 1) | +30 iron plates a minute (total 46); first output 2:10 |
| R04 | 2:10–2:22 | build | `burner_fuel` burner drills, coal ×1 (now 1) | +38 fuel a minute (total 38); first output 2:55 |
| R05 | 2:40–2:49 | build | `burner_copper` burner drills with furnaces, copper ×1 (now 1) | +30 copper plates a minute (total 30); first output 3:20 |
| R06 | 3:00 | hand | craft belts | 500 belts over the plan; last at 55:25 |
| R07 | 3:30–3:49 | build | `burner_iron` burner drills with furnaces, iron ×2 (now 3) | +60 iron plates a minute (total 106); first output 4:10 |
| R08 | 4:10–4:22 | build | `burner_fuel` burner drills, coal ×1 (now 2) | +38 fuel a minute (total 76); first output 4:55 |
| R09 | 4:30–4:39 | build | `burner_iron` burner drills with furnaces, iron ×1 (now 4) | +30 iron plates a minute (total 136); first output 5:10 |
| R10 | 4:40–4:52 | build | `burner_fuel` burner drills, coal ×1 (now 3) | +38 fuel a minute (total 114); first output 5:25 |
| R11 | 4:55–5:04 | build | `burner_iron` burner drills with furnaces, iron ×1 (now 5) | +30 iron plates a minute (total 166); first output 5:35 |
| R12 | 5:10–5:52 | build | `burner_fuel` burner drills, coal ×3 (now 6) | +114 fuel a minute (total 228); first output 5:55 |
| R13 | 5:55–6:04 | build | `burner_iron` burner drills with furnaces, iron ×1 (now 6) | +30 iron plates a minute (total 196); first output 6:35 |
| R14 | 6:05–6:17 | build | `burner_fuel` burner drills, coal ×1 (now 7) | +38 fuel a minute (total 266); first output 6:50 |
| R15 | 6:20–6:29 | build | `burner_iron` burner drills with furnaces, iron ×1 (now 7) | +30 iron plates a minute (total 226); first output 7:00 |
| R16 | 6:30–6:42 | build | `burner_fuel` burner drills, coal ×1 (now 8) | +38 fuel a minute (total 304); first output 7:15 |
| R17 | 6:40 | hand | craft red packs | 12 red packs over the plan; last at 9:10 |
| R18 | 7:00–7:20 | build | `power_plant_early` first steam engines ×1 (now 1) | +3600 kW |
| R19 | 7:00 | hand | craft circuits | 189 green circuits over the plan; last at 21:45 |
| R20 | 7:20–7:38 | build | `burner_stone` burner drills, stone ×2 (now 2) | +60 stone a minute (total 60); first output 8:00 |
| R21 | 7:40–8:09 | build | `burner_copper` burner drills with furnaces, copper ×3 (now 4) | +90 copper plates a minute (total 120); first output 8:20 |
| R22 | 8:10–8:19 | build | `burner_iron` burner drills with furnaces, iron ×1 (now 8) | +30 iron plates a minute (total 256); first output 8:50 |
| R23 | 9:20–9:40 | build | `labs_early` first labs ×1 (now 1) |  |
| R24 | 9:40–10:00 | build | `power_plant_early` first steam engines ×1 (now 2) | +3600 kW |
| R25 | 10:00 | research | `steam-power`, `electronics`, `automation-science-pack`, `automation` | packs: 10 red; until 10:34 |
| R26 | **10:34** | **milestone** | **`automation`** | **minute 10.6** |
| R27 | 10:35–10:45 | build | `science_red_early` red science, early ×1 (now 1) | +15 red packs a minute (total 15); first output 12:25 |
| R28 | 11:10–11:30 | build | `power_plant_early` first steam engines ×1 (now 3) | +3600 kW |
| R29 | 11:30–13:18 | build | `green_circuits_early` green circuits, early ×2 (now 2) | +168 green circuits a minute (total 168); first output 13:40 |
| R30 | 14:00–14:20 | build | `belt_mall` belts ×1 (now 1) | +55 belts a minute (total 55); first output 16:20 |
| R31 | 14:35 | research | `electric-mining-drill` | packs: 25 red; until 15:59 |
| R32 | **15:59** | **milestone** | **`electric-mining-drill`** | **minute 16.0** |
| R33 | 16:00–16:05 | build | `iron_smelter_early` iron smelting, early ×1 (now 1) | +149 iron plates a minute (total 405); first output 27:30 |
| R34 | 16:05–16:10 | build | `copper_smelter_early` copper smelting, early ×1 (now 1) | +75 copper plates a minute (total 195); first output 39:25 |
| R35 | 16:10–16:30 | build | `fuel_mine` coal for fuel ×1 (now 1) | +138 fuel a minute (total 442); first output 18:10 |
| R36 | 16:30–16:35 | build | `iron_smelter_early` iron smelting, early ×1 (now 2) | +149 iron plates a minute (total 554); first output 27:30 |
| R37 | 16:35–16:40 | build | `copper_smelter_early` copper smelting, early ×1 (now 2) | +75 copper plates a minute (total 270); first output 39:25 |
| R38 | 16:40–16:45 | build | `iron_smelter_early` iron smelting, early ×1 (now 3) | +149 iron plates a minute (total 703); first output 27:30 |
| R39 | 16:45–16:50 | build | `copper_smelter_early` copper smelting, early ×1 (now 3) | +75 copper plates a minute (total 345); first output 39:25 |
| R40 | 16:50–17:10 | build | `fuel_mine` coal for fuel ×1 (now 2) | +138 fuel a minute (total 580); first output 18:50 |
| R41 | 17:10–17:25 | build | `iron_smelter_early` iron smelting, early ×3 (now 6) | +447 iron plates a minute (total 1150); first output 28:30 |
| R42 | 17:55 | research | `logistics`, `fast-inserter`, `gun-turret`, `military`, `steel-processing` | packs: 120 red; until 31:25 with breaks (6:57 of work) |
| R43 | 18:00–19:02 | build | `fuel_mine_early` first electric drills, coal ×1 (now 1) | +343 fuel a minute (total 923); first output 20:45 |
| R44 | 22:00–27:50 | build | `iron_mine_early` first electric drills, iron ×2 (now 2) | +900 iron ore a minute (total 900); first output 25:50 |
| R45 | 27:50–28:47 | build | `stone_mine` stone mine ×1 (now 1) | +594 stone a minute (total 654); first output 30:30 |
| R46 | 28:55–29:17 | build | `coal_mine` coal for production ×1 (now 1) | +536 coal a minute (total 536); first output 31:00 |
| R47 | 30:50–32:52 | build | `belt_mall_early` belts, early ×1 (now 1) | +222 belts a minute (total 277); first output 34:35 |
| R48 | **31:25** | **milestone** | **`steel-processing`** | **minute 31.4** |
| R49 | 31:40 | research | `logistic-science-pack` | packs: 75 red; until 35:43 with breaks (2:05 of work) |
| R50 | 32:55–33:23 | build | `brick_furnace` brick smelting ×1 (now 1) | +226 bricks a minute (total 226); first output 35:05 |
| R51 | 34:20–36:01 | build | `copper_mine_early` first electric drills, copper ×1 (now 1) | +237 copper ore a minute (total 237); first output 37:45 |
| R52 | **35:43** | **milestone** | **`logistic-science-pack`** | **minute 35.7** |
| R53 | 36:05–37:29 | build | `copper_mine` copper mine ×1 (now 1) | +1587 copper ore a minute (total 1824); first output 42:45 |
| R54 | 37:30–38:44 | build | `steel_furnace` steel smelting ×1 (now 1) | +342 steel a minute (total 342); first output 40:25 |
| R55 | 38:50–39:30 | build | `science_red` red science ×2 (now 2) | +76 red packs a minute (total 91); first output 41:00 |
| R56 | 39:30–40:55 | build | `iron_mine` iron mine ×1 (now 1) | +1943 iron ore a minute (total 2843); first output 42:45 |
| R57 | 40:55–41:24 | build | `power_plant` steam power plant ×1 (now 1) | +24000 kW |
| R58 | 41:50–43:43 | build | `iron_smelter` iron smelting ×1 (now 1) | +1939 iron plates a minute (total 3089); first output 45:25 |
| R59 | 43:45–44:25 | build | `science_green` green science ×2 (now 2) | +90 green packs a minute (total 90); first output 45:50 |
| R60 | 44:25–45:39 | build | `steel_furnace` steel smelting ×1 (now 2) | +342 steel a minute (total 684); first output 48:05 |
| R61 | 45:45–46:32 | build | `labs` labs ×1 (now 1) |  |
| R62 | 46:40–47:54 | build | `steel_furnace` steel smelting ×1 (now 3) | +342 steel a minute (total 1026); first output 50:05 |
| R63 | 47:10 | research | `steel-axe`, `heavy-armor`, `radar`, `stone-wall`, `military-2`, `automation-2`, `advanced-material-processing`, `engine`, `logistics-2`, `automobilism`, `fluid-handling`, `oil-gathering` | packs: 745 red, 685 green; until 56:17 |
| R64 | 48:25–49:58 | build | `copper_smelter` copper smelting ×1 (now 1) | +1523 copper plates a minute (total 1868); first output 51:40 |
| R65 | 50:00–50:41 | build | `green_circuits` green circuits ×1 (now 1) | +700 green circuits a minute (total 868); first output 53:20 |
| R66 | 50:45–52:14 | build | `power_plant` steam power plant ×2 (now 3) | +48000 kW |
| R67 | 52:45–53:32 | build | `labs` labs ×1 (now 2) |  |
| R68 | 53:35–55:28 | build | `iron_smelter` iron smelting ×1 (now 2) | +1939 iron plates a minute (total 5028); first output 57:10 |
| R69 | 55:45–57:09 | build | `copper_mine` copper mine ×1 (now 2) | +1587 copper ore a minute (total 3411); first output 58:50 |
| R70 | **56:17** | **milestone** | **`oil-gathering`** | **minute 56.3** |
| R71 | 56:20 | research | `research-speed-1`, `oil-processing`, `research-speed-2`, `military-science-pack`, `plastics`, `advanced-circuit`, `sulfur-processing`, `chemical-science-pack` | packs: 955 red, 955 green; until 66:22 |
| R72 | 57:30–59:58 | build | `oil_refinery` oil refining ×2 (now 2) | +10380 petroleum gas, 6884 light oil, 306 heavy oil a minute (total 10380, 6884, 306); first output 60:25 |
| R73 | 60:40–62:13 | build | `copper_smelter` copper smelting ×1 (now 2) | +1523 copper plates a minute (total 3391); first output 63:55 |
| R74 | 62:15–64:08 | build | `iron_smelter` iron smelting ×1 (now 3) | +1939 iron plates a minute (total 6967); first output 66:25 |
| R75 | 64:10–65:36 | build | `green_circuits` green circuits ×2 (now 3) | +1400 green circuits a minute (total 2268); first output 67:05 |
| R76 | 65:45–66:14 | build | `power_plant` steam power plant ×1 (now 4) | +24000 kW |
| R77 | **66:22** | **milestone** | **`chemical-science-pack`** | **minute 66.4** |
| R78 | 66:25–66:45 | build | `plastic` plastic ×1 (now 1) | +536 plastic a minute (total 536); first output 68:25 |
| R79 | 66:45–67:48 | build | `red_circuits` red circuits ×1 (now 1) | +188 red circuits a minute (total 188); first output 70:05 |
| R80 | 67:50–68:10 | build | `sulfur` sulfur ×1 (now 1) | +138 sulfur a minute (total 138); first output 69:50 |
| R81 | 68:10–68:30 | build | `solid_fuel` solid fuel ×1 (now 1) | +937 fuel a minute (total 1860); first output 70:10 |
| R82 | 68:45–69:20 | build | `science_blue` blue science ×1 (now 1) | +36 blue packs a minute (total 36); first output 72:05 |
| R83 | 69:25–69:45 | build | `solid_fuel` solid fuel ×1 (now 2) | +937 fuel a minute (total 2797); first output 71:25 |
| R84 | 69:45–70:20 | build | `science_blue` blue science ×1 (now 2) | +36 blue packs a minute (total 72); first output 72:05 |
| R85 | 70:45–71:05 | build | `plastic` plastic ×1 (now 2) | +536 plastic a minute (total 1072); first output 72:45 |
| R86 | 71:45–73:10 | build | `iron_mine` iron mine ×1 (now 2) | +1943 iron ore a minute (total 4786); first output 74:50 |
| R87 | 73:25 | research | `modules`, `productivity-module`, `speed-module`, `battery`, `explosives`, `advanced-oil-processing`, `lubricant`, `electric-engine`, `robotics`, `construction-robotics`, `worker-robots-speed-1`, `worker-robots-speed-2`, `land-mine`, `mining-productivity-1`, `low-density-structure`, `processing-unit` | packs: 1900 red, 1900 green, 1100 blue; until 89:25 |
| R88 | 73:45–75:38 | build | `iron_smelter` iron smelting ×1 (now 4) | +1939 iron plates a minute (total 8906); first output 77:25 |
| R89 | 77:45–78:48 | build | `red_circuits` red circuits ×1 (now 2) | +188 red circuits a minute (total 376); first output 80:30 |
| R90 | 78:50–82:50 | build | `iron_mine` iron mine ×2 (now 4) | +3886 iron ore a minute (total 8672); first output 81:55 |
| R91 | **89:25** | **milestone** | **`processing-unit`** | **minute 89.4** |
| R92 | 89:25 | research | `advanced-material-processing-2`, `railway`, `production-science-pack`, `utility-science-pack` | packs: 525 red, 525 green, 450 blue; until 94:56 |
| R93 | 89:25–89:45 | build | `blue_circuits` blue circuits ×1 (now 1) | +34 blue circuits a minute (total 34); first output 91:25 |
| R94 | 89:45–90:25 | build | `low_density` low density structures ×2 (now 2) | +60 low density structures a minute (total 60); first output 91:45 |
| R95 | 90:30–90:50 | build | `blue_circuits` blue circuits ×1 (now 2) | +34 blue circuits a minute (total 68); first output 92:30 |
| R96 | **94:56** | **milestone** | **`utility-science-pack`** | **minute 94.9** |
| R97 | 95:00 | research | `circuit-network`, `flammables`, `rocket-fuel` | packs: 450 red, 450 green, 300 blue; until 99:00 |
| R98 | 95:00–96:27 | build | `science_purple` purple science ×2 (now 2) | +106 purple packs a minute (total 106); first output 97:25 |
| R99 | 96:30–97:15 | build | `science_yellow` yellow science ×1 (now 1) | +59 yellow packs a minute (total 59); first output 98:55 |
| R100 | **99:00** | **milestone** | **`rocket-fuel`** | **minute 99.0** |
| R101 | 99:00–99:28 | build | `rocket_fuel` rocket fuel ×1 (now 1) | +39 rocket fuel a minute (total 39); first output 101:10 |
| R102 | 99:15 | research | `productivity-module-2`, `speed-module-2`, `solar-energy`, `concrete`, `electric-energy-distribution-1`, `electric-energy-accumulators`, `effect-transmission`, `productivity-module-3`, `speed-module-3`, `rocket-silo` | packs: 2595 red, 2595 green, 1825 blue, 1675 purple, 1000 yellow; until 128:31 |
| R103 | 99:30–99:58 | build | `rocket_fuel` rocket fuel ×1 (now 2) | +39 rocket fuel a minute (total 78); first output 101:40 |
| R104 | **128:31** | **milestone** | **`rocket-silo`** | **minute 128.5** |
| R105 | 128:35–129:08 | build | `rocket_silo` rocket silo with beacons ×1 (now 1) |  |
| R106 | 129:30 | research | 100 rocket parts | uses 720 blue circuits, 720 low density structures, 720 rocket fuel; until 132:47 with breaks (3:06 of work) |
| R107 | **132:47** | **done** | **100 rocket parts** | **minute 132.8** |
| R108 | 132:50 | research | rocket launch | uses no items; until 133:30 |
| R109 | **133:30** | **done** | **rocket launch** | **minute 133.5** |

## Blocks

A block's machines and its share of the replay's belts and other entities, rounded;
it is not a layout.

| Block | One copy | Gives a minute | Takes a minute |
|---|---|---|---|
| `burner_iron` burner drills with furnaces, iron | burner drills: 2, stone furnaces: 2 | 30 iron plates | 8 fuel |
| `iron_mine_early` first electric drills, iron | electric drills: 15; with belts 109, inserters 51, poles 22 | 450 iron ore | 21 fuel |
| `burner_copper` burner drills with furnaces, copper | burner drills: 2, stone furnaces: 2 | 30 copper plates | 8 fuel |
| `copper_mine_early` first electric drills, copper | electric drills: 8; with belts 210, inserters 26, poles 19 | 237 copper ore | 12 fuel |
| `burner_stone` burner drills, stone | burner drills: 2 | 30 stone | 6 fuel |
| `burner_fuel` burner drills, coal | burner drills: 3 | 38 fuel | – |
| `fuel_mine_early` first electric drills, coal | electric drills: 12; with belts 63, poles 10 | 343 fuel | – |
| `iron_smelter_early` iron smelting, early | stone furnaces: 8 | 149 iron plates | 11 fuel, 150 iron ore |
| `copper_smelter_early` copper smelting, early | stone furnaces: 4 | 75 copper plates | 75 copper ore, 6 fuel |
| `belt_mall_early` belts, early | assemblers 1: 14; with belts 62, inserters 46, poles 14, chests 13 | 222 belts | 17 fuel, 334 iron plates |
| `green_circuits_early` green circuits, early | assemblers 1: 4; with belts 6, inserters 12, poles 4, chests 2 | 84 green circuits | 126 copper plates, 5 fuel, 84 iron plates |
| `science_red_early` red science, early | assemblers 1: 3; with poles 1 | 15 red packs | 16 copper plates, 4 fuel, 31 iron plates |
| `power_plant_early` first steam engines | boilers: 2, steam engines: 4; with belts 16, inserters 2, poles 3, pipes 2 | 3600 kW | – |
| `starter_start` starting drill and furnace | burner drill and furnace | 16 iron plates | 4 fuel |
| `labs_early` first labs | labs: 3; with belts 23, inserters 3, poles 3 | – | – |
| `iron_mine` iron mine | electric drills: 61; with belts 365, poles 27, pipes 1 | 1943 iron ore | 85 fuel |
| `copper_mine` copper mine | electric drills: 54; with belts 363, poles 28, pipes 1 | 1587 copper ore | 75 fuel |
| `stone_mine` stone mine | electric drills: 18; with belts 268, poles 8, pipes 8 | 594 stone | 26 fuel |
| `iron_smelter` iron smelting | steel furnaces: 52; with belts 404, inserters 107, poles 32, pipes 3, chests 1 | 1939 iron plates | 71 fuel, 1940 iron ore |
| `copper_smelter` copper smelting | steel furnaces: 41; with belts 302, inserters 110, poles 33, pipes 8 | 1523 copper plates | 1524 copper ore, 55 fuel |
| `brick_furnace` brick smelting | stone furnaces: 12; with belts 105, inserters 24, poles 6 | 226 bricks | 17 fuel, 452 stone |
| `steel_furnace` steel smelting | stone furnaces: 92; with belts 169, inserters 96, poles 32, pipes 1, chests 1 | 342 steel | 125 fuel, 1710 iron plates |
| `belt_mall` belts | assemblers 1: 5; with belts 28, inserters 19, poles 5, chests 3 | 55 belts | 6 fuel, 84 iron plates |
| `green_circuits` green circuits | assemblers 2: 23; with belts 100, inserters 69, poles 24, chests 4 | 700 green circuits | 1050 copper plates, 53 fuel, 700 iron plates |
| `red_circuits` red circuits | assemblers 2: 29; with belts 178, inserters 88, poles 32, pipes 7, chests 1 | 188 red circuits | 375 copper plates, 68 fuel, 375 green circuits, 375 plastic |
| `blue_circuits` blue circuits | assemblers 2: 8; with belts 38, inserters 27, poles 7, pipes 17 | 34 blue circuits | 21 fuel, 675 green circuits, 4 iron plates, 68 red circuits, 17 sulfur |
| `plastic` plastic | chemical plants: 6; with belts 49, inserters 16, poles 10, pipes 15 | 536 plastic | 268 coal, 20 fuel, 5361 petroleum gas |
| `sulfur` sulfur | chemical plants: 1; with belts 6, inserters 1, pipes 9 | 138 sulfur | 4 fuel, 2070 petroleum gas |
| `low_density` low density structures | assemblers 2: 10; with belts 44, inserters 34, poles 6 | 30 low density structures | 600 copper plates, 24 fuel, 150 plastic, 60 steel |
| `rocket_fuel` rocket fuel | assemblers 2: 13; with belts 60, inserters 28, poles 8, pipes 44 | 39 rocket fuel | 31 fuel, 4290 light oil |
| `science_red` red science | assemblers 1: 5; with belts 30, inserters 12, poles 5, chests 1 | 38 red packs | 38 copper plates, 7 fuel, 75 iron plates |
| `science_green` green science | assemblers 1: 6; with belts 43, inserters 14, poles 5, chests 2 | 45 green packs | 45 belts, 7 fuel, 45 green circuits, 135 iron plates |
| `science_blue` blue science | assemblers 2: 20; with belts 96, inserters 52, poles 14, pipes 1 | 36 blue packs | 48 fuel, 142 iron plates, 54 red circuits, 36 steel, 18 sulfur |
| `science_purple` purple science | assemblers 2: 20; with belts 104, inserters 79, poles 21, chests 2 | 53 purple packs | 47 fuel, 88 green circuits, 132 iron plates, 176 red circuits, 438 steel, 263 stone, 176 bricks |
| `science_yellow` yellow science | assemblers 2: 24, chemical plants: 3; with belts 119, inserters 52, poles 18, pipes 24 | 59 yellow packs | 40 blue circuits, 40 copper plates, 66 fuel, 99 green circuits, 296 heavy oil, 135 iron plates, 60 low density structures, 40 steel, 79 sulfur |
| `coal_mine` coal for production | electric drills: 16; with belts 82, inserters 6, poles 8, chests 3 | 536 coal | 23 fuel |
| `fuel_mine` coal for fuel | electric drills: 4; with belts 21, inserters 2, poles 2, chests 1 | 138 fuel | – |
| `oil_refinery` oil refining | chemical plants: 3, refineries: 7, pumpjacks: 8, tanks: 2; with belts 25, poles 58, pipes 285 | 5190 petroleum gas, 3442 light oil, 153 heavy oil | – |
| `solid_fuel` solid fuel | chemical plants: 5; with inserters 5, poles 6, pipes 41, chests 1 | 937 fuel | 3181 light oil |
| `power_plant` steam power plant | boilers: 13, steam engines: 27; with belts 59, inserters 14, poles 18, pipes 23 | 24000 kW | – |
| `labs` labs | labs: 30; with belts 141, inserters 54, poles 22 | – | – |
| `rocket_silo` rocket silo with beacons | beacons: 30, productivity modules 3: 4, rocket silo: 1, speed modules: 40; with belts 69, inserters 5, poles 18, chests 8 | – | – |
