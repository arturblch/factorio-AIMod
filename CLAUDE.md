# CLAUDE.md

AIMod is a Factorio 2.1 mod (no Space Age) whose bot plays the game by itself.

**The goal: launch a rocket**, by automation, milestone by milestone. The milestones are a speedrun's; what is built for them is not (user, 2026-12-22).

**Priority (user, 2026-12-01, again 2026-12-25): first get to the rocket at all; speed comes after it.** Until a game from the start ends with a launch:
- What counts is how far the bot gets: milestones and checkpoints reached, none lost, no stall. **No minute accepts, rejects or picks a change;** a later milestone is no loss, a sooner one no gain. Minutes are written down, for later.
- Work goes to what the rocket cannot do without and nothing gives yet. What only takes long is left alone.
- Time counts in one way: a run cut off by its limit while the research still goes on. Then the limit is the question (to the user), not the change.
- Where a text below or in `docs/` weighs something by minutes, it is older or a record: this rule goes first.

**What a session is for (user, 2026-12-08):** the logic and strategy of getting there. This file holds what decides what to do next; how the code works is in the folder docs (last section).

## How to approach any task

**The base principle, ahead of every item below, for every task of the mod (user, 2026-12-21): the dependency order.** First sort what the task deals with (blocks, stages, flows) by what each takes from another: a producer before its consumers (topological), a consumer fed by direct insertion right after its producer. Everything else chooses only among orders that keep this one. **The build order keeps it since 2026-12-22** (user): `blueprints/orders.lua` is a topological sort `tools/make-order.js` makes from `blueprints/base.lua` and the blueprints. **The replay leads the stages no more (user, 2026-12-22):** `base.lua` holds the goals (packs a minute for each milestone), the kit (what gives each item) and the opening; which blocks, how many and where they go is worked back from the goals. A new block goes into the kit, a bigger base is a goal's rate (`docs/build-order.md`). The plan of the base keeps it only in part (`Plan:place`, `util/floorplan.lua`, lets a taker go ahead with any one of its senders placed); changing that is asked for separately (item 9).

**Rules beside it (user, 2026-12-23),** drawn from the two replays and the bot's base of seed 4 at minute 120 (`reports/Блоки реплея и причины расстановки.md`). They choose among the orders the dependency order allows. A rule here is a way to decide, not a task: a change to the plan still needs the user's word (item 9). `<b>` is a base dumped with `tools/dump-layout.ps1 -Flow 1200`.

| Rule | Grounds | Check: passes when | The bot |
|---|---|---|---|
| **1. The maker stands before its taker or goes up with it;** a direct insertion pair is built as one | the dependency order, seen in the replays: 91 / 94 % of 1897 / 1221 maker-taker pairs over belts, 91 / 100 % of the direct ones | `why-belts.js --base <b> --order` (needs a log): "позже" under 10 %; the order itself: `make-order.js --check` | the order passes; a game was not measured |
| **2. Read the lane before adding anything.** Lies full: the takers or the delivery are short. Thin: the makers. Runs full: the belt itself | the state of a lane says on which side of it the lack is | `why-belts.js --base <b> --items`: the item's lanes are in the state the fix is for | 59 % of lane length lies full, 30 % thin, none runs full: more belts or plates are not the fix |
| **3. One that works, then its copies.** The next copy waits until the first has given its product | every pasted blueprint of 15+ objects in both replays (25, 16) copies what already stood; that it had worked by then is assumed | `find-blocks.js --base <b>`: no block "без дела"; a new blueprint: the stand, `-Science` | fails: 24 furnaces with no ore (R44; the order builds it later since, not dumped again) |
| **4. A copy brings its own feed** (belts, poles, fuel) and meets the base at its ports only | Zaspar's furnace column: 34 links cut by its border when hand-laid, 4 as the blueprint, for one tile more of pitch | `explain-layout.js --base <b> ports <box>`: cut about 5 % of all links or less, but for blocks on a shared belt | passes, median 4 %: no work here |
| **5. Growth changes the connection, not the machines:** the tile of a later belt or pipe is left free, or under a chest | furnace column, refineries, labs: coal, water and packs were added with none of the 94 machines taken away | `explain-layout.js --base <b> history <box>` (needs a log): no machine in a "- " entry | not measured |
| **6. Belts get shorter by where blocks stand, not by routing** | past what stands in the way, long hauls are 2 / 1 % longer than the shortest | `why-belts.js --base <b>`: "лишних" 3 % or less | passes, 2 % (8 % over empty ground): no work on single routes |
| **7. Keep the ground for what comes after, before anything is built near it:** the open end of a row that will grow (labs first, power), and one empty quarter between the furnaces and the science for the circuits; no small pockets | next rows of a kind stand at the old one 30 of 42 / 31 of 43 times; the quarter (44 x 54 / 54 x 46 tiles), marked off by the far copper smelter built first (75 / 127), stood empty until minute 80 / 137, then filled to 86 / 78 %; pockets took 7 / 6 % of machines | `why-room.js --base <b> --grow` (looks 60 tiles far): a free strip as long as the growth still to come, at an end or a side of the row; in the plan: every kept cell has a spot and `planner/verdict.js` says no worse than without it | fails: the plan holds ground only for its order, which ends at blue science; what is free at minute 120 (60+ tiles by the labs, at the power row's end) is free by chance |

**All seven are checked at every change of the order, the kit or a blueprint (user, 2026-12-23),** before the change goes into `base.lua`, and against the same check made before it; a rule that got worse on any map keeps the change out unless the user says otherwise. (On 2026-12-23 two red circuit lines went in for three with rule 7 not looked at, and it had got worse on two maps; the user kept the two lines all the same. To be looked at again when the order comes to hold ground for the labs of `rocket-silo`.)

- **Without a game, every time:** 1: `make-order.js --check` and `--selftest`; 3: the blueprint gives its product on the stand (`-Science -Phase`); 6 in part: belts and walk in the plan; 7: `node tools/planner/keep-room.js` (all four maps, about a minute), and `verdict.js`.
- **On a base the bot has built with the change** (1 by machines, 2, 3 "без дела", 4, 5, 6): the commands of the table, 1 and 5 with the log of a `-Record` game. They need a save, and only a game in a window writes one: ask the user first. For 2 the lanes are read before the change too: they say whether it is needed at all.
- **The report names all seven,** each with passes / worse / not checked and why. What was not checked is said, never left out or counted as passed.

So of the seven the bot is known to fail 3 and 7. The two players share their schemes (steel 93-94 %, red circuits 97 % the same), so their agreement is one witness, not two; and none of the rules has been tried in a game of the bot. Lane states are of the save's moment. How belts and undergrounds are laid is no strategy: `tools/CLAUDE.md`.

**Rule 7 in the planner (2026-12-23, `planner/keep-room.js`, seeds 1 / 4 / 42 / 950356627, nothing in the mod changed, no game):** 13 more `LabColumn` kept (to the 80 labs `rocket-silo` asks for) have a spot on all four, belts -2 to +1 %; three more `SteamPowerRow4` too, but one of them gets no coal belt; one more iron pair on all but seed 4; a free 44 x 54 quarter is there on all four after the plan is made. With two red circuit lines for three (the same day, `.claude/runs/rules-check-2026-12-23/keep-room.txt`) the plan with the 13 `LabColumn` kept no longer stands on 950356627 (three belts have no way), nor the one with an iron pair on seed 1; with `SteamPowerRow8` three more power rows do fit on 1 and 950356627. `reserve` (`orders.lua`) keeps ground for a named blueprint only, not for an empty rectangle.

1. Which milestone does it move, and what blocks the first one not reached yet? Say it before writing code.
2. Follow the supply chain of that stage: what it consumes, what makes it, on what power, from which ore.
3. Automate what is consumed in bulk; hand work is only for what a machine is not worth.
4. Order: what must stand first; research runs while building goes on, once the labs hold its packs.
5. Layout and bot mechanics are means: go into them when they block a milestone.
6. Judge by milestones reached or not, never by their minute (Priority, above) nor by plates a minute. Before running say which milestone or checkpoint the run will reach and what would refute it (`tools/predict.js` foretells minutes only: for after the rocket).
7. **Work inside a slot (user, 2026-12-15).** Items 1-6 are the slots. A question belongs to the slot whose decision it changes: answer inside it, take from the slots before it only what it needs, hand on what the next one needs, and do not go to a lower level than the slot asks. If no slot fits, say `нет слота` and offer 2-3 candidate skeletons instead of inventing one.
   - **A choice** (architecture, algorithm, order) opens with `Решаем: <the choice>. Критерии: <3-5>`. A factor is a criterion only if changing it would change the choice; measurements, mechanics and examples that would not are side facts and go to a closing `Отложено` block, one line each, undeveloped.
   - **A question too broad for one pass, or with no answer yet,** adds `Покрытие: N из M`, each sub-question marked [есть] / [частично] / [неизвестно] / [пока нет ответа]. List an unknown only if some plausible value of it would change the verdict: at most 3, one level deep, each with the cheapest way to settle it or a stated assumption and what would reverse it; the rest in one line. A verdict on the whole question only if no listed unknown is open, else `Вывод: не определён, решает: …`. Say that the split into sub-questions is the assistant's own.
   - **An unclear question:** if it reads two ways, or a missing datum would change the answer, ask one question with options before working. A step the slot does not need is a branch: name it and ask first.
8. **Keep the context lean (user, 2026-12-15; on the 29 chats of this repo tool output was 61 % of what a chat carries, the user's own text 0.1 %).** Logs and big files by Grep or a slice, not whole; wide digging by a subagent that returns only the conclusion; a settled choice is written down and the next question goes to a fresh session (`.claude/skills/chat-and-docs-layout/SKILL.md`, section 2).
9. **No improvement of the base plan that was not asked for (user, 2026-12-18).** Change only the rule of the plan the user named; a better idea met on the way is one line in the reply, not code. The bans and the limits: top of `util/CLAUDE.md`; where the plan is meant to go (a direction, not a task): `docs/placement-requirements.md`.

## The method: find what holds the next milestone, fix that, run again

**The order of judging a run (user, 2026-12-25; in full: `docs/rocket-loop.md`, "How a run is judged"):** how far the game got decides (milestones and checkpoints reached, none lost, no stall), not the minutes; then the graph of the base says why (`read-base.js --base`, `--compare <before>,<after>`: two snapshots of the same minute, 20 min after the changed block was through, `tools/snapshot.ps1`); then the log and `held` confirm it (`read-run.js`: the bot's faults, which no snapshot shows). Where graph and log differ, the difference is explained before anything is fixed. A drawing only when the user asks.

Every scenario run prints `held` lines (`tests/held.lua`) for each leg between milestones: how long its research alone would take, what the labs were at, and for each science pack what its machines lacked. Take the first milestone **not reached** and what holds it; a leg that ends is not worked on, however long it took:

| The report says | The fix |
|---|---|
| labs: `no_research_in_progress` | the order: research queued sooner |
| a pack: no machine makes it | a blueprint and its stage |
| lacks X, the bot had it | delivery: a belt instead of hands |
| lacks X, the bot had none | production of X: its machines, then ore |
| machines and labs working, only slowly | nothing: it gets there. More machines or labs come after the rocket, or when the run would hit its limit |
| `no_power`, `low_power` | power |

It reaches as far as the build order does (oil); past that the stage check in `unit.log` says what is missing. It measures research only: building time before a research can start is not broken down.

## The route and where the bot stands

The milestones are those of Zaspar's 1:59 speedrun (`blueprints/milestones.lua`; its stages, for reference, in `STAGES.md`, `R01`..`R174`). The bot's stages after the opening are its own since 2026-12-22 (`steel-1`, `crude-1`, `blue`; which old number is which: `docs/build-order.md`).

| Milestone (replay minute) | Stages | Research packs (red / green / blue / other) | The replay builds | The bot |
|---|---|---|---|---|
| `automation` (8.4) | R01–R12 | 10 | burner drills 16 Fe, 8 Cu, 24 coal, 4 stone; 24 furnaces; steam, 1 lab | 13.3 min |
| `electric-mining-drill` (10.4) | R13–R21 | 25 | gear, cable, pipe, 3 red machines; 3 labs; 3.6 MW | 17.4 min |
| `steel-processing` (18.8) | R22–R40 | 120 | electric drills in half lanes, furnace lines, circuits, inserters; 7.2 MW | 34.6 min |
| `logistic-science-pack` (27.1) | R41–R50 | 75 | far more drills and furnaces; 25 MW | 39.1 min; order has 14 of 25 MW |
| `oil-gathering` (44.5) | R51–R75 | 745 / 685 | steel furnaces, stone, 13 red + 12 green machines, 35 labs, 61 MW | 105.7 min (2026-12-16, coal on belts from R39; 121.7-124.1 before); the order has 5 of 12 green, 11 of 13 red machines, 31 of 35 labs |
| `chemical-science-pack` (55.4) | R76–R96 | 955 / 955 | pumpjacks, refineries, plastic, sulfur, advanced circuits, engines, blue science | R85, R87, R90: 5 pumpjacks (3 piped), 3 refineries, 4 plastic plants (from the minute-120 save of seed 4); no sulfur, red circuits, engines or blue science |
| `processing-unit` (80.5) | R97–R135 | 1900 / 1900 / 1100 / 100 military | batteries, lubricant, robots, copper at scale; 43 labs, 97 MW | 139.3 min (2026-12-22, seed 4, one game); 300 of each colour, blue at 7.5 a minute |
| `utility-science-pack` (85.0) | R136–R143 | 525 / 525 / 450 | processing units, low density structure; 108 MW | reached, 185.4 min (2026-12-23, seed 4, one game; ours: 875 / 875 / 650) |
| `rocket-fuel` (90.3) | R144–R151 | 450 / 450 / 300 | iron and steel at scale; 156 MW | reached, 210.1 min, the same game (350 / 350 / 300): **the last one so far** |
| `rocket-silo` (114.3) | R152–R170 | 2595 / 2595 / 1825 / 1675 production, 1000 utility | production and utility science, beacons; 69 labs | **not reached: nothing makes production or utility packs**; blueprints for all of it since 2026-12-23, on the stand only (`docs/blueprint-requirements.md`) |
| rocket launch (118.5) | R171–R174 | – | the silo, 100 rocket parts | nothing builds towards it |

**The minutes from here to "What stands between the bot and the rocket" are a record, not a list of work** (Priority, above). Bot minutes are seed 4, one game from the start (2026-12-11, with `queue_research`; steel there too). Other seeds (1 / 42 / 950356627), older orders: automation 17.2 / 16.2 / 17.0 and drills 21.4 / 20.4 / 21.4 (2026-12-06), steel 37.5 / 38.7 / 42.1 (2026-12-08). With the power line (below) seed 4 is steel 36.0, logistic 53.9, one game; oil not run. With the furnace wall and the stacked copies (2026-12-15, `util/CLAUDE.md`) seed 4 is automation 14.1, drills 18.3, steel 31.8, logistic 40.3, oil 147.1, one game: R44 took 26 min, as the bot had nowhere to stand between two drill pairs; since 2026-12-16 it builds them from their ends: oil 139.5, R44 still 22 min, as the middle of the pair was out of reach; with that corrected 137.7 and no more sticking. Where those 137.7 min went: walking about 100, of it 44 for fuel and coal and 39 for building. With the code of 2026-12-19 (one game each, `.claude/runs/burners-out*.txt`) seed 4 is automation 15.2, drills 19.4, steel 48.7, logistic 53.5, oil 105.5, seed 950356627 oil 107.0; the day before seed 4 did not reach oil and 950356627 took 116.9 (the drill pair of R44 lost its spot, `controllers/CLAUDE.md`).

**The order of 2026-12-22 in a game** (seed 4, one game, scenario `rocket`): automation 14.8, drills 22.0, steel 32.8, logistic 46.2, oil **81.0**, chemical **102.0** (from the minute-90 save, with the queue in the order of the phases; 117.2 without) against 15.2 / 21.5 / 38.9 / 44.9 / 93.9 / 124.2 of the order before (2026-12-20); every minute above is of older orders, other seeds not run. Saves: `.claude/saves/2026-12-22` (minutes 35, 60, 90, 105, 120; of the order before the next change). **With R44 and R49 after the green science** (user, the same day; the red column hands its copper on to the inserter block; seed 4, one game, `.claude/runs/late-pairs-2026-12-22/`): steel 33.9, logistic 47.2, oil **66.0**, chemical 101.9: R44, R49 and R51 now stand before the pumpjack (R85 through at 90.1 as before), so chemical gained nothing. All of R89-R95 stand by 186.6 and no blue pack is made: engines lack steel 100 % of the time with the bot holding it, red circuits plastic, sulfur gas; stalled at 235. It needs fewer packs than the replay's (red / green, to oil 290 / 290 of 745 / 685, chemical 625 / 625 of 955 / 955): what nothing of ours needs is `spare` and goes last in the queue. In the planner (lines south) seed 1 stands as before; seed 4 no longer does (the drill pair of R44 has no spot); 42 and 950356627 fail as before (`docs/build-order.md`).

**What holds now: the two sciences nothing makes** (`docs/rocket-state.md`). Before that, 2026-12-23, it was blue packs. With the order worked back from the goals seed 4 is oil 60.4, chemical 80.3, first blue pack 99, processing-unit 139.3 (one game each, 2026-12-22). The blue blocks give what they are sized for (7.5 a minute, measured); `utility-science-pack` and `rocket-fuel` ask for 950 blue packs more and nothing else new, but had no rate, so the bot built nothing after minute 96. They have 16 now: a third circuit and engine line, a second blue block, a second well, sixteen labs fed with blue instead of eight. Planner: the verdict of all four maps as before. Predicted, not played: utility 226 → 180-197, rocket fuel 266 → 203-220. Why not more: at 22.5 seed 1 has no way for iron to the third engine line (`docs/build-order.md`). **Power by the rate since the same day (user):** the order keeps 10.8 MW, not 21.6: engines for twice what a goal's rate draws (5.1 MW at most; games drew 2.3-6.7), so `power-1` to `power-3` are gone, and `LabRow` (R18) with them; they took 8 min of the last game. Planner: the verdicts as before, walk 10-16 % shorter. One game (seed 4): power is enough up to chemical (the blue block not tried), but oil 67.7 and chemical 85.7 against 60.4 and 80.3: with `power-1` gone `steel-1` goes ahead of the inserter block while `fast-inserter` is researched, and green science stands 6 min later. With the bigger power row (`SteamPowerRow8`) and two red circuit lines (the same day, seed 4, one game, `.claude/runs/rules-check-2026-12-23/`) the inserter block goes first again and `steel-1` after `labs` by itself: logistic 42.7, oil **58.9**, chemical **84.8**. After that nothing goes on without production and utility science. **Production science has its blueprints since 2026-12-23** (`ProductionScienceLine`, `ModuleLine`, `StoneDrills`, `BrickSmelter`: on the stand from stone ore to 11-12 packs a minute, warm-up counted; not in the order): before the bot can build it, steel has to come by belt, about five times as much, and six more `AdvCircuitLine` (`docs/production-science.md`). **So have utility science and all that the silo takes** (the same day, on the stand only; a launch by script works): what the bot lacks to build them is fluids (two in, three out), a second copy beside pipes, and steel, plastic and green circuits on belts (`docs/blueprint-requirements.md`, the review by the replay's blocks). `AdvCircuitLine` makes twice as much on its tiles, so the order has two, not three.

Minutes of hand-crafting the stage check counts for each leg, by what has to be automated: to oil 11, chemical 16, processing units 463, utility 178, rocket fuel 120, silo 3381.

## What stands between the bot and the rocket

**What the rocket cannot do without and nothing gives yet** (2026-12-25; the work, in this order):

1. **Production packs** (1600 for `rocket-silo`): red circuits and steel on belts for them, modules, then `ProductionScienceLine` in the order. The blueprints work on the stand.
2. **Utility packs** (1000): blocks with several fluids, a second copy beside pipes; the blueprints work on the stand.
3. **The silo, 100 rocket parts and the launch:** nothing builds towards it.

The other maps come after a launch on seed 4.

**Older findings.** Seed 4 gets past all of them to `rocket-fuel`: one is work again only when it stops one of the three above. What costs time and nothing else (1, 2, 3) waits until after the rocket.

1. **The lag grows milestone by milestone:** +5, +7, +16, +12, +80 min on seed 4. Up to logistic the labs wait on packs 68-70 % and have no research queued 14-26 % (`held`); red machines lacked copper 39-57 % of the time where they were still fed by hand. Making more plates is not the fix. **Since 2026-12-09** the order builds three `RedScienceLine` units after R27 (iron and copper by belt, each with its own lab): logistic 68.1 → 50.0, steel 35.9 → 34.9 (seed 4, one game each). What holds the leg now (`held`): labs wait on packs 67 % though the red machines stand with full output 49 %: packs reach only each unit's own lab, the others get them by hand; no research is queued 29 %. Details: `.claude/runs/root-claude-findings-2026-12-15.md` §1. **Found 2026-12-19** (seed 4, one game, `.claude/runs/copper-column-seed4-2026-12-19*`, not fixed): the hand-fed red machines get copper only while a research stage runs and after its upkeep — a build stage passes no research (`stage_task.lua`, `self.research or {}`); steel was queued at 34.2 min, its copper went in at 43, with the bot holding 150-200 plates and at least 13 times within 10 tiles of a red machine.
2. **Power.** At oil the order has 10.8 of the 61 MW (by the rate, above), no rule watches power, and boilers are fed by hand. **Since 2026-12-23** a row has two engines a boiler (`SteamPowerRow8`, one in R32 for the two rows of R39 and R32; seed 4, one game: logistic 42.7 against 44.8). **Since 2026-12-10** the power rows are one line of up to 16 boilers leading away from the base, coal by belt from the R48 coal columns (a bus with splitter branches since 2026-12-11, `util/CLAUDE.md`); the furnace blocks take coal on their head row. Seed 4: steel 36.0 against 34.6, logistic 53.9 against 52.0, one game each. One power row without a place used to stop the copper (stall at 119.5 min); water not found near the character is now looked for round the start (to 600 tiles), seen in unit tests only. Details: `.claude/runs/root-claude-findings-2026-12-15.md` §2.
   **Since 2026-12-16** coal goes on belts from R39, not R48 (minute 44, not 76): the burner coal drills are taken down there, two `CoalBeltColumn` stand on their ground (before, the columns of R39 stood 240 tiles off on seed 4), a power row holds up to 24 boilers, R44 and R49 build one drill pair each (the second went 170 tiles off and fed nothing), `PreGreenScience` passes copper on. Planner, seeds 1 / 4 / 42 / 950356627: walk 5092 / 3565 / 5753 / 6053 → 4317 / 2858 / 4750 / 4762. The game (seed 4, one run, `.claude/runs/coal1-oil-seed4.txt`): automation 14.1, drills 18.3, steel 31.9, logistic 40.4, oil **105.7** against 137.7 with the same code before; R44 3.4 min against 20.7, the stations stand at 78.6 against 106.3, walks for fuel and coal 28 min against 44. What holds oil now: from minute 80 everything stands and the labs wait on green packs (five machines, 82 % at work, short of inserters 18 %). Other seeds not run.
3. **Green science at scale.** With three pack stations the oil leg took 86-87 min against 45.7 for its research alone. **Since 2026-12-10** the order builds five green machines and a second `PreGreenScience`; the router fix and `queue_research` (everything the labs can take is queued, whatever the bot builds) of 2026-12-11 gave logistic 50.5 → 39.1 and oil 124.6 → 124.1 (from the start, one run each). What holds the oil leg now: building R42-R49 and the stations (39 to 95 min), then green research (27 min on 5 machines); labs wait on packs 72 %. The `plates ... SHORT` lines are an upper bound, not proof that iron is short: they count machine capacity, not the one input inserter (about 0.9 plates/s off a belt). Details: `.claude/runs/root-claude-findings-2026-12-15.md` §3.
4. **Steel.** Since 2026-12-18 (user) the stage R51 builds `SteelDrills` (four electric drills on iron ore) and `SteelSmelter` (`tools/make-steel-smelter.js`, ordinary stone furnaces and inserters): six iron furnaces put their plates on a belt, six steel furnaces take them off it (the speedrun's steel column does the same: plates on the belt between, steel on a belt of its own), 0.375 steel/s, 12 x 17 tiles, a slot of the furnace wall. The steel goes down a belt of its own to a chest at its end, for the bot. Coal comes in on one belt that a splitter inside the blueprint makes two: one for the ore belt (and on to the next block, `sends` coal), one by an inserter onto the east lane of the plate belt (plates ride the west lane), so the steel furnaces take plates and coal off one belt. The iron lines' plates all go to the science. On the planner's four maps it is placed; the verdict is as before (seed 42 fails on `RedScienceAtColumn`, not on this); seed 4 puts `SteelDrills` 150 tiles off, on the ore the three drill pairs left. In a real game (2026-12-18, `tools/run-headless.ps1 -Steel -Save .claude/saves/_autosave-min143.zip -Minutes 6`, `tests/steel_run.lua`: the blueprint put on free ground of the save's base, ore and coal put on its heads by the script): 0.367 steel/s of 0.375, all 6 iron and 6 steel furnaces working, no jam; the whole stage with drills and the bot's own build in a game is not yet run. Before: 2026-12-17 `SteelBay` on the second iron line's ground (`IronFurnaceLineBay`, `reserve`/`bay_of`, `tools/make-steel-line.js`; the string `furnace-line24-bay` is still there, no entry uses it; the mechanism now serves `RefineryRest`), 2026-12-10 `SteelFurnaces` on a belt of their own (seed 4: that belt had no way, no steel reached the pumpjack). No 24-furnace block (R62), no steel furnaces (R69). Details: `.claude/runs/root-claude-findings-2026-12-15.md` §4.
5. **Oil and fluids** (all since 2026-12-11). R85 puts one pumpjack on the nearest well (seed 4: 280 tiles out, built at 127.0 min, `oil-processing` researched at 130.5; one run from the minute-75 save); `Refinery` R87 (3 of the speedrun's 10; user: more are not needed at first), `PlasticPlant` R90 (4 plants, coal by belt), `R85-more` (the other wells, piped by `connect_pipes`), the tank `OilPort` with a mostly underground pipe. From the minute-120 save with 3 refineries: refineries at 145 min, plants at 165, 3300 plastic by 194; the 4 plants stand mostly short of gas. Seed 4's other wells are 275-600 tiles out near biter nests; far lines break on biters, a broken line is re-planned after 2 min (3 of 4 standing pumpjacks piped). Left: the gas line, sulfur, advanced circuits, engines, blue science; an upkeep pass costs 27 ms twice a second. Details: `.claude/runs/root-claude-findings-2026-12-15.md` §5.
   **2026-12-20: blue science is not built in a game** (seed 4, one run from the start, `.claude/runs/one-pack-belt-blue-seed4-2026-12-20*`): `chemical-science-pack` is researched at 105.4, the Refinery and PlasticPlant stand, then `R85-more` (the other wells, before R89-R95 in the order) asks for 870 iron plates for its pipes, the bot jams on them for 10 min and the run ends on the 20-minute stall at 127 min with no SulfurPlant, AdvCircuitLine, EngineLine or BlueScienceLine2. Why (read from the recording and the code): the furnaces of a line have an inserter taking their plates, so they are no source for the bot (`util/blueprint_string.lua`, `taken_from`), and about 5000 plates stood in them; its sources were the 4 burner furnaces left, and `WaitForOutputTask` gave `HandSmeltTask` the whole need (870, not the 100 it waited for) for one furnace at 0.31/s, over 20 minutes against the 10 of `JamTimeout`. Not fixed.
   **Later the same day** (seed 4, from the minute-120 save, `.claude/runs/wells-needed-seed4-2026-12-20*`): `R85-more` takes wells only until they give what the refineries take (60 crude a second, basic processing; user): 3 wells, 75.5/s, through at 150.2 against 173.6, and R89-R95 all stand by 166.6. Still **no blue pack**: the run stalls at 204.6. Engine machines lack steel and red circuit machines plastic, with 1600 steel and 2600 plastic in the chests of their makers: the lines take them from a chest of their own (`slot="chest"`), and no rule fills it (read from the code: `feed_assemblers` takes `input` slots, `refuel` fuel). **Found and fixed 2026-12-22**, each seen on the stand (`-Science`): the sulfur plant had no water (its pump right against it), the chests had no rule (`stock_chests`), the blue packs stayed in their chest (`carry_packs`); no order of stages could have given a blue pack. What to do with each blueprint: `docs/blueprint-requirements.md`. AdvCircuitLine copies 2 and 4 are not built (no way for a belt); the sulfur plants are short of gas. Not fixed.
6. **The bot's means.** No goal-level task "raise production of an item to a rate"; the sequence of `orders.lua` is worked out since 2026-12-22, but what the base consists of (`base.lua`) is hand-written and should come from the plan (a start stage that plans and prepares, the solver's part, contradictions: `docs/placement-requirements.md` §11). `make-order.js --blocks` says where it falls short at full work: copper ore 4.5 of 7.5 from steel on, coal 9.0 of 9.9 at chemical; power 10.8 of 18.4 MW there, on purpose. **Since 2026-12-22 the order is worked back from the goals' rates**, so the surplus below is gone from it. Machines can't be upgraded on their tiles (stone to steel furnaces): only whole blocks are replaced (`replaces`); a stage's shortfall other than ore running out is not repaired. **The cause under most of these (2026-12-22, seed 4, one game, `docs/base-snapshots.md`):** the base is a list of buildings, not a flow: no phase says how many packs a minute it is to give, so each layer is sized for its own rate (red + green packs a minute at minute 134: copper furnaces 360, iron 180, power 159, red machines 48, labs on the belt 41), the bot pays for the surplus with building time (research alone is 6.0 of the 34.8 min to oil; R44 and R49 took 12.4), and a stage is through when its buildings stand, working or not (R44's 24 furnaces never had ore). `node tools/make-order.js --rate` sizes the base from the rate (2026-12-22; told only; the order itself uses the goals' own rates): at the replay's rate R44 and R49 are needed only from `chemical-science-pack` on, R42 from `processing-unit`; there science itself is short (red 48 and green 60 of 88 a minute, 20 of 33 labs on the belt), then blue (15 of 76) and steel (23 of 76), not plates.

Open questions: whether hand-crafting should fail the gate; defence outside `-Peaceful`; finding oil.

## Terms and target design

| Term | Meaning |
|---|---|
| **Milestone** | one technology that has to be researched. Reached or not, never summed or averaged; its time is only shown, nothing decides by it. A check, not a task |
| **Stage** | a step of the order: what stands before, an action (build, hand work, research), what stands after. The opening's are still named `R01`..`R39` |
| **Build order** | the one sequence that leads through the milestones (`blueprints/orders.lua`, generated) |
| **Phase** | what the base consists of by a milestone |
| **Goal** / **Kit** | the packs a minute a milestone's research is to get / what gives each item, one unit of it (`blueprints/base.lua`) |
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

Most were dropped for minutes. One that would open a milestone not reached yet may be tried again.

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
| `docs/base-snapshots.md` | the base of seed 4 drawn at minutes 38-134 with every machine's state: what blocks, blueprints and the placement lack (2026-12-22) |
| `docs/production-science.md` | the production science blueprints and what has to feed them |
| `docs/reading-the-base.md` | how to see from a save and a record what holds the next milestone; what only the bot carries |
| `docs/build-order.md` | how the order is worked out, how to update a block |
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
