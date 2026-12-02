# CLAUDE.md

AIMod is a Factorio mod (Lua, control stage only — there is no `data.lua`) whose bot plays the game for the player: walking, mining, crafting, placing blueprints and researching. It targets **Factorio 2.1** (`info.json`); the local install is Steam Factorio without Space Age.

**Priority (user, 2026-12-01):** the right sequence of actions. Speed comes later.

## Terms

| Term | Meaning |
|---|---|
| **Scenario** | what a run is given and judged by: a goal, a time limit, the map seed |
| **Milestone** | one technology that has to be researched. Reached or not — never summed or averaged |
| **Stage** | a numbered row of the plan, `R01`..`R109` in `STAGES.md`: a build, hand work or research. The user refers to stages by number |
| **Task** | a unit of work the goal machine executes |
| **Build order** | the sequence that leads through the milestones |
| **Rule** | how the bot behaves meanwhile (carrying, refuelling, hand-crafting) |
| **Blueprint** | a layout the bot can place, as in the game. The code still calls it a "module" (`BuildModuleTask`, `BaseModule`, `controllers/modules/`) |
| **Block** | the solver's unit in its plan: machine counts and rates, not a layout |

The code's "stage" (`blueprints/stages.lua`, `util/stage_check.lua`) is the group of rows leading to one milestone.

## Target design (user, 2026-12-01)

What to build towards. The code does not do this yet: see "Not done yet".

- **Scenario.** One goal: given milestone(s), the rocket, or endless development. Its time limit belongs to the scenario. It fails if the goal isn't reached in time or the bot stalls. Run one seed first, to see that it doesn't hang; several seeds only where a case calls for it.
- **Goal machine** works through goal-level tasks: raise production of an item to a rate, build a block of buildings for later production, start a research, connect blocks into a network, and so on. Walking, mining and crafting are how those get done.
- **Build order** is one sequence, a chain of milestones and what leads to each. It holds no base upkeep ("top the furnaces up to 20 coal" doesn't belong there). The speedrun plan it follows is chosen by an argument, not by another order.
- **Rules** decide behaviour: what to carry where and how, how often to refuel, what is still worth hand-crafting once it is automated. A rule knows when it switches on and what it hands over to: burner coal drills are serviced until electric drills stand, then the rule becomes "watch the power".

## Running and testing

No build step. The mod is loaded straight from this folder through a junction `%APPDATA%\Factorio\mods\AIMod` → repo (the folder Factorio sees must be named `AIMod`).

All automated runs are headless, via `tools/run-headless.ps1` (the Steam build won't start its GUI outside Steam, and a Steam launch with a custom `--config` risks Steam Cloud overwriting the user's `player-data.json`). It copies the mod to `%TEMP%\aimod-headless` (never touching `%APPDATA%\Factorio`), appends a test entry point to the copy's `control.lua`, enables only `base` and `AIMod` and runs `factorio --test-scenario AIMod/AIPlay` — headless **with a real player**. Windows PowerShell 5.1 with the Steam build by default; PowerShell 7 on Linux with `-Factorio <dir>/factorio/bin/x64/factorio` (or `FACTORIO`).

Unit tests, a few seconds (to focus on one file, temporarily trim the `require` list in `tests/unit_runner.lua`):

```powershell
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Unit -Brief
```

A scenario run, here 15 minutes of game time on one seed:

```powershell
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Peaceful -Seed 4 -Ticks 54060 -Brief
```

- `-Order <name>` picks a build order (default `AIMod.DEFAULT_ORDER`), `-Off "hand_smelt,pickup"` leaves rules out.
- A run ends when the order is through and researched, or at `-Ticks`. It fails if the bot gave up on something, the character died or the storage audit finds a problem — **not** for an unreached milestone: read the per-milestone minutes (`-` is not reached); ignore the summed totals.
- Runs are deterministic, but one change shifts the whole game: between two runs only the first difference has a clear cause.
- Logs: `%TEMP%\aimod-headless\run-<seed>.log` / `unit.log` and the bot's log `...\data\script-output\output.log` (last seed only). Grep them; don't read them whole.
- CI (`.github/workflows/tests.yml`) runs the same script on every push. On a Factorio version bump change `FACTORIO_VERSION` and `FACTORIO_SHA256` together.
- Watching the bot: `tools\run-gui.ps1` (through Steam, a profile of its own; ask the user first — it opens a window and shows them as in game).

API reference matching the installed version: `C:\Program Files (x86)\Steam\steamapps\common\Factorio\doc-html\runtime-api.json` (large: Grep it). Check it rather than memory — 2.1 differs from 2.0 (e.g. `recipe.has_category()`, `defines.inventory.crafter_input`). Prototype numbers are in `...\Factorio\data\base\prototypes\`.

## Milestones and stages

The plan is factorio_solver's (the neighbouring project) schedule for the blocks of Zaspar's 1:59 speedrun; the milestones are the researches it has to finish. `STAGES.md` is its table of stages. "Bot has" is what the stage check says (2026-12-01); "Reached" is a game from the landing with the current order.

| Milestone (plan minute) | Stages | What the stages do | Packs | Bot has | Reached |
|---|---|---|---|---|---|
| `automation` (10.6) | R01–R26 | burner drills and furnaces, rocks by hand, first steam and labs | 10 R | order `replay`, short of power | seed 4 only (11.8 min); not within 15 min on 1, 42, 1234567, 950356627 |
| `electric-mining-drill` (16.0) | R27–R32 | red science, more steam, circuits, belts | 25 R | `replay`, short of power | not within 15 min; not run longer |
| `steel-processing` (31.4) | R33–R48 | early smelting, first electric drills, stone and coal mines | 120 R | `replay`, short of power | not run |
| `logistic-science-pack` (35.7) | R49–R52 | brick smelting, electric copper drills | 75 R | `replay`, short of power | not run |
| `oil-gathering` (56.3) | R53–R70 | big mines and smelters, steel, green science, power plant, labs | 745 R, 685 G | order `oil`, short of power, labs (8 of 63) and science machines | not run |
| `chemical-science-pack` (66.4) | R71–R77 | oil refining, more smelting and power | 955 R+G | no order: the crude oil trigger | no |
| `processing-unit` (89.4) | R78–R91 | plastic, red circuits, sulfur, blue science | 1900 R+G, 1100 B | no order: engines, plastic, steel, sulfur, fluids | no |
| `utility-science-pack` (94.9) | R92–R96 | blue circuits, low density structures | 525 R+G, 450 B | no order | no |
| `rocket-fuel` (99.0) | R97–R100 | purple and yellow science | 450 R+G, 300 B | no order | no |
| `rocket-silo` (128.5) | R101–R104 | rocket fuel | 2595 R+G, 1825 B, 1675 P, 1000 Y | no order | no |
| rocket launch (133.5) | R105–R109 | silo, 100 rocket parts, launch | – | not a milestone in the mod | no |

- Evidence: `.claude/runs/replay-15min.txt`. An earlier `oil` order on the mod's own blueprints, since replaced, reached the first five milestones on seeds 1, 4, 42, 1234567 (`oil-landing.txt`), so the research and green science code works in a real game.
- Of the plan's 97 blocks up to `rocket-silo` the bot can build 22 (burner drills). The rest need belts between blocks (75), fast belts (27), fluids (12). The bot has nothing that carries items between blueprints: the first thing to add.
- Layouts could come from the replay's save (`tools/save-entities.ps1`, `tools/solver-blocks.js`; dump in `.claude/runs/`), but a cluster cut that way is no blueprint: it takes from and gives to what is outside it.

**Generated files**, never edited by hand: `tools/solver-milestones.py` writes `blueprints/milestones.lua` (minute, technologies, blocks, `need` = the buildings standing by then) and `blueprints/plan_blocks.lua`; `tools/solver-stages.py` writes `STAGES.md`. Both run with the solver's Python and need the replay data in `..\factorio-AIMod-backup-2026-11-30`.

**The gate** (`tests/unit/stages_test.lua`, so CI too): a milestone gets a build order only once nothing is missing for it, and the order has the buildings of `need` but for its `short` keys (`blueprints/stages.lua`). `-Unit` without `-Brief` prints the report per milestone.

## Architecture

**Entry point.** `control.lua` requires and registers every class and exposes `AIMod.init_storage / setup_bot / tick_bot`; `on_player_created` → `setup_bot` creates a `ResourceManager` and a `GoalMachine` holding one `BuildOrderTask{order = AIMod.DEFAULT_ORDER}`. Tests call the same functions or wrap the mod's `on_tick`, so keep behaviour there rather than in the event closures.

**Classes and storage.** Classes are prototype tables (`X = Task:new()`, instances via `X:new{...}`). All bot state lives in `storage`, so instances are saved with the map. **Every class whose instances can end up in `storage` must be listed in `persistent_classes` in `control.lua`**, otherwise after loading a save the objects have no methods and the bot crashes. No functions may be stored in `storage`. The scenario test audits both.

**Goal machine.** A stack of tasks. Each tick it checks only the top task: if `achieved(args)` it is popped (nothing else runs that tick), else `tick(args)` runs. A task asks for sub-work by pushing tasks on top (`pushSingle`, `pushStart({a, b})` = a then b), and is re-ticked when they are done — so a parent's `tick` must be safe to call repeatedly and re-plan from current state. `args = {player, machine}`.

**Build order** (`controllers/tasks/build_order_task.lua`, data in `blueprints/orders.lua`). Each time it is on top: the upkeep rules, then one step — the next research while something is due (unless a science blueprint still ahead in the order would make its packs), else the first entry not started whose buildings can be crafted; with none, the science machines are topped up. A blueprint given up on is never retried, and "no place to build" drops every later entry of that name. The default order is `replay`; the others in the file are to be removed.

**Rules** (`controllers/rules.lua`). Named decisions: upkeep and step rules `BuildOrderTask` asks in list order, switches asked where the behaviour lives. `blueprints/rule_sets.lua` says which are on, an order naming its set. A new decision of the bot gets a rule, listed in every set. Mechanics (walking, making room, retrying a spot) are not rules.

**Getting items.** `GatherResourceTask{type, qty}` means "have at least `qty` in the main inventory" (a total, not a delta). `ResourceManager:best_resource_source` picks: a placed blueprint holding it → the nearest map entity dropping it → hand-crafting → a placed blueprint to fuel and wait on → a research trigger → hand smelting. Blueprints are built by the order only. `CraftRecipeTask` expands intermediates (`util/recipes.lua`) and gathers only raw items. `util/pickup.lua` takes outputs within reach on the way.

**What tasks need.** `needs(args)` (`{name = total}`; `GoalMachine:needs` takes the largest total per item) decides what `MakeRoomTask` keeps and what `WaitForOutputTask` fetches meanwhile. **A new task that consumes items should implement it.**

**Blueprints.** `blueprints/library.lua` lists them as blueprint strings (sources in `blueprints/src/*.json`, `node tools/blueprint.js encode|show`); `util/blueprint.lua` turns a string into geometry, buildings, fuel inputs and outputs; `BuildModuleTask` finds a spot (on ore, by water, or in wire reach of our poles), crafts, builds, registers. The reader also understands belts and chests the bot fills; the bot no longer fuels chests, so a blueprint with a `chest` input would not work.

**Research.** Packs of one research are counted by lab groups joined by inserters (`ResearchTask.grouped`): a unit needs every pack in one group.

**Walking.** `MoveToPointTask`: feelers, then the game pathfinder (answers in `storage.path_results`), then `Unreachable`.

**Scripted control state sticks.** A `walking_state` or `mining_state` set by script persists until changed, so tasks reset it when they finish.

## Factorio Lua specifics

- `require` resolves relative to the requiring file first, then the mod root, then `core/lualib`; `..` is not allowed. `require 'util'` loads the core library, `require 'util/logger'` the repo file.
- With a full main inventory the character can't mine, a huge rock is only mined when all its products fit, and a finished hand-craft waits for a slot. Mining, collecting and crafting tasks check room first and push `MakeRoomTask`.
- The character mines whatever is selected; selecting by position is ambiguous (tree selection boxes overlap), so `MineEntityTask` assigns `player.selected` and checks it took.
- Logging: `Logger.makeLogger("Name")` → `log(msg, level)`; `Logger.LEVEL` filters.

## Tests

- `tests/lib/testing.lua` — `describe`/`it`/`before_each`, `T.eq/same/near/truthy/falsy`. `describe` bodies run at load time, before `game` exists.
- `tests/lib/fakes.lua` — a fake player recording what the bot did; recipes, prototypes and surfaces are real.
- `tests/lib/lab.lua` — an empty surface (`Lab.reset()`, `Lab.ore`, `Lab.patch`, `Lab.water`, `Lab.entity`).
- A new test file must be added to the `require` list in `tests/unit_runner.lua`.

## Not done yet

Code still to be brought in line with "Target design" (2026-12-01). Remove a line when it is done.

1. Scenarios: goal and time limit per scenario, failing when the goal isn't reached or the bot stalls (the stall stop now exists only in the opening test — move it out before deleting that); no summed milestone totals.
2. One build order: drop the other orders, blueprints only they use, the `opening` rule set and `tools/run-orders.sh`; the speedrun plan as an argument.
3. Delete the opening test (`tests/opening.lua`, `tests/unit/opening_test.lua`, `tools/speedrun-opening.js`, its part of `tests/scenario_test.lua`).
4. Drop the flags `-CursorNoise`, `-FullInventory`, `-Full` and their CI jobs; brief output by default instead of `-Brief`.
5. Rename modules to blueprints, and the code's "stage" so that it only means a row of `STAGES.md`.
6. Goal-level tasks; the build order as a chain of milestones with upkeep moved into rules; rules that switch themselves on and hand over.

Open questions: whether hand-crafting should fail the gate too; defence outside `-Peaceful`; finding oil.

## Working notes

Keep this file short: what every session needs. Replies to the user are in Russian; code, commit messages, this file and `STAGES.md` in English. The planner removed on 2026-11-30 is in the ref `refs/backup/pre-cleanup` and in `..\factorio-AIMod-backup-2026-11-30`.
