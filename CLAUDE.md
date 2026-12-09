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
| `automation` (8.4) | R01–R12 | 10 | burner drills 16 Fe, 8 Cu, 24 coal, 4 stone; 24 furnaces; steam, 1 lab | 12.8 min |
| `electric-mining-drill` (10.4) | R13–R21 | 25 | gear, cable, pipe, 3 red machines; 3 labs; 3.6 MW | 17.0 min |
| `steel-processing` (18.8) | R22–R40 | 120 | electric drills in half lanes, furnace lines, circuits, inserters; 7.2 MW | 35.9 min |
| `logistic-science-pack` (27.1) | R41–R50 | 75 | far more drills and furnaces; 25 MW | 68.1 min; order has 14 of 25 MW |
| `oil-gathering` (44.5) | R51–R75 | 745 / 685 | steel furnaces, stone, 13 red + 12 green machines, 35 labs, 61 MW | not run; one stage of the mod's own: red 4/13, green 3/12, labs 12/35, 15/61 MW |
| `chemical-science-pack` (55.4) | R76–R96 | 955 / 955 | pumpjacks, refineries, plastic, sulfur, advanced circuits, engines, blue science | no order; lacks mining oil (the trigger of `oil-processing`) |
| `processing-unit` (80.5) | R97–R135 | 1900 / 1900 / 1100 / 100 military | batteries, lubricant, robots, copper at scale; 43 labs, 97 MW | no order; lacks steel, engines, plastic, sulfur, water, petroleum |
| `utility-science-pack` (85.0) | R136–R143 | 525 / 525 / 450 | processing units, low density structure; 108 MW | the same |
| `rocket-fuel` (90.3) | R144–R151 | 450 / 450 / 300 | iron and steel at scale; 156 MW | the same |
| `rocket-silo` (114.3) | R152–R170 | 2595 / 2595 / 1825 / 1675 production, 1000 utility | production and utility science, beacons; 69 labs | the same, plus processing units, batteries, concrete, rocket fuel, heavy and light oil |
| rocket launch (118.5) | R171–R174 | – | the silo, 100 rocket parts | nothing builds towards it |

Bot minutes are seed 4 (the first three after the cleanup of 2026-12-08). Other seeds (1 / 42 / 950356627): automation 17.2 / 16.2 / 17.0 and drills 21.4 / 20.4 / 21.4 (2026-12-06), steel 37.5 / 38.7 / 42.1 (2026-12-08).

Minutes of hand-crafting the stage check counts for each leg, by what has to be automated: to oil 11, chemical 16, processing units 463, utility 178, rocket fuel 120, silo 3381.

## What stands between the bot and the rocket

In the order it bites:

1. **The lag grows milestone by milestone:** +4, +7, +17, +41 min on seed 4. In that game research waits on red packs: the red machines were busy 33 % of the time up to steel and 14 % up to logistic, mostly without copper while the bot carried it. Copper reaches them only by hand, at most 2.5 min of work a visit, and the feeding rule is asked between blueprints, not during one. The labs also had no research queued 19 % of the steel leg and 14 % of the logistic one (2026-12-08, one game). Making more plates is not the fix: a recorded game spends 17 % of the iron and 9 % of the copper it could make.
2. **Power.** The order has 15 of the 61 MW at oil, no rule watches it, and boilers are fed by hand (more than half of the refuel stops in the planner's count of 2026-12-06). In the same game the far part of the base stayed a network of its own (34 of 101 electric drills): `wire_poles` gives a pair of networks up for good once they are too far apart, and the stage log counts engines whatever their network.
3. **Green science at scale.** No blueprint makes inserters or circuits; `take_automated` takes what our machines hold and the rest is hand-crafted. Labs 12 of 35.
4. **Steel.** No steel furnace blueprint (R51, R62, R69).
5. **Oil and fluids.** Finding oil, pumpjacks, refineries, chemical plants, pipes: none of it.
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
| steam engines to a boiler; boilers to a pump | 2; 20 |
| electric coal drills to a boiler; electric drills to an engine | 0.9; 10 |
| cable to circuit machines; gear to red; green to red | 1.5; 0.1; 1.2 |

A research takes units / (red machines × 0.1/s) or units × unit time / labs, whichever is longer.

## Tried and dropped

Measurements and code of before the cleanup: `git show refs/backup/pre-cleanup-2026-12-08:CLAUDE.md`.

- Hand-crafted red packs as a background stage: slower (the craft queue is first in, first out).
- R23 ahead of R22: steel 8-15 min later.
- A central mall block (gears, belts, pipes, circuits, inserters): starved of plates, logistic 59.9 against 55.1 min.
- Burners at the far edge of their patch: the opening ran short of coal, milestones 5 min late.
- Placing in lines (`build_in_lines`): replaced by the plan of the base, though steel was 5-10 min sooner with it on seeds 4 and 42.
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
