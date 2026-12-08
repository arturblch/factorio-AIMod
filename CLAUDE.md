# CLAUDE.md

AIMod is a Factorio mod (Lua, control stage only — there is no `data.lua`) whose bot plays the game for the player: walking, mining, crafting, placing blueprints and researching. It targets **Factorio 2.1** (`info.json`); the local install is Steam Factorio without Space Age.

**Priority (user, 2026-12-01):** the right sequence of actions. Speed comes later.

## Terms

| Term | Meaning |
|---|---|
| **Scenario** | what a run is given and judged by: a goal, a time limit, the map seed |
| **Milestone** | one technology that has to be researched. Reached or not — never summed or averaged; the time is only shown (`SplitsGui`), nothing decides by it. A check, not a task (`controllers/milestone.lua`) |
| **Stage** | a step of the speedrun route: what stands before, an action (build, hand work, research), what stands after. `R01`..`R174` in `STAGES.md`; the user refers to stages by number. A `StageTask` for those the mod has blueprints for |
| **Task** | a unit of work the goal machine executes |
| **Build order** | the sequence that leads through the milestones |
| **Rule** | how the bot behaves meanwhile (carrying, refuelling, hand-crafting) |
| **Blueprint** | a small fixed layout of buildings, as in the game (`blueprints/library.lua`) |
| **Block** | the solver's unit in its plan: machine counts and rates, not a layout |

The code's "stage" (`blueprints/stages.lua`, `StageCheck.STAGES`) is the group of stages leading to one milestone: not what the user calls a stage.

## Target design (user, 2026-12-01)

What to build towards; see "Not done yet".

- **Scenario** (`tests/scenarios.lua`): one goal (a milestone, the rocket, endless development) with its time limit; fails if not reached in time or the bot stalls. Run one seed first; several only where a case calls for it.
- **Goal machine** works through goal-level tasks: raise production of an item to a rate, build a block of buildings, start a research, connect blocks into a network.
- **Milestones** are a list the player sees, as a speedrun's splits: each reached or not, and until it is, how far.
- **Stages** are tasks: done when the result stands. A milestone closes a run of them.
- **Build order** is one sequence. It holds no base upkeep. The speedrun plan it follows is chosen by an argument, not by another order.
- **Rules** decide behaviour: what to carry where, how often to refuel, what is still worth hand-crafting. A rule knows when it switches on and what it hands over to.

## Running and testing

No build step: the mod is loaded from this folder through a junction `%APPDATA%\Factorio\mods\AIMod` → repo. All automated runs are headless via `tools/run-headless.ps1` (the Steam build won't start its GUI outside Steam, and a Steam launch with a custom `--config` risks Steam Cloud overwriting the user's `player-data.json`). It copies the mod to `%TEMP%\aimod-headless` (`-WorkDir`; a run deletes it first, so parallel runs need their own), appends a test entry point to the copy's `control.lua` and runs `factorio --test-scenario AIMod/AIPlay`, headless with a real player. Linux: PowerShell 7 with `-Factorio` or `FACTORIO`.

Unit tests, a few seconds:

```powershell
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Unit
```

A scenario run (default `automation`) on one seed:

```powershell
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Peaceful -Seed 4
```

- `-Belt` (`tests/belt_run.lua`: a routed belt with an underground pair carries ore) and `-Smelter` (`tests/smelter_run.lua`: the drill pair feeds its 24 furnaces, 7.58 plates/s), both a few seconds, with `-Peaceful`.
- `-Scenario <name>`, `-Plan <name>`, `-Off "rule,rule"`, `-After <minutes>` (play on after the goal), `-Orient S|W|N|E`, `-Mirror`.
- A run passes at the goal; fails on the time limit, a 20-minute stall, a blueprint given up on, a dead character or the storage audit. One line per seed with the minute of each milestone.
- Runs are deterministic, but one change shifts the whole game: between two runs only the first difference has a clear cause.
- **Predict before running** (user, 2026-12-08): `node tools/predict.js` (about 10 s) for a change to the order or the placement. Theory (research takes units / (red machines × 0.1/s)) checked against the `-Record` files in `.claude/runs/`: a milestone predicted from other games is off 2 % (logistic) and 9 % (steel). From R23 on a game spends 17 % of the iron and 9 % of the copper its drills and furnaces could make. Not modelled: walking, crafting, building, fuel, power. It predicts only `replace_burners` so far (its part 3; another change needs its own), and the recorded games are of the order before the drill pairs, so only differences count.
- `-Record` writes the run like the replay's action log; `node tools/compare-record.js <replay.jsonl> <record.jsonl> [minutes] [window]` compares. The replay's log: `..\factorio-AIMod-backup-2026-11-30\tools\chain\speedruns\zaspar-1-59-actions.jsonl`. Seed 950356627 in 2.1 is not the replay's map (the generator changed: same water, other ore).
- Maps: runs use `--map-gen-seed` with default settings. A map exchange string carries settings across versions but not the generator, and `--test-scenario` takes none.
- Logs: `%TEMP%\aimod-headless\run-<seed>.log` / `unit.log` and `...\data\script-output\output.log`. Grep them; don't read them whole.
- CI (`.github/workflows/tests.yml`) runs the same script. On a Factorio version bump change `FACTORIO_VERSION` and `FACTORIO_SHA256` together.
- Watching the bot: `tools\run-gui.ps1` (through Steam; ask the user first).

API reference of the installed version: `C:\Program Files (x86)\Steam\steamapps\common\Factorio\doc-html\runtime-api.json` (large: Grep it; 2.1 differs from 2.0). Prototype numbers: `...\Factorio\data\base\prototypes\`.

**Planner** (`tools/planner/`): the plan of the base drawn without the game; it models what the mod does and nothing else. `node tools/planner/build-data.js` writes `data.js` (not in git) from the library, the order and `speedrun/maps.json` (seeds 1, 4, 42, 950356627); `index.html` is the `planner` entry of `.claude/launch.json`; `node tools/planner/check-maps.js [S W N E auto] [--mirror] [--seed s]` runs it without a page. `chip.js` mirrors `util/floorplan.lua`: keep them in step. `research.md` holds the notes on how speedrunners lay a base.

## Milestones and stages

The route is Zaspar's 1:59 speedrun: `STAGES.md` and `blueprints/milestones.lua` (replay minute, technologies, `need` = buildings the replay has by then).

| Milestone (replay minute) | Stages | The bot | Last games, seeds 4 / 1 / 42 / 950356627, min |
|---|---|---|---|
| `automation` (8.4) | R01–R12 | order; short of power, labs | 14.2 / 17.2 / 16.2 / 17.0 |
| `electric-mining-drill` (10.4) | R13–R21 | order; short of power, labs | 18.3 / 21.4 / 20.4 / 21.4 |
| `steel-processing` (18.8) | R22–R40 | order; short of power, labs | 35.9 / 37.5 / 38.7 / 42.1 |
| `logistic-science-pack` (27.1) | R41–R50 | order; short of power, labs | seed 4: 68.1 |
| `oil-gathering` (44.5) | R51–R75 | one stage of the mod's own; short of power, labs, science | not run |
| `chemical-science-pack` and later | R76–R174 | no order: oil, fluids, plastic, steel | – |

The first two rows are of 2026-12-06, the rest of 2026-12-08; seed 4 re-run after the cleanup of 2026-12-08: 12.8 / 17.0 / 35.9.

**Generated files**, never edited by hand: `tools/replay-stages.py` writes `STAGES.md`, `tools/replay-milestones.py` writes `blueprints/milestones.lua` (solver's Python, replay data in the backup folder). `blueprints/plan_blocks.lua` is the solver's block make-ups, read by the stage check; its generator is gone.

**The gate** (`tests/unit/stages_test.lua`): a milestone gets a build order only once nothing is missing for it, and the order has the buildings of `need` but for its `short` keys (`blueprints/stages.lua`). The report is in `unit.log`.

## Ratios (2.1)

Full work, no bonus. `util/ratios.lua` gives the single rates the plan counts flows by; the planner's `RATE`/`MW` repeat them.

| Ratio | Value |
|---|---|
| electric drills (0.5/s) to a lane of yellow belt (7.5/s) | 15 |
| stone furnaces (0.3125/s) to a lane | 24 |
| stone furnaces an electric / burner drill keeps busy | 1.6 / 0.8 |
| burner drills / furnaces a burner coal drill fuels | 6.7 / 11.1 |
| steam engines to a boiler; boilers to a pump | 2; 20 |
| electric coal drills to a boiler; electric drills to an engine | 0.9; 10 |
| cable to circuit machines; gear to red; green to red | 1.5; 0.1; 1.2 |

## Architecture

**Entry point.** `control.lua` requires and registers every class and exposes `AIMod.init_storage / setup_bot / tick_bot`; `setup_bot` creates a `ResourceManager` and a `GoalMachine` holding one `MilestoneGoalTask`. Tests call the same functions or wrap the mod's `on_tick`, so keep behaviour there.

**Classes and storage.** Classes are prototype tables (`X = Task:new()`). All bot state lives in `storage`. **Every class whose instances can end up in `storage` must be listed in `persistent_classes` in `control.lua`**; no functions in `storage`. The scenario test audits both.

**Goal machine.** A stack of tasks; each tick only the top one: popped if `achieved(args)`, else `tick(args)`. Sub-work is pushed on top (`pushSingle`, `pushStart`) and the parent re-ticked afterwards, so `tick` must re-plan from current state. `args = {player, machine}`.

**Build order** (`blueprints/orders.lua`, played by `MilestoneGoalTask`). Milestones, each with stages that build blueprints or research technologies (`id` = the stage of `STAGES.md`). One `StageTask` at a time: the first stage not through whose `needs` hold (`controllers/condition.lua`). It asks `MilestoneGoalTask.work`: upkeep rules, then one step. Stage fields:
- `research`: waits for a lab; goes to the `background` once the labs hold all its packs.
- `fill = {a, b}`, `fill_max`: a, b, a, b, ... until one finds no place; `optional`: no place is no failure.
- `remove = {names}`: takes those blueprints down first.
- `at` (game minutes): goes ahead of the rest once due, the running stage suspended (only R06).

A blueprint given up on is never retried, and "no place to build" drops every later entry of that name. A finished stage logs what stands against what should (`StageTask:check`).

**Who makes which task.**
- `BuildBlueprintTask` (one blueprint, from the spot to every building): `build_next`.
- `ResearchTask`: `research`, `research_topup`. `FeedMachineTask`: `feed_assemblers`.
- `FuelBuildingTask`: `refuel`. `CollectBlueprintOutputTask`: `empty_coal` and `BlueprintResourceSource`.
- `GatherResourceTask` ("have at least `qty` in the inventory"): any task that needs items; `ResourceManager`'s sources make the tasks that get them.
- `BuildBuildingTask` makes `ClearAreaTask` and `PlaceBuildingTask`.
- `LayBeltTask` (a belt along a path): `connect_belts`. `ConnectPowerTask` → `LayPolesTask`: `wire_poles`.
- `RebuildBlueprintTask` (taken down, built anew or for good): `rebuild_depleted`, `remove`, `replace_burners`.

**Rules** (`controllers/rules.lua`, one file each in `controllers/rules/`). A new decision of the bot gets a rule of its own; mechanics (walking, making room, retrying a spot) are not rules. A rule may have `when(player)`; `-Off` leaves rules out. Five run every tick from `tick_bot`: `jam_timeout` (drops what stood on top 10 minutes), `preempt` (urgent upkeep over whatever runs), `craft_wait` (upkeep while the character only waits for the craft queue), `pickup` (takes outputs within reach on the way), `precraft` (queues the next blueprints' buildings while the craft queue is empty). `stash_surplus` keeps slots free (a full inventory jams crafting).

**Getting items.** `ResourceManager:best_resource_source`: a placed blueprint holding it → a map entity dropping it → hand-crafting → a blueprint to fuel and wait on → a research trigger → hand smelting. Blueprints are built by the order only. A building another building of the blueprint is made of is crafted last (`craft_order`).

**What tasks need.** `needs(args)` decides what `MakeRoomTask` keeps and `WaitForOutputTask` fetches. **A new task that consumes items should implement it.**

**Blueprints.** Strings in `blueprints/library.lua` (sources `blueprints/src/*.json`, `node tools/blueprint.js encode|show`), read by `util/blueprint_string.lua`. The library holds what the order builds; the tests' own are in `tests/lib/fixtures.lua`.
- `sends`/`takes`: an open belt end or head; `connect_belts` joins them, and `findInLine` puts a taker right after an end. The tiles beside the ports stay free.
- `fed_by`: belongs to one blueprint, joined only to its end (the furnaces of a drill column).
- `partial = {min_drills=n}`: the drills go where they can, the rest of the blueprint must fit.
- `shared = <ore>`: stands against another's burner buildings (`RedScienceAtColumn` at an `IronColumn4`).
- The drill pair (`tools/make-smelter-pair.js`): two columns merged by a splitter, 24 furnaces. Needs logistics. The patches rarely hold its 18 drills; all 24 furnaces are built all the same.

**The plan of the base** (rule `floorplan`, nauvis; `util/site_map.lua`, `util/router.lua`, `util/floorplan.lua`, `controllers/floorplan.lua`). Computed once before anything is built (9-38 s: a pause at the start). Cells are the order's entries, nets are belts with flows; burners near the landing, drill columns on ore, power on the shore, then annealing; `Router` is A* with underground pairs and negotiated tiles. The planned ground is held (`Floorplan.covers`/`avoid`); a cell whose spot fails is replanned alone, else the bot's own search. Labs and other cells with no belt, ore or water are not planned. Of each ore only the patch nearest the landing is used through R21 (`C.FAR_*`; not mirrored in `chip.js`, not run in a game). The plan does not follow what the game did and has no cost for power.

**Burners make room** (rule `replace_burners`, user, 2026-12-08): a drill column fitting under 2/3 of its drills may stand on burner drills of its ore (and the red science against them). Not run in a game. `predict.js` says it **costs** time (logistic 7-23 min later on seed 1, 8-10 on 42 and 950356627), because research waits on the red machines taken down. Still on: not decided.

**Orientation** (`util/orientation.lua`): the whole base turned by quarters and/or mirrored (`storage.orientation`); a blueprint with a burner drill is never mirrored (its drop point is not symmetric). Smoke-run only.

**Walking.** `MoveToPointTask`: feelers, the game pathfinder, then a step aside and an 8-way wiggle before `Unreachable`. Probe path requests one at a time (several in a tick answer "no route"). Known: seed 950356627 wedges by the water at (-36.8, 61.4) in long runs.

**Scripted control state sticks.** `walking_state` / `mining_state` persist until changed, so tasks reset them.

## Tried and dropped

Measurements and code of before the cleanup: `git show refs/backup/pre-cleanup-2026-12-08:CLAUDE.md`.

- Hand-crafted red packs as a background stage: slower (the craft queue is first in, first out).
- R23 ahead of R22: steel 8-15 min later.
- A central mall block (gears, belts, pipes, circuits, inserters): starved of plates, logistic 59.9 against 55.1 min.
- Burners at the far edge of their patch: the opening ran short of coal, milestones 5 min late.
- Placing in lines (`build_in_lines`): replaced by the plan of the base, though steel was 5-10 min sooner with it on seeds 4 and 42.

## Factorio Lua specifics

- `require` resolves relative to the requiring file, then the mod root, then `core/lualib`; no `..`. `require 'util'` is the core library.
- With a full main inventory the character can't mine, and a finished hand-craft waits for a slot.
- The character mines what is selected; tree selection boxes overlap, so assign `player.selected` and check it took.
- A field of a task instance must not be named like a `Task` method (`needs`).
- A pump whose tile rules hold may fail `can_place_entity` for a tree: use `BuildBlueprintTask.pump_fits`.
- Logging: `Logger.makeLogger("Name")` → `log(msg, level)`.

## Tests

- `tests/lib/testing.lua` (`describe`/`it`, `T.eq/same/near/truthy/falsy`; `describe` bodies run before `game` exists), `fakes.lua` (a fake player; real prototypes and surfaces), `lab.lua` (an empty surface), `fixtures.lua`.
- A new test file goes into the `require` list of `tests/unit_runner.lua`.

## Not done yet

1. Scenarios past `logistic-science-pack` have not been run; their limits are guesses. Nothing builds towards `rocket` or `endless`.
2. No goal-level task "raise production of an item to a rate".
3. `oil-gathering` has only the mod's own stage; nothing follows it. `orders.lua` is hand-written and should be generated from the plan.
4. No "watch the power" rule; `take_automated` takes what a machine of ours holds (5 or more) and the rest is still hand-crafted; no blueprint makes inserters, so green science's are all hand work.
5. A stage's shortfall other than ore running out is not repaired.
6. The code's "stage" (`StageCheck`) should only mean a stage of `STAGES.md`.

Open questions: whether hand-crafting should fail the gate; defence outside `-Peaceful`; finding oil.

## Working notes

Keep this file short: what every session needs, not the history of measurements. Replies to the user are in Russian; code, commit messages, this file and `STAGES.md` in English. Earlier removed code: `refs/backup/pre-cleanup` (2026-11-30, also `..\factorio-AIMod-backup-2026-11-30`) and `refs/backup/pre-cleanup-2026-12-08`.
