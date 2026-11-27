# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository. It holds only what every session needs; the details live in `docs/` and are read on demand (see "Where the details are").

AIMod is a Factorio mod (Lua, control stage only — there is no `data.lua`) whose bot plays the game for the player: it builds small production "modules" by mining, crafting, walking and placing buildings. It targets **Factorio 2.1** (`info.json`: `factorio_version` 2.1, `base >= 2.1`); the local install is Steam Factorio 2.1.24 without Space Age.

## Where the details are

Read only the section you need (Grep the heading, or Read with an offset), never whole files:

| File | What is in it | Read when |
|---|---|---|
| `docs/architecture.md` | Getting items (resource sources), what tasks need, waiting for a module, goals and the growth planner (strategy, tactics, economy model, calibration), modules and blueprints, electricity and research, evaluation and time budget, walking | changing that subsystem |
| `docs/testing.md` | every flag of `run-headless.ps1` and what runs print, growth-run comparison (`Evaluation.better`), CI jobs, windowed run, the chain model `tools/chain-model.js` | running anything beyond the two commands below, CI, the chain model |
| `PLAN.md` (git-ignored, Russian) | rules for taking an item, where we are, the queue, the status table, open items | strategy work: read the head and the table, then the item (Grep `^\*\*N\.M `) |
| `PLAN-archive.md` (git-ignored) | finished items, merged PRs, speedrun reviews, the journal | only for a specific item or review |
| `PR_NOTES.md` / `PR_NOTES-archive.md` (git-ignored) | notes for open PRs / merged ones | writing a PR description |

## Running and testing

There is no build step. The mod is loaded straight from this folder through a junction `%APPDATA%\Factorio\mods\AIMod` → repo (the folder Factorio sees must be named `AIMod`, matching `info.json` and the `__AIMod__/` paths).

All automated runs are headless, via `tools/run-headless.ps1` (the Steam build won't start its GUI outside Steam, and a Steam launch with a custom `--config` risks Steam Cloud overwriting the user's `player-data.json`). It copies the repo's mod files to `%TEMP%\aimod-headless` (never touching `%APPDATA%\Factorio`), appends a test entry point to the copy's `control.lua`, enables only `base` and `AIMod` and runs `factorio --test-scenario AIMod/AIPlay` — headless **with a real player**. Windows PowerShell 5.1 with the Steam build by default; PowerShell 7 on Linux with `-Factorio <dir>/factorio/bin/x64/factorio` (or `FACTORIO`).

```bash
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Unit -Brief
```
Unit tests (`tests/unit_runner.lua`): a few seconds. No per-test filter: to focus on one file, temporarily trim the `require` list in `tests/unit_runner.lua`.

```bash
powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Seed "1,4,42,1234567" -Brief
```
Scenario runs (`tests/scenario_test.lua`): the bot plays AIPlay on each seed until "Completed goals" or `-Ticks` (default 36000); exit code 1 if a seed fails, gives up on a module, the character dies, or the storage audit finds a problem. Always pass `-Brief` unless you need the snapshots: without it the output is huge. Other flags (`-CursorNoise`, `-FullInventory`, `-Goals`, `-Grow`, `-Peaceful`, `-Score`, `-Modules`, `-Full`) are in `docs/testing.md`. The regression set is 28 seeds: `1,2,4,6,7,8,10,12,42,1009,2018,2024,3027,4036,5045,6054,7063,8072,9081,10090,11099,12108,13117,14126,15135,31337,987654,1234567`; the run ends with "N of M seeds completed, T ticks in total" — the number `PLAN.md` compares against its baseline. Growth runs (`-Grow -Peaceful`, seeds 1, 4, 42, 1234567) are compared by the evaluation, not by ticks.

CI (`.github/workflows/tests.yml`) runs the same script on every push to a branch of `arturblch/factorio-AIMod`; results without signing in: `https://api.github.com/repos/arturblch/factorio-AIMod/actions/runs`. On a Factorio version bump, change `FACTORIO_VERSION` and `FACTORIO_SHA256` together.

Logs: `%TEMP%\aimod-headless\run-<seed>.log` / `unit.log` (Factorio stdout), and the bot's log `...\data\script-output\output.log` (only the last seed's run). Grep them; don't read them whole.

A windowed run is possible only through Steam and only after asking the user (`docs/testing.md`). Neither test mode nor `--benchmark` can save a game, so save/load is covered by the storage audit in `scenario_test.lua`.

API reference matching the installed version: `C:\Program Files (x86)\Steam\steamapps\common\Factorio\doc-html\runtime-api.json` (large: Grep it for the member you need). Check it rather than memory — 2.1 differs from 2.0 in places this code touches (e.g. `recipe.has_category()` instead of `recipe.category`, `defines.inventory.crafter_input` instead of `furnace_source`). Prototype numbers are in `C:\Program Files (x86)\Steam\steamapps\common\Factorio\data\base\prototypes\` (`entity\mining-drill.lua`, `entity\entities.lua`, `recipe.lua`, `technology.lua`). Guides and blueprints for 1.x get the start of the tech tree wrong for 2.1: steam power, electronics and the red pack come from triggers, the electric mining drill costs 25 red packs, the rocket control unit is gone and several technologies were renamed (`advanced-circuit`, `processing-unit`, `research-speed-N`).

## Architecture (core)

**Entry point and lifecycle.** `control.lua` requires every class, registers them, and exposes `AIMod.init_storage / setup_bot / tick_bot`. `on_player_created` → `setup_bot` creates a `ResourceManager` and a `GoalMachine` seeded with `AIMod.default_goals()` (10 iron plates/min, then 20 coal/min, then `GrowthTask`); `on_tick` → `tick_bot` for every player that has a character. The test entry points call the same `AIMod.*` functions or wrap the mod's `on_tick` (`script.get_event_handler`), so keep behaviour there rather than in the event closures.

**Classes and storage.** Classes are prototype tables (`X = Task:new()`, instances via `X:new{...}`, `self.__index = self` set lazily). All bot state lives in `storage` (`goal_machines`, `resource_managers`, `unreachable`, `path_results`, `failed_goals`, `hand_furnaces`, ...), so instances are saved with the map. **Every class whose instances can end up in `storage` must be listed in `persistent_classes` in `control.lua`** (it calls `script.register_metatable` and sets `__index` up front); otherwise after loading a save the objects have no methods and the bot crashes. No functions may be stored in `storage`. `scenario_test.lua` audits both.

**Goal machine.** `GoalMachine` is a stack (linked list) of tasks. Each tick it checks only the top task: if `achieved(args)` it is popped (nothing else runs that tick), else `tick(args)` runs. A task asks for sub-work by pushing tasks on top (`pushSingle`, `pushStart({a, b})` = a then b), and is re-ticked when they are done — so a parent's `tick` must be safe to call repeatedly and re-plan from current state. `args = {player, machine}`; tasks call `LuaControl` methods on `player` directly.

**Getting items.** `GatherResourceTask{type, qty}` means "have at least `qty` in the main inventory" (`qty` is a total, not a delta — the same for `MineResourceTask` and `CollectModuleOutputTask`). `ResourceManager:best_resource_source` picks: a module holding it → the nearest map entity dropping it → hand-crafting → a module to fuel and wait on → a research trigger → building a module → hand smelting. `CraftRecipeTask` expands intermediates (`util/recipes.lua`) and gathers only raw items (`background = true` for module buildings). Details: `docs/architecture.md`.

**What tasks need.** Tasks report what they still want in the inventory via `needs(args)` (`{name = total}`; `GoalMachine:needs` takes the largest total per item over the stack). It decides what `MakeRoomTask` keeps when the inventory is full and what `WaitForOutputTask` fetches meanwhile. **A new task that will consume items should implement `needs`.**

**Subsystems, one line each** (details in `docs/architecture.md`):
- Goals and growth — `controllers/tasks/growth_task.lua`, `util/strategy.lua`, `util/economy.lua`, `controllers/tasks/plan_task.lua`, `util/calibration.lua`: production goals, then `GrowthTask` (upkeep rounds, then a beam search over candidate modules on an event model, then electricity and research).
- Modules — `blueprints/library.lua`, `util/blueprint.lua`, `controllers/modules/`: modules are data read from blueprint strings (`blueprints/src/*.json`); `BuildModuleTask` finds a spot, crafts, builds, registers.
- Electricity and research — `util/power.lua`, `controllers/tasks/power_line_task.lua`, `ResearchTask`, `ResearchTriggerTask`.
- Evaluation — `util/evaluation.lua`, `util/time_budget.lua`, `util/supply_chain.lua`, `util/bottleneck.lua`.
- Walking — `MoveToPointTask` (feelers, then the game pathfinder via `storage.path_results`, then `Unreachable`).

**Scripted control state sticks.** A `walking_state` or `mining_state` set by script persists until changed (a real player's input does not reset it in headless runs). Tasks therefore reset it when they finish (`MoveToPointTask`, `MineResourceTask`, `MineEntityTask` do this in `achieved`). Prefer testing with the real player.

**Unused code.** `controllers/tasks/pathfindToPointTask.lua` and `util/pathfinding_fringe.lua` are an unfinished A* from the original author; nothing calls them.

## Factorio Lua specifics

- `require` resolves relative to the requiring file first, then the mod root, then `core/lualib`; `..` is not allowed. `require 'util'` therefore loads the core `util` library (this repo's `util/` is a folder), while `require 'util/logger'` loads the repo file.
- Use `storage`, `helpers.write_file`, `prototypes.entity[...]`, `defines.inventory.character_main` (2.x names).
- With a full main inventory the character can't mine: the mining bar keeps filling and nothing is mined or dropped. An entity with several products (a huge rock: stone and coal) is only mined when all of them fit at once. A hand-craft takes its ingredients when queued, and a finished craft waits until its product has a slot, stalling the whole queue. Mining, collecting and crafting tasks check room first (`Inventories.has_room_for` / `has_room_for_all`) and push `MakeRoomTask`.
- The character mines whatever is selected (`mining_state` only says *that* it mines). Selecting by position (`update_selected_entity`) is ambiguous: tree selection boxes are tall and overlap. `MineEntityTask` therefore assigns `player.selected = entity` and checks it took before mining.
- Logging goes through `Logger.makeLogger("Name")` → `log(msg, level)`; `Logger.LEVEL` in `util/logger.lua` filters (DEBUG logs every steering step).

## Tests

- `tests/lib/testing.lua` — minimal `describe`/`it`/`before_each` with `T.eq/same/near/truthy/falsy`. `describe` bodies run when the file is loaded, before `game` exists: create anything that touches the game inside `it`/`before_each`.
- `tests/lib/fakes.lua` — a fake player/inventory that records what the bot did (`printed`, `crafted`, `mined`, `walking_state`...) and a fake pathfinding surface; recipes, prototypes and surfaces are real.
- `tests/lib/lab.lua` — a separate surface with no ore, trees, cliffs or enemies; `Lab.reset()` flattens the area to grass and tests place exactly what they need (`Lab.ore`, `Lab.patch`, `Lab.water`, `Lab.entity`).
- `tests/unit/planner_test.lua`, `strategy_test.lua`, `chain_sequence_test.lua` pin down the planner (the last one: the chosen order must reach 90 % of the best of all 256 orders at 30 minutes).
- A new test file must be added to the `require` list in `tests/unit_runner.lua` (Factorio cannot list directories). Shared storage keys are reset in `T.global_before` there.

## Working notes

`PR_NOTES.md` (git-ignored) holds the running notes for pull request descriptions — what changed, why, how it was verified, known limitations. Keep it updated as changes are made; once a PR is merged, move its section to `PR_NOTES-archive.md`.

`PLAN.md` (git-ignored, in Russian) is the bot's development plan shared by all sessions of this project: rules for taking an item, the current baseline, the queue, a status table and the open items. Read its head and table before starting strategy work (not the whole file). Mark an item "в работе" before working on it and "готово" when done, then move its details to `PLAN-archive.md`. A session in a worktree edits the one copy in the main checkout, `C:\Users\anna pc\Documents\projects\factorio-AIMod\PLAN.md` (and `PLAN-archive.md` there), not a copy of its own.

When this file and `docs/` describe the code, keep them short: a new mechanism gets a line here only if every session must know it (an invariant that breaks saves, a trap of the API); everything else goes into its section of `docs/architecture.md` or `docs/testing.md`.
