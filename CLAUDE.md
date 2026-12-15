# CLAUDE.md

AIMod is a Factorio 2.1 mod (no Space Age) whose bot plays the game by itself.

**The goal: launch a rocket**, by automation, stage by stage along a speedrun route.

**Priority (user, 2026-12-01):** the right sequence of actions. Speed comes later.

**What a session is for (user, 2026-12-08):** the logic and strategy of getting there. This file holds what decides what to do next; how the code works is in the folder docs (last section).

## How to approach any task

1. Which milestone does it move, and what blocks the first one not reached yet? Say it before writing code.
2. Follow the supply chain of that stage: what it consumes, what makes it, on what power, from which ore.
3. Automate what is consumed in bulk; hand work is only for what a machine is not worth.
4. Order: what must stand first; research runs while building goes on, once the labs hold its packs.
5. Layout and bot mechanics are means: go into them when they block a milestone.
6. Judge by milestones (reached, and at which minute), never by plates a minute. Predict (`node tools/predict.js`) before running.

## The method: find what holds the next milestone, fix that, run again

Every scenario run prints `held` lines (`tests/held.lua`) for each leg between milestones: how long its research alone would take, what the labs were at, and for each science pack what its machines lacked. Take the largest loss of the first lagging leg:

| The report says | The fix |
|---|---|
| labs: `no_research_in_progress` | the order: research queued sooner |
| a pack: no machine makes it | a blueprint and its stage |
| lacks X, the bot had it | delivery: a belt instead of hands |
| lacks X, the bot had none | production of X: its machines, then ore |
| machines working, the leg still long | more science machines |
| labs working, the leg still long | more labs |
| `no_power`, `low_power` | power |

It reaches as far as the build order does (oil); past that the stage check in `unit.log` says what is missing. It measures research only: building time before a research can start is not broken down.

## The route and where the bot stands

The route is Zaspar's 1:59 speedrun: every stage in `STAGES.md` (`R01`..`R174`), milestones in `blueprints/milestones.lua`.

| Milestone (replay minute) | Stages | Research packs (red / green / blue / other) | The replay builds | The bot |
|---|---|---|---|---|
| `automation` (8.4) | R01–R12 | 10 | burner drills 16 Fe, 8 Cu, 24 coal, 4 stone; 24 furnaces; steam, 1 lab | 13.3 min |
| `electric-mining-drill` (10.4) | R13–R21 | 25 | gear, cable, pipe, 3 red machines; 3 labs; 3.6 MW | 17.4 min |
| `steel-processing` (18.8) | R22–R40 | 120 | electric drills in half lanes, furnace lines, circuits, inserters; 7.2 MW | 34.6 min |
| `logistic-science-pack` (27.1) | R41–R50 | 75 | far more drills and furnaces; 25 MW | 39.1 min; order has 14 of 25 MW |
| `oil-gathering` (44.5) | R51–R75 | 745 / 685 | steel furnaces, stone, 13 red + 12 green machines, 35 labs, 61 MW | 124.1 min; the order has 5 of 12 green, 11 of 13 red machines, 31 of 35 labs |
| `chemical-science-pack` (55.4) | R76–R96 | 955 / 955 | pumpjacks, refineries, plastic, sulfur, advanced circuits, engines, blue science | R85, R87, R90: 5 pumpjacks (3 piped), 3 refineries, 4 plastic plants (from the minute-120 save of seed 4); no sulfur, red circuits, engines or blue science |
| `processing-unit` (80.5) | R97–R135 | 1900 / 1900 / 1100 / 100 military | batteries, lubricant, robots, copper at scale; 43 labs, 97 MW | no order; lacks engines, plastic, sulfur, water, petroleum |
| `utility-science-pack` (85.0) | R136–R143 | 525 / 525 / 450 | processing units, low density structure; 108 MW | the same |
| `rocket-fuel` (90.3) | R144–R151 | 450 / 450 / 300 | iron and steel at scale; 156 MW | the same |
| `rocket-silo` (114.3) | R152–R170 | 2595 / 2595 / 1825 / 1675 production, 1000 utility | production and utility science, beacons; 69 labs | the same, plus processing units, batteries, concrete, rocket fuel, heavy and light oil |
| rocket launch (118.5) | R171–R174 | – | the silo, 100 rocket parts | nothing builds towards it |

Bot minutes are seed 4, one game from the start (2026-12-11, with `queue_research`; steel there too). Other seeds (1 / 42 / 950356627), older orders: automation 17.2 / 16.2 / 17.0 and drills 21.4 / 20.4 / 21.4 (2026-12-06), steel 37.5 / 38.7 / 42.1 (2026-12-08). With the power line (below) seed 4 is steel 36.0, logistic 53.9, one game; oil not run.


Minutes of hand-crafting the stage check counts for each leg, by what has to be automated: to oil 11, chemical 16, processing units 463, utility 178, rocket fuel 120, silo 3381.

## What stands between the bot and the rocket

In the order it bites:

1. **The lag grows milestone by milestone:** +5, +7, +16, +12, +80 min on seed 4. Up to logistic the labs wait on packs 68-70 % and have no research queued 14-26 % (`held`). Red machines lack copper 39-57 % of the time: the ones still fed by hand (the bot had it every time). Making more plates is not the fix: a recorded game spends 17 % of the iron and 9 % of the copper it could make (2026-12-08).
   **Since 2026-12-09:** after R27 the order builds three `RedScienceLine` units (iron and copper by belt from the furnace lines, each with its own lab); logistic 68.1 → 50.0, steel 35.9 → 34.9 (seed 4, one game each, not run on other seeds). The one iron line of R23 (24 furnaces, 7.5 plates/s) serves 5-6 gear machines, two mini malls and the three units: they ask 17.6-19.6/s at full work (a ceiling; the `plates` lines of `held`). What holds the leg now (`held`): labs wait on packs 67 % though the red machines stand with full output 49 % (packs reach only each unit's own lab: the other labs get them by hand), and no research is queued 29 %.
2. **Power.** The order has 15 of the 61 MW at oil, no rule watches it, and boilers are fed by hand (more than half of the refuel stops in the planner's count of 2026-12-06). In the same game the far part of the base stayed a network of its own (34 of 101 electric drills): `wire_poles` gives a pair of networks up for good once they are too far apart, and the stage log counts engines whatever their network.
   **Since 2026-12-10** the power rows of the order are one line of up to 16 boilers, placed so that it leads away from the base. A burner inserter under each boiler takes coal off a belt of that line, sent by the first coal column of R48 (66 min on seed 4: before it the burner drills hold the near coal): 15 of 15 boilers fed there, one game; the second plant of the oil stage has no coal line. The plan counts a drill only with its whole mining area on ore, the bot puts one up with any of it: by the bot's rule the boilers' column has 9 / 7 / 7 / 6 drills on seeds 1 / 4 / 42 / 950356627 (4.5-3 coal/s against 3.4 the 15 boilers burn at full load; 7 seen in a game of seed 4, 2026-12-11). A boiler of these rows drives one engine, not two (0.9 MW, half its coal). The furnace blocks take coal on their head row since 2026-12-10, off a chain from the second coal column of R48: in the one run (seed 4) the 60 furnaces of the three near blocks burnt belt coal, steel 34.9 and logistic 51.3 against 36.0 and 53.9 without it; the far iron line (-155, 110) gets no coal belt. **Since 2026-12-11** the plan lays the coal as one bus with splitter branches and stands the furnace blocks in one row (`util/CLAUDE.md`); these game numbers are from before. Seed 4: steel 36.0 against 34.6, logistic 53.9 against 52.0, one game each. To steel-processing: seed 1 43.5 against 43.7, 950356627 45.2 against a run that gave up on `SteamPowerRow`; seed 42 gives up on `RedScienceAtColumn` with and without it.
   **One power row without a place stops the copper** (2026-12-11, one windowed game of seed 4): no water spot for `SteamPowerRow4` within 250 tiles of where the character stood (a headless game found one 280 tiles from the start) marks the row full for good, so the R49 fill, short of power, built no copper pair; green starved and the run stalled at 119.5 min. **Since 2026-12-11** water not found near the character is looked for round the start (to 600 tiles), and each fill stage asks for the row anew (unit tests; not seen in a game).
3. **Green science at scale.** With three pack stations the oil leg took 86-87 min against 45.7 for its research alone, the 3 green machines working 95-97 % of the time (the replay has 12). **Since 2026-12-10** the order builds five and a second `PreGreenScience`: from the minute-60 save of seed 4 the leg took 81.5 min, oil 133.3 against 139.0 (one run each, not run from the start). The 5 green machines then stood 24 % without inserters and belts: the iron line to the third station was planned across itself and never laid, so the second `PreGreenScience` behind it got none. **Fixed 2026-12-11** (the router): the same save gives oil 125.6 (leg 73.8), the green machines working 94 % (one run). No research was queued from logistic to the end of the building stages (52 to 99 min): a stage that builds queued none. **Since 2026-12-11** (`queue_research`: everything the labs can take is queued whatever the bot builds) logistic 50.5 → 39.1 and oil 124.6 → 124.1 (from the start, one run each). What holds the oil leg now: building R42-R49 and the stations (39 to 95 min), then green research (27 min on 5 machines); labs wait on packs 72 %. The `plates ... SHORT` lines are an upper bound, not proof that iron is short: they count the machines' capacity, not their one input inserter (about 0.9 plates/s off a belt). Taken on a bare surface against the code's figure (2026-12-10), plates/s: gear machine 0.93 of 2.0, `MiniMallGears` 1.9 of 4.0, `MiniMallBelts` 1.3 of 3.0, `PreGreenScience` 1.6 of 5.0. So a gear machine works 47 % of the time, and `PreGreenScience` makes 0.22 inserters/s, short of the three green machines (0.25).
4. **Steel.** `SteelFurnaces` (R51: 4 stone furnaces off an iron plate belt) since 2026-12-10, the last stage of oil, as nothing takes steel yet. From the minute-60 save (seed 4, one run each) it took the third iron line, which had no taker, filled 100 a furnace, and oil came at 139.0 against 137.9 min without it. The bot fuels them: no coal belt reaches them from that save. No 24-furnace block (R62), no steel furnaces (R69).
5. **Oil and fluids.** Since 2026-12-11 stage R85 (after `oil-gathering`, in its section) puts one pumpjack on the nearest well and wires it: on seed 4 the well is 280 tiles out, built at 127.0 min, powered and `oil-processing` researched at 130.5 (one run from the minute-75 save, not from the start; a scenario ends at the milestone, so it takes a run played on past it). Nearest wells on seeds 1 / 42 / 950356627: 279 / 199 / 222 tiles, not run. The pole line waits behind refuelling for 3.5 min. Since the same day `Refinery` (R87) and `PlasticPlant` (R90, after research stage R76 of `plastics`) are the speedrun's columns, 3 refineries of its 10 (user, 2026-12-11: more are not needed at first; the 10 stood mostly without crude) and 4 plants (layouts: `.claude/runs/replay-blocks.txt`), and a coal column of R90 feeds the plants by belt through the iron line's coal head, 92 tiles (coal belts outside the plan reach 100; at 150 one also ran to the boilers and the bot got stuck there). From the minute-120 save, one run: refineries at 162 min, plants and coal at 182, 400 plastic by 188; 8-9 of 10 refineries stand without crude on one pumpjack. Stage `R85-more` builds the other 15 (as many as find a well), each piped into the nearest line of the tank, turned to where its pipe leaves (rule `connect_pipes`). Seed 4 has one well 150 tiles from the port, then fields of 5, 5 and 6 at 275, 440 and 600 tiles, under biter nests or beside them: from the minute-120 save (one run to 230 min) 5 pumpjacks stood, 2 piped, 5600 plastic made. Far lines break on a small biter standing where a piece is due (the mod has no way to remove one); keeping lines 2 tiles off biters lost the second well's line instead (tried, dropped). Since 2026-12-11 a broken line is taken up 2 min later from where the fluid gets to, round that tile, 5 plans at most, and a pole pair that would not join is tried again, 5 times: the same save then has 3 of 4 standing pumpjacks piped (2 before; one far line still not, cause not looked into). No pole line broke in those runs, so the power half is seen in unit tests only. A plant block takes only a belt end that has coal. Blocks with a fluid keep two free tiles from others' pipes (one tile is the joint of both). With 3 refineries (same save, one run to 195 min): the column stands at 145 instead of 162, the plants at 165 instead of 182, 3300 plastic by 194; the 4 plants stand mostly short of gas. Left: that line, sulfur, advanced circuits, engines, blue science. Since the same day the tank `OilPort` stands at the base and rule `connect_pipes` lays a mostly underground pipe to it (from a minute-120 save, one run: 40 pieces, laid from 128.8 min). With the order done every rule ran every tick (28 ms, a live game at about 35 UPS), and a stage waiting for research cost 125 ms every half second. **Fixed 2026-12-11** (rest in that branch, research asked every 5 s): the same save gives 51 → 2.5 s of wall time per 30 game seconds after the order is done. Left: an upkeep pass costs 27 ms, twice a second.
6. **The bot's means.** No goal-level task "raise production of an item to a rate"; `orders.lua` is hand-written and should be generated from the plan; a stage's shortfall other than ore running out is not repaired.

Open questions: whether hand-crafting should fail the gate; defence outside `-Peaceful`; finding oil.

## Terms and target design

| Term | Meaning |
|---|---|
| **Milestone** | one technology that has to be researched. Reached or not, never summed or averaged; its time is only shown, nothing decides by it. A check, not a task |
| **Stage** | a step of the route: what stands before, an action (build, hand work, research), what stands after. `R01`..`R174`; the user refers to stages by number |
| **Build order** | the one sequence that leads through the milestones (`blueprints/orders.lua`) |
| **Task** / **Rule** | a unit of work the goal machine executes / how the bot behaves meanwhile |
| **Blueprint** / **Block** | a small fixed layout of buildings / the solver's unit: machine counts and rates |
| **Scenario** | what a run is judged by: a goal, a time limit, the map seed |

The code's "stage" (`blueprints/stages.lua`, `StageCheck.STAGES`) is the group of stages leading to one milestone, not a stage of the route.

Build towards (user, 2026-12-01):
- The **goal machine** works through goal-level tasks: raise production of an item to a rate, build a block of buildings, start a research, connect blocks into a network.
- **Stages** are tasks, done when the result stands; a milestone closes a run of them. **Milestones** are a list the player sees, as a speedrun's splits.
- The **build order** is one sequence with no base upkeep in it; the speedrun plan it follows is chosen by an argument.
- **Rules** decide behaviour (what to carry where, how often to refuel, what is worth hand-crafting); each knows when it switches on and what it hands over to.
- A **scenario** has one goal (a milestone, the rocket, endless development) and a time limit. One seed first.

**The gate** (`tests/unit/stages_test.lua`): a milestone gets a build order only once nothing is missing for it, and the order has the buildings of `need` but for its `short` keys.

## Ratios (2.1)

Full work, no bonus.

| Ratio | Value |
|---|---|
| electric drills (0.5/s) to a lane of yellow belt (7.5/s) | 15 |
| stone furnaces (0.3125/s) to a lane | 24 |
| stone furnaces an electric / burner drill keeps busy | 1.6 / 0.8 |
| burner drills / furnaces a burner coal drill fuels | 6.7 / 11.1 |
| steam engines to a boiler; boilers to a pump (2.x) | 2; 200 (a lane of coal feeds 16) |
| electric coal drills to a boiler; electric drills to an engine | 0.9; 10 |
| cable to circuit machines; gear to red; green to red | 1.5; 0.1; 1.2 |

A research takes units / (red machines × 0.1/s) or units × unit time / labs, whichever is longer.

## Tried and dropped

Measurements and code of before the cleanup: `git show refs/backup/pre-cleanup-2026-12-08:CLAUDE.md`.

- Green stations before the coal columns and copper of R48-R49 (they stood at 80 against 95 min): oil 131.4 against 124.1 with the queue, 131.8 against 124.6 without (seed 4, from the start, 2026-12-11); the green machines worked 55 % of the time, and R48-R49 built slower.
- Hand-crafted red packs as a background stage: slower (the craft queue is first in, first out).
- R23 ahead of R22: steel 8-15 min later.
- A central mall block (gears, belts, pipes, circuits, inserters): starved of plates, logistic 59.9 against 55.1 min.
- Burners at the far edge of their patch: the opening ran short of coal, milestones 5 min late.
- Placing in lines (`build_in_lines`): replaced by the plan of the base, though steel was 5-10 min sooner with it on seeds 4 and 42.
- Power rows with the coal belt on the landing's side and a free lane (user's idea, `tools/CLAUDE.md`): in the planner the belt to the boilers is no shorter (123 / 120 / 143 / 190 → 132 / 105 / 152 / 190 tiles, seeds 1 / 4 / 42 / 950356627) and the walk 1-7 % longer; one game of seed 4 gave logistic 57.6 min against 39.1 (a stuck bot moved the copper furnaces and left them without lines; since 2026-12-11 what is missing is placed again on its tile, and the same run gives 39.9).
- Not dropped, not decided: `replace_burners` is on although `predict.js` says it costs time (logistic 7-23 min later on seed 1).

## How the code works

Read the folder's doc before changing code there.

| Doc | What is in it |
|---|---|
| `blueprints/CLAUDE.md` | build order fields, blueprints, generated files |
| `controllers/CLAUDE.md` | goal machine, tasks, rules, getting items, Factorio Lua traps |
| `util/CLAUDE.md` | the plan of the base, belt routing, orientation |
| `tests/CLAUDE.md` | every run switch, logs, maps, CI, the test library |
| `tools/CLAUDE.md` | prediction, run records, the offline planner, API reference |

Unit tests (a few seconds), then a scenario on one seed:

```powershell
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Unit
```

```powershell
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Peaceful -Seed 4
```

Replies to the user are in Russian; code, commit messages, these docs and `STAGES.md` in English.
