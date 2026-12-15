# Stages of the speedrun

Written by `tools/replay-stages.py` from the replay `zaspar-1-59` as `factorio_solver/replay_gantt.py` draws it
(`results/replay-zaspar-1-59.gantt.html`); don't edit by hand. It is the player's real run, from the
landing to the launch, not a model: what the replay's action log says was built and when.

## Entities

- **Stage** (`R01`..): a step of the speedrun route, an object of its own that the table
  below shows one to a line, in order of start time. Its parts: what stands before it,
  the action (its kind) and what stands after it. The numbers stay as long as the replay
  isn't read again. A `build` stage is a wave of the chart: the builds of one row (a machine,
  its recipe or ore) with gaps of at most 90 s; `(now N)` is how many of the row stand after
  it, taken-down machines subtracted. A `research` stage is the researches leading to a
  milestone, from the end of the one before. In the mod a stage is a task of the goal
  machine (`StageTask`) for the stages the mod has blueprints for (blueprints/orders.lua).
  - Kinds: `build` (a wave of builds), `research` (the researches of one milestone), and
    the bold `milestone` and `done` (below).
- **Milestone**: the research that closes the stages above it; the table marks it with a
  bold stage of kind `milestone`. In the mod it is no task but a check: only reached
  or not, with how far it is until it is (`controllers/milestone.lua`). The tick it was
  reached is only shown (`controllers/splits_gui.lua`): nothing decides by it.
- Time is minutes:seconds of game time in the replay. Hand work (rocks, hand-crafting) is not
  in the log, so it has no stage; nor have the links (belts, inserters, poles, pipes, chests)
  that the chart draws as one row.

| Stage | Time | Kind | What | Details |
|---|---|---|---|---|
| R01 | 0:23–3:08 | build | burner mining drill: iron-ore ×16 (now 16) |  |
| R02 | 0:24–2:43 | build | stone furnace: iron-plate ×16 (now 16) |  |
| R03 | 3:40–4:36 | build | burner mining drill: coal ×25 (now 24) |  |
| R04 | 5:10–5:11 | build | burner mining drill: copper-ore ×8 (now 8) |  |
| R05 | 5:13–5:15 | build | stone furnace: copper-plate ×8 (now 8) |  |
| R06 | 5:48–5:49 | build | burner mining drill: stone ×4 (now 4) |  |
| R07 | 6:17 | build | offshore pump ×1 (now 1) |  |
| R08 | 6:18 | build | boiler ×1 (now 1) |  |
| R09 | 6:19 | build | steam engine ×1 (now 1) |  |
| R10 | 6:22 | research | `steam-power`, `electronics`, `automation-science-pack`, `automation` | packs: 10 automation; until 8:23 |
| R11 | 6:42 | build | lab ×1 (now 1) |  |
| R12 | **8:23** | **milestone** | **`automation`** | **minute 8.4** |
| R13 | 8:23 | research | `electric-mining-drill` | packs: 25 automation; until 10:24 |
| R14 | 8:31 | build | assembling machine 1: iron-gear-wheel ×2 (now 2) |  |
| R15 | 8:31 | build | assembling machine 1: copper-cable ×1 (now 1) |  |
| R16 | 8:31 | build | assembling machine 1: pipe ×1 (now 1) |  |
| R17 | 8:40–8:41 | build | assembling machine 1: automation-science-pack ×3 (now 3) |  |
| R18 | 8:56–9:05 | build | lab ×3 (now 3) |  |
| R19 | 9:55 | build | boiler ×3 (now 4) |  |
| R20 | 9:56 | build | steam engine ×3 (now 4) |  |
| R21 | **10:24** | **milestone** | **`electric-mining-drill`** | **minute 10.4** |
| R22 | 10:24 | research | `logistics`, `fast-inserter`, `gun-turret`, `military`, `steel-processing` | packs: 120 automation; until 18:46 |
| R23 | 10:37–11:01 | build | electric mining drill: iron-ore ×15 (now 15) |  |
| R24 | 11:09–11:13 | build | stone furnace: iron-plate ×24 (now 40) |  |
| R25 | 12:00–12:16 | build | assembling machine 1: iron-gear-wheel ×3 (now 5) |  |
| R26 | 12:01 | build | assembling machine 1: transport-belt ×1 (now 1) |  |
| R27 | 12:59–13:01 | build | electric mining drill: copper-ore ×8 (now 8) |  |
| R28 | 13:07–13:15 | build | stone furnace: copper-plate ×12 (now 20) |  |
| R29 | 13:35 | build | assembling machine 1: pipe ×1 (now 2) |  |
| R30 | 13:49–13:53 | build | assembling machine 1: copper-cable ×4 (now 5) |  |
| R31 | 13:53–13:54 | build | assembling machine 1: electronic-circuit ×4 (now 4) |  |
| R32 | 14:49 | build | boiler ×4 (now 8) |  |
| R33 | 14:50 | build | steam engine ×4 (now 8) |  |
| R34 | 15:41–15:46 | build | electric mining drill: iron-ore ×15 (now 30) |  |
| R35 | 15:58–16:04 | build | stone furnace: iron-plate ×24 (now 64) |  |
| R36 | 17:02 | build | assembling machine 1: iron-gear-wheel ×4 (now 9) |  |
| R37 | 17:05–17:20 | build | assembling machine 1: inserter ×2 (now 2) |  |
| R38 | 17:20 | build | assembling machine 1: transport-belt ×1 (now 2) |  |
| R39 | 18:34–18:39 | build | electric mining drill: coal ×14 (now 12) |  |
| R40 | **18:46** | **milestone** | **`steel-processing`** | **minute 18.8** |
| R41 | 18:46 | research | `logistic-science-pack` | packs: 75 automation; until 27:09 |
| R42 | 19:55–20:09 | build | steam engine ×20 (now 28) |  |
| R43 | 20:05–20:06 | build | boiler ×6 (now 14) |  |
| R44 | 21:02–21:29 | build | electric mining drill: iron-ore ×30 (now 60) |  |
| R45 | 21:45–23:02 | build | stone furnace: iron-plate ×48 (now 112) |  |
| R46 | 23:46–23:47 | build | assembling machine 1: iron-gear-wheel ×2 (now 11) |  |
| R47 | 23:47 | build | assembling machine 1: pipe ×3 (now 5) |  |
| R48 | 25:06–25:37 | build | electric mining drill: coal ×38 (now 49) |  |
| R49 | 27:00–27:28 | build | electric mining drill: copper-ore ×44 (now 52) |  |
| R50 | **27:09** | **milestone** | **`logistic-science-pack`** | **minute 27.1** |
| R51 | 27:15 | build | stone furnace: steel-plate ×4 (now 4) |  |
| R52 | 27:49 | research | `steel-axe`, `heavy-armor`, `radar`, `stone-wall`, `military-2`, `automation-2`, `advanced-material-processing`, `engine`, `logistics-2`, `automobilism`, `fluid-handling`, `oil-gathering` | packs: 745 automation, 685 logistic; until 44:27 |
| R53 | 28:16–29:51 | build | stone furnace: copper-plate ×60 (now 72) |  |
| R54 | 30:10–30:22 | build | assembling machine 1: automation-science-pack ×10 (now 13) |  |
| R55 | 30:28–30:39 | build | assembling machine 1: logistic-science-pack ×12 (now 12) |  |
| R56 | 31:16–31:39 | build | lab ×32 (now 35) |  |
| R57 | 32:25–32:27 | build | assembling machine 1: copper-cable ×8 (now 13) |  |
| R58 | 32:27–32:28 | build | assembling machine 1: electronic-circuit ×8 (now 12) |  |
| R59 | 33:05–33:06 | build | assembling machine 1: grenade ×6 (now 6) |  |
| R60 | 33:50–34:21 | build | electric mining drill: iron-ore ×23 (now 83) |  |
| R61 | 34:45–35:12 | build | stone furnace: iron-plate ×24 (now 120) |  |
| R62 | 35:02–35:18 | build | stone furnace: steel-plate ×24 (now 24) |  |
| R63 | 35:44–35:49 | build | electric mining drill: stone ×20 (now 20) |  |
| R64 | 36:01–36:04 | build | stone furnace: stone-brick ×12 (now 12) |  |
| R65 | 36:16 | build | assembling machine 2: steel-furnace ×1 (now 1) |  |
| R66 | 37:29–38:00 | build | boiler ×20 (now 34) |  |
| R67 | 37:30–38:02 | build | steam engine ×48 (now 68) |  |
| R68 | 39:41–40:37 | build | electric mining drill: iron-ore ×78 (now 161) |  |
| R69 | 41:53–41:57 | build | steel furnace: steel-plate ×24 (now 24) |  |
| R70 | 41:54–46:37 | build | steel furnace: iron-plate ×108 (now 108) |  |
| R71 | 43:53–43:54 | build | assembling machine 1: fast-transport-belt ×4 (now 4) |  |
| R72 | 43:54 | build | assembling machine 1: electric-mining-drill ×1 (now 1) |  |
| R73 | 43:54 | build | assembling machine 1: assembling-machine-1 ×1 (now 1) |  |
| R74 | 44:18 | build | assembling machine 1: assembling-machine-2 ×1 (now 1) |  |
| R75 | **44:27** | **milestone** | **`oil-gathering`** | **minute 44.5** |
| R76 | 44:27 | research | `research-speed-1`, `oil-processing`, `research-speed-2`, `military-science-pack`, `plastics`, `advanced-circuit`, `sulfur-processing`, `chemical-science-pack` | packs: 955 automation, 955 logistic; until 55:26 |
| R77 | 45:01 | build | assembling machine 2: inserter ×2 (now 2) |  |
| R78 | 45:01 | build | assembling machine 2: transport-belt ×1 (now 1) |  |
| R79 | 45:01–45:17 | build | assembling machine 2: iron-gear-wheel ×6 (now 6) |  |
| R80 | 45:02–45:16 | build | assembling machine 2: copper-cable ×12 (now 12) |  |
| R81 | 45:17–45:18 | build | assembling machine 2: pipe ×3 (now 3) |  |
| R82 | 45:29 | build | assembling machine 2: engine-unit ×5 (now 0) |  |
| R83 | 46:08–46:15 | build | assembling machine 2: automation-science-pack ×10 (now 10) |  |
| R84 | 46:09–46:15 | build | assembling machine 2: logistic-science-pack ×12 (now 12) |  |
| R85 | 47:33–48:26 | build | pumpjack ×16 (now 16) |  |
| R86 | 50:20 | build | pump ×1 (now 1) |  |
| R87 | 51:47–51:55 | build | oil refinery ×10 (now 10) |  |
| R88 | 52:13–52:15 | build | storage tank ×4 (now 4) |  |
| R89 | 52:22 | build | chemical plant: sulfur ×1 (now 1) |  |
| R90 | 52:22–52:23 | build | chemical plant: plastic-bar ×4 (now 4) |  |
| R91 | 52:46–52:47 | build | assembling machine 2: copper-cable ×5 (now 17) |  |
| R92 | 53:06–53:48 | build | assembling machine 2: advanced-circuit ×30 (now 30) |  |
| R93 | 53:37–53:42 | build | assembling machine 2: productivity-module ×4 (now 4) |  |
| R94 | 54:47–55:05 | build | assembling machine 2: engine-unit ×18 (now 18) |  |
| R95 | 54:48–55:04 | build | assembling machine 2: chemical-science-pack ×18 (now 18) |  |
| R96 | **55:26** | **milestone** | **`chemical-science-pack`** | **minute 55.4** |
| R97 | 55:26 | research | `modules`, `productivity-module`, `speed-module`, `battery`, `explosives`, `advanced-oil-processing`, `lubricant`, `electric-engine`, `robotics`, `construction-robotics`, `worker-robots-speed-1`, `worker-robots-speed-2`, `land-mine`, `mining-productivity-1`, `low-density-structure`, `processing-unit` | packs: 1900 automation, 1900 logistic, 1100 chemical, 100 military; until 80:29 |
| R98 | 55:28–55:29 | build | electric mining drill: iron-ore ×3 (now 161) |  |
| R99 | 56:30 | build | boiler ×1 (now 34) |  |
| R100 | 57:59–58:01 | build | assembling machine 2: military-science-pack ×2 (now 2) |  |
| R101 | 58:03 | build | assembling machine 2: copper-cable ×1 (now 18) |  |
| R102 | 58:03 | build | assembling machine 2: small-electric-pole ×1 (now 1) |  |
| R103 | 59:05–59:07 | build | electric mining drill: coal ×2 (now 50) |  |
| R104 | 60:37–60:38 | build | chemical plant: battery ×3 (now 3) |  |
| R105 | 60:39 | build | chemical plant: sulfuric-acid ×1 (now 1) |  |
| R106 | 61:09 | build | steel furnace: steel-plate ×6 (now 30) |  |
| R107 | 61:35–62:47 | build | pump ×12 (now 12) |  |
| R108 | 61:56–61:57 | build | storage tank ×6 (now 10) |  |
| R109 | 62:12–62:14 | build | chemical plant: solid-fuel-from-light-oil ×2 (now 2) |  |
| R110 | 62:28 | build | boiler ×6 (now 40) |  |
| R111 | 62:30–62:32 | build | steam engine ×12 (now 80) |  |
| R112 | 63:00 | build | chemical plant: lubricant ×1 (now 1) |  |
| R113 | 63:03 | build | chemical plant: light-oil-cracking ×2 (now 2) |  |
| R114 | 63:28–63:29 | build | assembling machine 2: engine-unit ×5 (now 23) |  |
| R115 | 63:30 | build | assembling machine 2: electric-engine-unit ×5 (now 5) |  |
| R116 | 63:47–64:01 | build | assembling machine 2: flying-robot-frame ×11 (now 11) |  |
| R117 | 64:19 | build | assembling machine 2: chemical-plant ×1 (now 1) |  |
| R118 | 64:27 | build | assembling machine 2: speed-module ×1 (now 1) |  |
| R119 | 65:40 | build | assembling machine 2: construction-robot ×1 (now 1) |  |
| R120 | 65:52 | build | assembling machine 2: steam-engine ×1 (now 1) |  |
| R121 | 66:12 | build | chemical plant: explosives ×2 (now 2) |  |
| R122 | 66:24 | build | assembling machine 2: land-mine ×4 (now 4) |  |
| R123 | 66:46–66:49 | build | assembling machine 2: electronic-circuit ×12 (now 12) |  |
| R124 | 67:02–67:04 | build | steel furnace: iron-plate ×12 (now 120) |  |
| R125 | 69:20–70:02 | build | chemical plant: solid-fuel-from-light-oil ×14 (now 16) |  |
| R126 | 69:22–71:23 | build | steam engine ×28 (now 108) |  |
| R127 | 71:53 | build | chemical plant: heavy-oil-cracking ×4 (now 4) |  |
| R128 | 71:57–72:02 | build | boiler ×14 (now 54) |  |
| R129 | 72:05–72:27 | build | lab ×8 (now 43) |  |
| R130 | 72:07–73:01 | build | oil refinery ×4 (now 14) |  |
| R131 | 75:28–79:14 | build | steel furnace: copper-plate ×96 (now 96) |  |
| R132 | 75:44–78:35 | build | electric mining drill: copper-ore ×131 (now 183) |  |
| R133 | 80:23–82:31 | build | assembling machine 2: copper-cable ×28 (now 46) |  |
| R134 | 80:23–82:58 | build | assembling machine 2: electronic-circuit ×24 (now 36) |  |
| R135 | **80:29** | **milestone** | **`processing-unit`** | **minute 80.5** |
| R136 | 80:29 | research | `advanced-material-processing-2`, `railway`, `production-science-pack`, `utility-science-pack` | packs: 525 automation, 525 logistic, 450 chemical; until 85:03 |
| R137 | 80:52–83:54 | build | steel furnace: steel-plate ×12 (now 42) |  |
| R138 | 80:55–81:46 | build | chemical plant: plastic-bar ×8 (now 12) |  |
| R139 | 82:32–84:49 | build | assembling machine 2: processing-unit ×16 (now 16) |  |
| R140 | 82:33–84:43 | build | assembling machine 2: advanced-circuit ×20 (now 50) |  |
| R141 | 82:34–84:11 | build | assembling machine 2: low-density-structure ×20 (now 20) |  |
| R142 | 84:34–91:30 | build | steam engine ×68 (now 176) |  |
| R143 | **85:03** | **milestone** | **`utility-science-pack`** | **minute 85.0** |
| R144 | 85:03 | research | `circuit-network`, `flammables`, `rocket-fuel` | packs: 450 automation, 450 logistic, 300 chemical; until 90:21 |
| R145 | 85:18–86:06 | build | boiler ×34 (now 88) |  |
| R146 | 87:44–88:02 | build | steel furnace: iron-plate ×22 (now 142) |  |
| R147 | 87:51–88:02 | build | steel furnace: steel-plate ×10 (now 52) |  |
| R148 | 89:36–93:24 | build | steel furnace: iron-plate ×98 (now 240) |  |
| R149 | 89:36–94:04 | build | steel furnace: steel-plate ×86 (now 138) |  |
| R150 | 89:53–92:41 | build | electric mining drill: iron-ore ×144 (now 305) |  |
| R151 | **90:21** | **milestone** | **`rocket-fuel`** | **minute 90.3** |
| R152 | 90:21 | research | `productivity-module-2`, `speed-module-2`, `solar-energy`, `concrete`, `electric-energy-distribution-1`, `electric-energy-accumulators`, `effect-transmission`, `productivity-module-3`, `speed-module-3`, `rocket-silo` | packs: 2595 automation, 2595 logistic, 1825 chemical, 1675 production, 1000 utility; until 114:17 |
| R153 | 93:15–94:52 | build | assembling machine 2: production-science-pack ×16 (now 16) |  |
| R154 | 93:16–94:52 | build | assembling machine 2: electric-furnace ×9 (now 9) |  |
| R155 | 93:17–94:52 | build | assembling machine 2: rail ×8 (now 8) |  |
| R156 | 93:59–94:03 | build | assembling machine 2: iron-stick ×3 (now 3) |  |
| R157 | 94:18 | build | lab ×2 (now 45) |  |
| R158 | 96:54–97:27 | build | lab ×24 (now 69) |  |
| R159 | 98:16–98:48 | build | assembling machine 2: rocket-fuel ×16 (now 16) |  |
| R160 | 100:17–100:47 | build | assembling machine 2: wooden-chest ×3 (now 3) |  |
| R161 | 100:19–100:27 | build | assembling machine 2: productivity-module-3 ×4 (now 4) |  |
| R162 | 100:27 | build | assembling machine 2: utility-science-pack ×1 (now 1) |  |
| R163 | 101:34–105:16 | build | beacon ×20 (now 20) |  |
| R164 | 104:08–105:12 | build | electric mining drill: iron-ore ×2 (now 305) |  |
| R165 | 106:19–106:28 | build | assembling machine 2: concrete ×10 (now 10) |  |
| R166 | 109:19 | build | assembling machine 2: rocket-silo ×1 (now 1) |  |
| R167 | 112:01–112:07 | build | assembling machine 2: rocket-fuel ×10 (now 26) |  |
| R168 | 112:34 | build | electric mining drill: iron-ore ×1 (now 305) |  |
| R169 | 113:06–113:10 | build | beacon ×8 (now 20) |  |
| R170 | **114:17** | **milestone** | **`rocket-silo`** | **minute 114.3** |
| R171 | 114:45 | build | rocket silo ×1 (now 1) |  |
| R172 | 114:50–114:59 | build | beacon ×10 (now 30) |  |
| R173 | 116:36–118:22 | build | electric mining drill: iron-ore ×4 (now 305) |  |
| R174 | **118:31** | **done** | **rocket launch** | **minute 118.5** |
