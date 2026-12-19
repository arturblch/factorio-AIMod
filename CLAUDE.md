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
7. **Work inside a slot (user, 2026-12-15).** Items 1-6 are the slots. A question belongs to the slot whose decision it changes: answer inside it, take from the slots before it only what it needs, hand on what the next one needs, and do not go to a lower level than the slot asks. If no slot fits, say `нет слота` and offer 2-3 candidate skeletons instead of inventing one.
   - **A choice** (architecture, algorithm, order) opens with `Решаем: <the choice>. Критерии: <3-5>`. A factor is a criterion only if changing it would change the choice; measurements, mechanics and examples that would not are side facts and go to a closing `Отложено` block, one line each, undeveloped.
   - **A question too broad for one pass, or with no answer yet,** adds `Покрытие: N из M`, each sub-question marked [есть] / [частично] / [неизвестно] / [пока нет ответа]. List an unknown only if some plausible value of it would change the verdict: at most 3, one level deep, each with the cheapest way to settle it or a stated assumption and what would reverse it; the rest in one line. A verdict on the whole question only if no listed unknown is open, else `Вывод: не определён, решает: …`. Say that the split into sub-questions is the assistant's own.
   - **An unclear question:** if it reads two ways, or a missing datum would change the answer, ask one question with options before working. A step the slot does not need is a branch: name it and ask first.
8. **Keep the context lean (user, 2026-12-15; on the 29 chats of this repo tool output was 61 % of what a chat carries, the user's own text 0.1 %).** Logs and big files by Grep or a slice, not whole; wide digging by a subagent that returns only the conclusion; a settled choice is written down and the next question goes to a fresh session (`.claude/skills/chat-and-docs-layout/SKILL.md`, section 2).
9. **No improvement of the base plan that was not asked for (user, 2026-12-18).** Change only the rule of the plan the user named; a better idea met on the way is one line in the reply, not code. The bans and the limits: top of `util/CLAUDE.md`; where the plan is meant to go (a direction, not a task): `docs/placement-requirements.md`.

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
| `oil-gathering` (44.5) | R51–R75 | 745 / 685 | steel furnaces, stone, 13 red + 12 green machines, 35 labs, 61 MW | 105.7 min (2026-12-16, coal on belts from R39; 121.7-124.1 before); the order has 5 of 12 green, 11 of 13 red machines, 31 of 35 labs |
| `chemical-science-pack` (55.4) | R76–R96 | 955 / 955 | pumpjacks, refineries, plastic, sulfur, advanced circuits, engines, blue science | R85, R87, R90: 5 pumpjacks (3 piped), 3 refineries, 4 plastic plants (from the minute-120 save of seed 4); no sulfur, red circuits, engines or blue science |
| `processing-unit` (80.5) | R97–R135 | 1900 / 1900 / 1100 / 100 military | batteries, lubricant, robots, copper at scale; 43 labs, 97 MW | no order; lacks engines, plastic, sulfur, water, petroleum |
| `utility-science-pack` (85.0) | R136–R143 | 525 / 525 / 450 | processing units, low density structure; 108 MW | the same |
| `rocket-fuel` (90.3) | R144–R151 | 450 / 450 / 300 | iron and steel at scale; 156 MW | the same |
| `rocket-silo` (114.3) | R152–R170 | 2595 / 2595 / 1825 / 1675 production, 1000 utility | production and utility science, beacons; 69 labs | the same, plus processing units, batteries, concrete, rocket fuel, heavy and light oil |
| rocket launch (118.5) | R171–R174 | – | the silo, 100 rocket parts | nothing builds towards it |

Bot minutes are seed 4, one game from the start (2026-12-11, with `queue_research`; steel there too). Other seeds (1 / 42 / 950356627), older orders: automation 17.2 / 16.2 / 17.0 and drills 21.4 / 20.4 / 21.4 (2026-12-06), steel 37.5 / 38.7 / 42.1 (2026-12-08). With the power line (below) seed 4 is steel 36.0, logistic 53.9, one game; oil not run. With the furnace wall and the stacked copies (2026-12-15, `util/CLAUDE.md`) seed 4 is automation 14.1, drills 18.3, steel 31.8, logistic 40.3, oil 147.1, one game: R44 took 26 min, as the bot had nowhere to stand between two drill pairs; since 2026-12-16 it builds them from their ends: oil 139.5, R44 still 22 min, as the middle of the pair was out of reach; with that corrected 137.7 and no more sticking. Where those 137.7 min went: walking about 100, of it 44 for fuel and coal and 39 for building. With the code of 2026-12-19 (one game each, `.claude/runs/burners-out*.txt`) seed 4 is automation 15.2, drills 19.4, steel 48.7, logistic 53.5, oil 105.5, seed 950356627 oil 107.0; the day before seed 4 did not reach oil and 950356627 took 116.9 (the drill pair of R44 lost its spot, `controllers/CLAUDE.md`).


Minutes of hand-crafting the stage check counts for each leg, by what has to be automated: to oil 11, chemical 16, processing units 463, utility 178, rocket fuel 120, silo 3381.

## What stands between the bot and the rocket

In the order it bites:

1. **The lag grows milestone by milestone:** +5, +7, +16, +12, +80 min on seed 4. Up to logistic the labs wait on packs 68-70 % and have no research queued 14-26 % (`held`); red machines lacked copper 39-57 % of the time where they were still fed by hand. Making more plates is not the fix. **Since 2026-12-09** the order builds three `RedScienceLine` units after R27 (iron and copper by belt, each with its own lab): logistic 68.1 → 50.0, steel 35.9 → 34.9 (seed 4, one game each). What holds the leg now (`held`): labs wait on packs 67 % though the red machines stand with full output 49 %: packs reach only each unit's own lab, the others get them by hand; no research is queued 29 %. Details: `.claude/runs/root-claude-findings-2026-12-15.md` §1. **Found 2026-12-19** (seed 4, one game, `.claude/runs/copper-column-seed4-2026-12-19*`, not fixed): the hand-fed red machines get copper only while a research stage runs and after its upkeep — a build stage passes no research (`stage_task.lua`, `self.research or {}`); steel was queued at 34.2 min, its copper went in at 43, with the bot holding 150-200 plates and at least 13 times within 10 tiles of a red machine.
2. **Power.** At oil the order has 15 of the 61 MW, no rule watches power, and boilers are fed by hand. **Since 2026-12-10** the power rows are one line of up to 16 boilers leading away from the base, coal by belt from the R48 coal columns (a bus with splitter branches since 2026-12-11, `util/CLAUDE.md`); the furnace blocks take coal on their head row. Seed 4: steel 36.0 against 34.6, logistic 53.9 against 52.0, one game each. One power row without a place used to stop the copper (stall at 119.5 min); water not found near the character is now looked for round the start (to 600 tiles), seen in unit tests only. Details: `.claude/runs/root-claude-findings-2026-12-15.md` §2.
   **Since 2026-12-16** coal goes on belts from R39, not R48 (minute 44, not 76): the burner coal drills are taken down there, two `CoalBeltColumn` stand on their ground (before, the columns of R39 stood 240 tiles off on seed 4), a power row holds up to 24 boilers, R44 and R49 build one drill pair each (the second went 170 tiles off and fed nothing), `PreGreenScience` passes copper on. Planner, seeds 1 / 4 / 42 / 950356627: walk 5092 / 3565 / 5753 / 6053 → 4317 / 2858 / 4750 / 4762. The game (seed 4, one run, `.claude/runs/coal1-oil-seed4.txt`): automation 14.1, drills 18.3, steel 31.9, logistic 40.4, oil **105.7** against 137.7 with the same code before; R44 3.4 min against 20.7, the stations stand at 78.6 against 106.3, walks for fuel and coal 28 min against 44. What holds oil now: from minute 80 everything stands and the labs wait on green packs (five machines, 82 % at work, short of inserters 18 %). Other seeds not run.
3. **Green science at scale.** With three pack stations the oil leg took 86-87 min against 45.7 for its research alone. **Since 2026-12-10** the order builds five green machines and a second `PreGreenScience`; the router fix and `queue_research` (everything the labs can take is queued, whatever the bot builds) of 2026-12-11 gave logistic 50.5 → 39.1 and oil 124.6 → 124.1 (from the start, one run each). What holds the oil leg now: building R42-R49 and the stations (39 to 95 min), then green research (27 min on 5 machines); labs wait on packs 72 %. The `plates ... SHORT` lines are an upper bound, not proof that iron is short: they count machine capacity, not the one input inserter (about 0.9 plates/s off a belt). Details: `.claude/runs/root-claude-findings-2026-12-15.md` §3.
4. **Steel.** Since 2026-12-18 (user) the stage R51 builds `SteelDrills` (four electric drills on iron ore) and `SteelSmelter` (`tools/make-steel-smelter.js`, ordinary stone furnaces and inserters): six iron furnaces put their plates on a belt, six steel furnaces take them off it (the speedrun's steel column does the same: plates on the belt between, steel on a belt of its own), 0.375 steel/s, 12 x 17 tiles, a slot of the furnace wall. The steel goes down a belt of its own to a chest at its end, for the bot. Coal comes in on one belt that a splitter inside the blueprint makes two: one for the ore belt (and on to the next block, `sends` coal), one by an inserter onto the east lane of the plate belt (plates ride the west lane), so the steel furnaces take plates and coal off one belt. The iron lines' plates all go to the science. On the planner's four maps it is placed; the verdict is as before (seed 42 fails on `RedScienceAtColumn`, not on this); seed 4 puts `SteelDrills` 150 tiles off, on the ore the three drill pairs left. In a real game (2026-12-18, `tools/run-headless.ps1 -Steel -Save .claude/saves/_autosave-min143.zip -Minutes 6`, `tests/steel_run.lua`: the blueprint put on free ground of the save's base, ore and coal put on its heads by the script): 0.367 steel/s of 0.375, all 6 iron and 6 steel furnaces working, no jam; the whole stage with drills and the bot's own build in a game is not yet run. Before: 2026-12-17 `SteelBay` on the second iron line's ground (`IronFurnaceLineBay`, `reserve`/`bay_of`, `tools/make-steel-line.js`; the mechanism and the string `furnace-line24-bay` are still there, no entry uses them), 2026-12-10 `SteelFurnaces` on a belt of their own (seed 4: that belt had no way, no steel reached the pumpjack). No 24-furnace block (R62), no steel furnaces (R69). Details: `.claude/runs/root-claude-findings-2026-12-15.md` §4.
5. **Oil and fluids** (all since 2026-12-11). R85 puts one pumpjack on the nearest well (seed 4: 280 tiles out, built at 127.0 min, `oil-processing` researched at 130.5; one run from the minute-75 save); `Refinery` R87 (3 of the speedrun's 10; user: more are not needed at first), `PlasticPlant` R90 (4 plants, coal by belt), `R85-more` (the other wells, piped by `connect_pipes`), the tank `OilPort` with a mostly underground pipe. From the minute-120 save with 3 refineries: refineries at 145 min, plants at 165, 3300 plastic by 194; the 4 plants stand mostly short of gas. Seed 4's other wells are 275-600 tiles out near biter nests; far lines break on biters, a broken line is re-planned after 2 min (3 of 4 standing pumpjacks piped). Left: the gas line, sulfur, advanced circuits, engines, blue science; an upkeep pass costs 27 ms twice a second. Details: `.claude/runs/root-claude-findings-2026-12-15.md` §5.
6. **The bot's means.** No goal-level task "raise production of an item to a rate"; `orders.lua` is hand-written and should be generated from the plan (a start stage that plans and prepares, the solver's part, contradictions: `docs/placement-requirements.md` §11); a stage's shortfall other than ore running out is not repaired.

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
