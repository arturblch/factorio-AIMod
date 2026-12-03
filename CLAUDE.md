# CLAUDE.md

AIMod is a Factorio mod (Lua, control stage only — there is no `data.lua`) whose bot plays the game for the player: walking, mining, crafting, placing blueprints and researching. It targets **Factorio 2.1** (`info.json`); the local install is Steam Factorio without Space Age.

**Priority (user, 2026-12-01):** the right sequence of actions. Speed comes later.

## Terms

| Term | Meaning |
|---|---|
| **Scenario** | what a run is given and judged by: a goal, a time limit, the map seed |
| **Milestone** | one technology that has to be researched. Reached or not — never summed or averaged; no time kept for it yet. Until reached it shows how far it is (indicators). A check, not a task (`Milestone`, `controllers/milestone.lua`) |
| **Stage** | a step of the speedrun route, an object of its own: what stands before, an action (build, hand work, research) and what stands after. Numbered `R01`..`R174` in `STAGES.md`, one table line each; the user refers to stages by number. A task of the goal machine (`StageTask`) for the stages the mod has blueprints for |
| **Task** | a unit of work the goal machine executes |
| **Build order** | the sequence that leads through the milestones |
| **Rule** | how the bot behaves meanwhile (carrying, refuelling, hand-crafting) |
| **Blueprint** | a small fixed layout of buildings, as in the game: the bot places it, and a placed one is the blueprint with its buildings standing, what it makes and takes (`Blueprint`, `controllers/blueprints/`, `BuildBlueprintTask`). Kept as a Factorio blueprint string (`blueprints/library.lua`), read by `BlueprintString` (`util/blueprint_string.lua`) |
| **Block** | the solver's unit in its plan: machine counts and rates, not a layout |

The code's "stage" (`blueprints/stages.lua`, `StageCheck.STAGES`) is the group of stages leading to one milestone: not what the user calls a stage.

## Target design (user, 2026-12-01)

What to build towards. The code does not do this yet: see "Not done yet".

- **Scenario** (`tests/scenarios.lua`). One goal: a milestone, the rocket, or endless development. Its time limit belongs to the scenario. It fails if the goal isn't reached in time or the bot stalls. Run one seed first, to see that it doesn't hang; several seeds only where a case calls for it.
- **Goal machine** works through goal-level tasks: raise production of an item to a rate, build a block of buildings for later production, start a research, connect blocks into a network, and so on. Walking, mining and crafting are how those get done.
- **Milestones** are a list the player is to see (as a speedrun's splits, later in a GUI): each reached or not, and until it is, how far (research done, buildings standing against what the plan has by then). Reaching them comes first; how fast comes after, so no time is stored for a milestone.
- **Stages** are tasks: a stage is done when its result stands, and pushes what it takes to get there (a blueprint built, a research started). A milestone is the check that closes a run of them.
- **Build order** is one sequence, a chain of milestones and what leads to each. It holds no base upkeep ("top the furnaces up to 20 coal" doesn't belong there). The speedrun plan it follows is chosen by an argument, not by another order.
- **Rules** decide behaviour: what to carry where and how, how often to refuel, what is still worth hand-crafting once it is automated. A rule knows when it switches on and what it hands over to: burner coal drills are serviced until electric drills stand, then the rule becomes "watch the power".

## Running and testing

No build step. The mod is loaded straight from this folder through a junction `%APPDATA%\Factorio\mods\AIMod` → repo (the folder Factorio sees must be named `AIMod`).

All automated runs are headless, via `tools/run-headless.ps1` (the Steam build won't start its GUI outside Steam, and a Steam launch with a custom `--config` risks Steam Cloud overwriting the user's `player-data.json`). It copies the mod to `%TEMP%\aimod-headless` (never touching `%APPDATA%\Factorio`), appends a test entry point to the copy's `control.lua`, enables only `base` and `AIMod` and runs `factorio --test-scenario AIMod/AIPlay` — headless **with a real player**. Windows PowerShell 5.1 with the Steam build by default; PowerShell 7 on Linux with `-Factorio <dir>/factorio/bin/x64/factorio` (or `FACTORIO`).

Unit tests, a few seconds (to focus on one file, temporarily trim the `require` list in `tests/unit_runner.lua`):

```powershell
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Unit
```

A scenario run, here `automation` (the default scenario) on one seed, about 20 seconds:

```powershell
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Peaceful -Seed 4
```

- `-Belt -Peaceful` (a few seconds) runs `tests/belt_run.lua` instead: on the empty lab surface the bot lays a belt between a drill and an inserter and the test passes when ore reaches the chest.
- `-Scenario <name>` (default `automation`), `-Plan <name>` (the speedrun plan whose order is followed, default `AIMod.DEFAULT_ORDER`), `-Off "hand_smelt,pickup"` leaves rules out.
- `-After <minutes>`: once the goal is reached the run plays on that long and then passes, to see the stages after the milestone being built (a milestone scenario otherwise ends at its research).
- A run ends when the scenario's goal is reached (pass), its time limit is up or the bot stalls for 20 minutes (fail), or it gave up on a blueprint, the character died or the storage audit found a problem (fail). One line per seed with the milestones, each with the minute it was reached or `-`.
- Runs are deterministic, but one change shifts the whole game: between two runs only the first difference has a clear cause.
- Seed 4 with `0df9d5d` failed `automation` (2026-12-03): the bot went for rocks and wedged at the water at (59, 23), no route and no free spot around, so every walk gave up. With the unwedge step in `MoveToPointTask` it passes: 15.4 min, `logistic-science-pack` 40.7 (36.7 on `9d12711`).
- Logs (every goal change, 30-second snapshots, the stage check report as `[unit] stage ...` lines): `%TEMP%\aimod-headless\run-<seed>.log` / `unit.log` and the bot's log `...\data\script-output\output.log` (last seed only). Grep them; don't read them whole.
- CI (`.github/workflows/tests.yml`) runs the same script on every push. On a Factorio version bump change `FACTORIO_VERSION` and `FACTORIO_SHA256` together.
- Watching the bot: `tools\run-gui.ps1` (through Steam, a profile of its own; ask the user first — it opens a window and shows them as in game).

API reference matching the installed version: `C:\Program Files (x86)\Steam\steamapps\common\Factorio\doc-html\runtime-api.json` (large: Grep it). Check it rather than memory — 2.1 differs from 2.0 (e.g. `recipe.has_category()`, `defines.inventory.crafter_input`). Prototype numbers are in `...\Factorio\data\base\prototypes\`.

## Milestones and stages

The route is Zaspar's 1:59 speedrun as its replay shows it: `STAGES.md` (2026-12-02) is the waves of factorio_solver's replay Gantt chart (`replay_gantt.py`, the neighbouring project) and the researches, numbered in order of start; the milestones are the researches the route finishes, at the replay's minute, with `need` = the buildings the replay has standing by then (`blueprints/milestones.lua`). "Bot has" is what the stage check says (2026-12-01); "Reached" is a game from the landing with the current order.

| Milestone (replay minute) | Stages | What the stages do | Packs | Bot has | Reached |
|---|---|---|---|---|---|
| `automation` (8.4) | R01–R12 | burner drills and furnaces, rocks by hand, first steam and labs | 10 R | order `replay`, short of power and labs | yes, within 25 min on seeds 1, 4, 42, 1234567, 950356627 (11.8–18.4 min); with research in its own stage right after the steam power, in the background (below): seed 4 11.6, seed 1 16.6 min; the order rewritten to the replay's waves (2026-12-02, R01 16 iron drills, coal ring in it): seeds 4, 1, 42, 1234567, 950356627: 14.8, 18.3, 19.4, 21.9, 22.1 min |
| `electric-mining-drill` (10.4) | R13–R21 | red science, more steam, circuits, belts | 25 R | `replay` (a blueprint for every stage of R13–R21, `LabRow` for the three labs of R18; power 3600 as in the replay) | yes on seeds 4, 1, 42, 1234567, 950356627 (19.0, 22.4, 23.6, 26.1, 26.2 min; replay 10.4; 2026-12-02) |
| `steel-processing` (18.8) | R22–R40 | early smelting, first electric drills, stone and coal mines | 120 R | `replay` and the research stage R22 and a blueprint for every stage R23–R39 (electric drills in columns, furnace blocks fed by `connect_belts`, see below) | with the columns seed 4 42.9 min (2026-12-03); before them yes on seeds 4, 1, 42 (31.1, 34.9, 40.9 min, 2026-12-02; replay 18.8; seed 4 before the reorder 29.4; `.claude/runs/cover-r39-endless.txt`) |
| `logistic-science-pack` (27.1) | R41–R50 | brick smelting, electric copper drills | 75 R | `replay`, the research stage R41 (waits for R22) and blueprints for R42–R47 and R49 (R44, R49 fill with drill columns and furnace blocks, see below), short of power | yes on seed 4 (51.2 min with the columns, 2026-12-03; before them 36.7 min; R44–R49 are built after the milestone, so seen with `-After 15`; `.claude/runs/scenario-logistic-after-seed4.txt`) |
| `oil-gathering` (44.5) | R51–R75 | big mines and smelters, steel, green science, power plant, labs | 745 R, 685 G | `replay`, short of power, labs (8 of 63) and science machines | not run |
| `chemical-science-pack` (55.4) | R76–R96 | oil refining, more smelting and power | 955 R+G | no order: the crude oil trigger | no |
| `processing-unit` (80.5) | R97–R135 | plastic, red circuits, sulfur, blue science | 1900 R+G, 1100 B | no order: engines, plastic, steel, sulfur, fluids | no |
| `utility-science-pack` (85.0) | R136–R143 | blue circuits, low density structures | 525 R+G, 450 B | no order | no |
| `rocket-fuel` (90.3) | R144–R151 | purple and yellow science | 450 R+G, 300 B | no order | no |
| `rocket-silo` (114.3) | R152–R170 | rocket fuel | 2595 R+G, 1825 B, 1675 P, 1000 Y | no order | no |
| rocket launch (118.5) | R171–R174 | silo, 100 rocket parts, launch | – | not a milestone in the mod | no |

- R23 is `IronSmelterEarly` after R22 (`needs` electric-mining-drill researched): one electric drill on a belt, six stone furnaces either side, a chest each, wired to our power by `ConnectPowerTask`. The replay's R23 is more (15 electric drills on iron, 10:37–11:01, and 24 furnaces after): this one is drill-limited (0.5 plates/s, `Blueprint:productionRate` takes the lesser of furnaces and feed), and a part load is no error. Built in a real game on seed 4 (drill working, 342 plates in the chests at 29 min; steel-processing 29.4). Nothing counts electric drills in `Milestone.counts` yet. Evidence (2026-12-02): `.claude/runs/scenario-automation.txt`. An earlier order on the mod's own blueprints, since replaced, reached the first five milestones on seeds 1, 4, 42, 1234567 (`oil-landing.txt`), so the research and green science code works in a real game.
- Base layout (seed 4, end of `logistic-science-pack -After 15`, 2026-12-03): the near iron patch (681 tiles) has 294 under buildings, 197 of them not drills, and no spot left for `IronDrillFurnace` with its lane; the far one (72 tiles, ~220 tiles away) is free. Nothing reserves ground, and the spot is the nearest that fits.
- Electric drills up to R39 (2026-12-03): drill columns that end in an open belt (`IronDrills`, `CopperDrills`; partial) and furnace blocks off ore (`IronFurnaces`, `CopperFurnaces`), joined by `connect_belts`; two `CoalColumn`s in R39 and a power row of the mod's own. Seed 4, `steel-processing -After 15`: all five furnace blocks joined and fed, at the end 17 iron, 7 copper and 9 coal drills on ore, 5 out of it (replay by `steel-processing`: 30, 8, 12; before: 3, 1, 1), 6000 plates lying in the blocks' chests. The milestone came later: 42.9 min against 31.1 with one drill to a smelter (`automation` 16.5 against 14.8); nothing takes those plates into the research faster (`.claude/runs/scenario-steel-columns-seed4.txt`). Not run on other seeds or to `logistic-science-pack`. A grid estimate on seed 4 (burner buildings kept, so an upper bound): iron 54, copper 42, coal 21 drills fit.
- R44 and R49 filled as far as there is room (2026-12-03, seed 4, `logistic-science-pack -After 40`, passed; `.claude/runs/scenario-logistic-fill-seed4.txt`): at the end 25 iron, 20 copper and 10 coal electric drills on ore (working 14, 8, 1; replay 60, 52, 49), 10 more out of ore. The iron columns of R44 went to the far patch and then found no more room; only two `SteamPowerRow4` find water (power was enough). Three columns got no belt (`No way`, also with the wide second search of `BeltPath`: cause not looked into). 18900 iron plates lie in the 30 chests: nothing uses them. The milestone came at 51.2 min against 36.7 with one drill to a smelter.
- Of the plan's 97 blocks up to `rocket-silo` the bot can build 22 (burner drills). The rest need belts between blocks (75), fast belts (27), fluids (12). The bot has nothing that carries items between blueprints: the first thing to add.
- Layouts could come from the replay's save (`tools/save-entities.ps1`, `tools/solver-blocks.js`; dump in `.claude/runs/`), but a cluster cut that way is no blueprint: it takes from and gives to what is outside it.

**Generated files**, never edited by hand: `tools/replay-stages.py` writes `STAGES.md` and `tools/replay-milestones.py` writes `blueprints/milestones.lua` (minute, technologies, `need`), both from the replay of the speedrun. They run with the solver's Python and need the replay data in `..actorio-AIMod-backup-2026-11-30`. `tools/solver-milestones.py` and `tools/solver-stages.py` are the older ones for the solver's plan (its `blueprints/plan_blocks.lua`, which the stage check still reads for block make-ups; its table goes to `.claude/runs/solver-plan-stages.md`); don't run the first, it would overwrite `milestones.lua`.

**The gate** (`tests/unit/stages_test.lua`, so CI too): a milestone gets a build order only once nothing is missing for it, and the order has, up to that milestone, the buildings of `need` but for its `short` keys (`blueprints/stages.lua`). The report per milestone is in `unit.log`.

## Architecture

**Entry point.** `control.lua` requires and registers every class and exposes `AIMod.init_storage / setup_bot / tick_bot`; `on_player_created` → `setup_bot` creates a `ResourceManager` and a `GoalMachine` holding one `MilestoneGoalTask{order = AIMod.DEFAULT_ORDER, milestone = AIMod.DEFAULT_MILESTONE}`. Tests call the same functions or wrap the mod's `on_tick`, so keep behaviour there rather than in the event closures.

**Classes and storage.** Classes are prototype tables (`X = Task:new()`, instances via `X:new{...}`). All bot state lives in `storage`, so instances are saved with the map. **Every class whose instances can end up in `storage` must be listed in `persistent_classes` in `control.lua`**, otherwise after loading a save the objects have no methods and the bot crashes. No functions may be stored in `storage`. The scenario test audits both.

**Goal machine.** A stack of tasks. Each tick it checks only the top task: if `achieved(args)` it is popped (nothing else runs that tick), else `tick(args)` runs. A task asks for sub-work by pushing tasks on top (`pushSingle`, `pushStart({a, b})` = a then b), and is re-ticked when they are done — so a parent's `tick` must be safe to call repeatedly and re-plan from current state. `args = {player, machine}`.

**Build order** (data in `blueprints/orders.lua`, played by `MilestoneGoalTask`, `controllers/tasks/milestone_goal_task.lua`). A plan's order is a chain of milestones, each with the stages leading to it, a stage with the blueprints it builds or, for a research stage (R10, R13), the technologies it researches (`id` = the stage of `STAGES.md`; the mod's own stages have none). `MilestoneGoalTask` pushes one `StageTask` at a time: the first stage not through whose `needs` hold (a `Condition`, `controllers/condition.lua`: buildings standing, technologies researched, items, stages through — one statement for every kind of stage, not a check per task type), up to its `milestone` (`MilestoneGoalTask.stages`, `queue`, `research_until`); with the stages through it does the upkeep and the research its milestone still needs (sections with no research stage). A `StageTask` is on top while its stage is unfinished and each time asks `MilestoneGoalTask.work`: the upkeep rules, then one step — the next research of its own stage while something is due (a build stage researches nothing; unless a science blueprint still ahead, in this stage or a later one, would make its packs), else the first blueprint of the stage not started whose buildings can be crafted; with none, the science machines are topped up. A research stage waits for a lab (`needs = {labs = 1}`) and is in the `background` once the labs hold all its packs: the next stage goes on while they work, and the stage is done when the research is (`MilestoneGoalTask.state`; back to ready if the labs want more packs). In the order R10 stands right after the steam power R07, where the mod's lab does, not at the replay's place after the lab R11: with it after R22 and not in the background automation took 14.3 min on seed 4, now 11.6. Tried 2026-12-02 and dropped: R17 (12 red packs hand-crafted as a stage of its own, queued in the background) made automation slower (15.6 against 14.3 min on seed 4): the game's craft queue is first in, first out, so the building materials wait behind the packs. Hand work would pay only where the bot stands idle. A stage is through once every blueprint of it is started and built, or given up on, and its research is done. A blueprint given up on is never retried, and "no place to build" drops every later entry of that name. `MilestoneGoalTask.state` holds each stage's state (`running`, `background`, `done`), keyed by the stage's id (the mod's own: `<milestone>/<place>`), so a save survives changes of `orders.lua`; `board` tells it with what could start and what waits (`done 17/18 | running R10 | ready - | waiting R13 (labs 0/1)`), not logged. When it starts, a stage works out `expected_end` (`util/estimate.lua`: the hand-craft time of what it builds, and its research over the labs that stand; not ore, walking or smelting) and tells it in the log. Once through (not when its research goes to the background), `StageTask:check` logs what stands against what should (`Milestone.counts` of its and the earlier stages' blueprints, those given up on left out, a science blueprint's lab not counted) and the end against `expected_end` (`Stage R07 through at 11.3 min, expected 11.0: ... labs 1/1 power 900/900`, WARN with `- short:`); a shortfall has `rebuild_depleted` look at once, anything else is only told. The one plan is `replay`.

**Who makes which task.** One line each: what it is responsible for, then who makes it.
- `MilestoneGoalTask`: the order of the work towards one milestone (upkeep, then the next step); never done. Made by `AIMod.setup_bot` (`control.lua`) and the scenario test.
- `BuildBlueprintTask`: one blueprint, from picking the spot to every building standing. Made by the `build_next` rule.
- `FeedMachineTask`: one stop to put what an assembling machine works from into it. Made by the `feed_assemblers` rule (gear, belt, circuit and inserter assemblers; nothing of ours uses cable or pipes yet).
- `ResearchTask`: one research, supplied with packs until done. Made by the `research` and `research_topup` rules.
- `FuelBuildingTask`, `CollectBlueprintOutputTask`: one refuel stop, one pick-up from a blueprint. Made by the `refuel` and `empty_coal` rules (the second also by `BlueprintResourceSource` when something needs a blueprint's output).
- `GatherResourceTask`: "have at least `qty` of an item". Made by the tasks that need items (`BuildBlueprintTask`, `FuelBuildingTask`, `CraftRecipeTask`, `ResearchTask`, the `refuel` rule); it asks `ResourceManager`, whose sources make the tasks that get it (`CraftRecipeTask`, `MineResourceTask`, `TakeFromChestTask`, `HandSmeltTask`, `ResearchTriggerTask`, `CollectBlueprintOutputTask`).
- `BuildBuildingTask` makes `ClearAreaTask` and `PlaceBuildingTask`; walking (`MoveToPointTask`), mining and making room (`MakeRoomTask`) are made by the tasks that need them.
- `LayBeltTask`: the belt line between two buildings, tile by tile along `BeltPath` (`util/belt_path.lua`: the shortest way from where a drill or inserter drops to where an inserter picks from, round what stands in the way). Made by `LayBeltTask.connect(source, target)`; verified in a real game (`-Belt`, `tests/belt_run.lua`: a burner drill, 12 belts and a burner inserter into a chest, ore arrives); no stage of the build order calls it yet, and no blueprint has the inserters it needs at its ends.
- `ConnectPowerTask`: joins the nearest two networks of ours with poles (`LayPolesTask`, the belt task for poles: hops of up to 6.9 tiles over what lies between, `LayPolesTask.route`, no belt-like path); a pair it could not join is not tried again (`storage.power_failed`). Made by the `wire_poles` rule; a blueprint carries the poles for its own machines (`IronSmelterEarly`), the rule joins it to the rest between the steps of the order.
- `StageTask`: one stage, its blueprints built in turn, with the upkeep and the research between. Made by `MilestoneGoalTask`, one at a time in the order of the plan's chain.
- `RebuildBlueprintTask`: a blueprint out of ore taken down and handed to a new `BuildBlueprintTask`. Made by the `rebuild_depleted` rule.

**Rules** (`controllers/rules.lua` lists them, one file and class each in `controllers/rules/`, base `Rule`). Named decisions: upkeep and step rules `MilestoneGoalTask` asks in list order (`run`), switches asked where the behaviour lives. A rule may have a `when(player)` saying whether it applies now (`Refuel` only while a burner stands, `EmptyCoal` only while a coal blueprint does); `-Off` leaves rules out. A new decision of the bot gets a rule of its own. Three act on the stack from `AIMod.tick_bot` (2026-12-03; on four seeds to `steel-processing` the milestones are the same with them off, `.claude/runs/stack-rules-steel.txt`): `preempt` every second asks the upkeep rules with an `urgent(player)` (`Refuel`: a burner below 3 coal) and puts the first one's tasks over whatever runs (the task on top gets `interrupt`: walking and mining stop, `MoveToPointTask` forgets its route; it is ticked again afterwards); what the tasks below want (`GoalMachine:needs`) is the rule's `context.reserved`, which `Refuel` gathers on top of; none while an upkeep task (marked `upkeep`) or an interrupted one is on the stack. `jam_timeout` drops what stands above the order's task (`decides_upkeep`) once the same task stayed on top 10 minutes (`abort`; nothing is given up for good). `rebuild_depleted` (upkeep, after `on_resource_depleted` noted it in `storage.ore_depleted`) takes a blueprint whose drill has no ore left down and builds it anew (`RebuildBlueprintTask`); on seed 4 a `BurnerToFurnace` at 13 min, which kept iron at 16/16 where the run without it stayed 15/16. `reserve_ahead` (2026-12-03): when a power blueprint picks its spot, the next two power blueprints of the plan's chain are placed in thought; it takes the nearest spot that leaves them as much room as there is without it (5 spots tried, then the one leaving most), and their shore is held in `storage.reserved` from every other blueprint until the next power blueprint. `logistic-science-pack -Peaceful`: seed 4 passes with it (51.8 min) and gives up on its second `SteamPowerRow4` (no water) without it; steel-processing 35.6/40.4/39.3 min against 40.0/49.2/49.0 on seeds 4, 1, 42; seed 1234567 stalls at 59 min either way (`.claude/runs/reserve-ahead-logistic.txt`). Mechanics (walking, making room, retrying a spot) are not rules.

`stash_surplus` (upkeep, 2026-12-03): with 12 or fewer free slots it puts what is beyond the carried (10 stacks of coal, 4 of anything else, and what the stack needs) into a stash chest, placing one if need be (`MakeRoomTask{slots=}`; urgent at 3, drops nothing); `empty_coal` takes no coal beyond that. Made because a full inventory left the chest's own craft no slot: 10 minutes jammed in R48. Seed 4, `logistic-science-pack -After 40` (`.claude/runs/scenario-logistic-stash-seed4.txt`): milestones 15.6, 19.7, 40.0, 50.6 (without the rule 16.5, 20.7, 42.9, 51.2), one dump of 762 coal, no jam, nothing dropped, R48 2.9 min against 14.5. The run **failed** all the same: the first `SteamPowerRow4` (R32) landed at (46.5, 10.5), not at (44.5, 0.5) as before, and R39's second found no water spot, so power stayed 7.2 MW and the fills stopped early (drills on ore: iron 19, copper 7, coal 23). Nothing keeps room by the water for the later rows.

**Getting items.** `GatherResourceTask{type, qty}` means "have at least `qty` in the main inventory" (a total, not a delta). `ResourceManager:best_resource_source` picks: a placed blueprint holding it (a hand-craftable item only when it holds all that is lacking; with the `take_automated` rule what it holds, at least 5, taken without waiting and the rest crafted) → the nearest map entity dropping it → hand-crafting → a placed blueprint to fuel and wait on → a research trigger → hand smelting. Blueprints are built by the order only. `CraftRecipeTask` expands intermediates (`util/recipes.lua`) and gathers only raw items (an inserter crafted by hand crafts its gears too, assemblers or not). `BuildBlueprintTask` crafts a building another of its buildings is made of last (`craft_order`): the game crafts a drill out of a furnace on hand. `util/pickup.lua` takes outputs within reach on the way.

**What tasks need.** `needs(args)` (`{name = total}`; `GoalMachine:needs` takes the largest total per item) decides what `MakeRoomTask` keeps and what `WaitForOutputTask` fetches meanwhile. **A new task that consumes items should implement it.**

**Blueprints.** `blueprints/library.lua` lists them as blueprint strings (sources in `blueprints/src/*.json`, `node tools/blueprint.js encode|show`); `util/blueprint_string.lua` turns a string into geometry, buildings, fuel inputs and outputs; `BuildBlueprintTask` finds a spot (on ore, by water, or in wire reach of our poles), crafts, builds, registers. Once it has picked the spot it lays the blueprint's buildings as the game's entity ghosts (`BlueprintPlan`), which go as the real buildings stand. The reader also understands belts and chests the bot fills; the bot no longer fuels chests, so a blueprint with a `chest` input would not work.

**Taking down** (2026-12-03). The replay removes its burner drills for good right before the electric ones of the same ore: coal 24 at 24:48-25:04 (all 24 end up under the 38 electric drills of R48), copper 8 at 27:05, iron 16 at 33:58, stone 4 at 35:39 (action log `zaspar-1-59-actions.jsonl`, `pick` events; STAGES.md has no removals). A stage with `remove = {names}` takes every placed blueprint of those names down first (`RebuildBlueprintTask{for_good=true}`): R48 `CoalRing4`, R49 `CopperColumn4`. Iron and stone are not done: the replay fits its 60 electric iron drills (R44) with the burners standing and takes those down inside R60; our 3 `IronColumn4` + 4 `BurnerToFurnace` hold 128 tiles of the iron patch, half of them furnaces. Seed 4, `logistic-science-pack -After 40`, passed (`.claude/runs/scenario-logistic-remove-seed4.txt`; `PlaceBuildingTask` picks up items first, else coal spilled by the removal blocked the drills): electric drills on ore iron 25, copper 14, coal 20 (without removal 25, 20, 10), working 14, 8, 5. Copper lost a column: the coal columns took the power R49 would have had. Still: the bot hoards coal from the columns, and `MakeRoomTask` jammed 10 min crafting a chest with a full inventory (R48).

**As many as fit** (2026-12-03). A stage with `fill = {a, b}` builds a, b, a, b, ... until one finds no place (R44, R49: a drill column, then its furnace block), a `SteamPowerRow4` before a round the engines could not carry; its entries, like those of an `optional = true` stage (R42), are `optional` tasks: no place goes to `storage.fill_full`, not to the failures.

**Belts between blueprints** (2026-12-03). A blueprint with `sends`/`takes` (`blueprints/library.lua`) has an open belt end (`port_out`) or head (`port_in`); the rule `connect_belts` finds a sender and a taker of one item not joined yet and has `LayBeltTask` lay the line (`BeltPath`, any length; 4 to 55 tiles on seed 4). The tiles beside the ports must be free where such a blueprint is placed (`portsFree`).

**Partial blueprints** (`partial = {min_drills=n}` in `blueprints/library.lua`, `CoalColumn`): everything but the drills must fit, the drills go where they can (`BuildBlueprintTask:findPartialLocation`: the spot taking most), nothing of ours under any building (belts too; round it only what the character walks over). The bot builds such a one from beside it (`PlaceBuildingTask.sideSpot`): the side drills close cells between them. The rest are `building.skipped`: not missing, not crafted, no ghost. `rebuild_depleted` moves such a one only once all its drills are out. Nothing fills the skipped spots later yet. `CoalColumn`'s two inserters (1.66/s) keep about half of six drills waiting (3 coal/s).

**Research.** Packs of one research are counted by lab groups joined by inserters (`ResearchTask.grouped`): a unit needs every pack in one group.

**Walking.** `MoveToPointTask`: feelers, then the game pathfinder (answers in `storage.path_results`), then `Unreachable`. With no route it steps to a free spot beside and asks again; with no such spot, or still no route from it (a cell in a drill column, entered past its pole), it walks each of the 8 ways until it has moved (`tickWiggle`) before giving up.

**Scripted control state sticks.** A `walking_state` or `mining_state` set by script persists until changed, so tasks reset it when they finish.

## Factorio Lua specifics

- `require` resolves relative to the requiring file first, then the mod root, then `core/lualib`; `..` is not allowed. `require 'util'` loads the core library, `require 'util/logger'` the repo file.
- With a full main inventory the character can't mine, a huge rock is only mined when all its products fit, and a finished hand-craft waits for a slot. Mining, collecting and crafting tasks check room first and push `MakeRoomTask`.
- The character mines whatever is selected; selecting by position is ambiguous (tree selection boxes overlap), so `MineEntityTask` assigns `player.selected` and checks it took.
- A field of a task instance must not be named like a `Task` method: `StageTask{needs=...}` shadowed `needs(args)` and crashed `MakeRoomTask` once the inventory filled (fixed 2026-12-03, the field is `conditions`).
- Logging: `Logger.makeLogger("Name")` → `log(msg, level)`; `Logger.LEVEL` filters.

## Tests

- `tests/lib/testing.lua` — `describe`/`it`/`before_each`, `T.eq/same/near/truthy/falsy`. `describe` bodies run at load time, before `game` exists.
- `tests/lib/fakes.lua` — a fake player recording what the bot did; recipes, prototypes and surfaces are real.
- `tests/lib/lab.lua` — an empty surface (`Lab.reset()`, `Lab.ore`, `Lab.patch`, `Lab.water`, `Lab.entity`).
- A new test file must be added to the `require` list in `tests/unit_runner.lua`.

## Not done yet

Code still to be brought in line with "Target design" (2026-12-02). Remove a line when it is done.

1. Scenarios: only `automation` (five seeds) and `electric-mining-drill` (seed 4) have been run; the limits of the others in `tests/scenarios.lua` are guesses to correct after a run, and nothing builds towards `rocket` or `endless`. The old checks that mining hits only the target and that a full inventory is handled are gone with their flags; the unit tests cover them in part.
2. Goal-level tasks: "build a blueprint" (`BuildBlueprintTask`) and "start a research" (`ResearchTask`) exist; "raise production of an item to a rate" does not; "connect blocks into a network" is begun: `LayBeltTask` lays a belt line between two entities (unit tests for the geometry and the placing steps, and `-Belt` for a belt that carries ore in a game).
3. The chain: `oil-gathering` has only the mod's own stage, and nothing follows it.
4. Rules: the "watch the power" rule that follows the refuel rounds needs electric blueprints the mod doesn't have; `take_automated` takes what the assemblers hold before hand-crafting, but nothing stops hand-crafting intermediates of a recipe (gears for an inserter).
5. Names: the code's "stage" (`blueprints/stages.lua`, `StageCheck`) should only mean a stage of `STAGES.md`.
6. Stages: `StageTask` is done once its blueprints are started and built; its result is checked and logged then, but a shortfall other than ore running out (a blueprint destroyed, a building missing) is not repaired. Stages the mod has no blueprints for (belts, hand work, assemblers from R14 on) have no task, and `orders.lua` is written by hand: it is to be generated from the plan like `milestones.lua`. The milestone list has no GUI yet.

Open questions: whether hand-crafting should fail the gate too; defence outside `-Peaceful`; finding oil.

## Working notes

Keep this file short: what every session needs. Replies to the user are in Russian; code, commit messages, this file and `STAGES.md` in English. The planner removed on 2026-11-30 is in the ref `refs/backup/pre-cleanup` and in `..\factorio-AIMod-backup-2026-11-30`.
