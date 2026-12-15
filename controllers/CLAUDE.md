# The bot: goal machine, tasks, rules

The mod is control stage only (there is no `data.lua`) and targets Factorio 2.1 (`info.json`). A milestone is a check in `milestone.lua`; the splits panel (`SplitsGui`) shows its time.

**Entry point.** `control.lua` requires and registers every class and exposes `AIMod.init_storage / setup_bot / tick_bot`; `setup_bot` creates a `ResourceManager` and a `GoalMachine` holding one `MilestoneGoalTask`. Tests call the same functions or wrap the mod's `on_tick`, so keep behaviour there.

**Classes and storage.** Classes are prototype tables (`X = Task:new()`). All bot state lives in `storage`. **Every class whose instances can end up in `storage` must be listed in `persistent_classes` in `control.lua`**; no functions in `storage`. The scenario test audits both.

**Goal machine.** A stack of tasks; each tick only the top one: popped if `achieved(args)`, else `tick(args)`. Sub-work is pushed on top (`pushSingle`, `pushStart`) and the parent re-ticked afterwards, so `tick` must re-plan from current state. `args = {player, machine}`.

**Who makes which task.**
- `BuildBlueprintTask` (one blueprint, from the spot to every building): `build_next`. A building that didn't go up is placed again on its tile (`REPAIRS` rounds); only then is the blueprint taken up and put elsewhere.
- `ResearchTask`: `research`, `research_topup`. `FeedMachineTask`: `feed_assemblers`.
- `FuelBuildingTask`: `refuel`. `CollectBlueprintOutputTask`: `empty_coal` and `BlueprintResourceSource`.
- `GatherResourceTask` ("have at least `qty` in the inventory"): any task that needs items; `ResourceManager`'s sources make the tasks that get them.
- `BuildBuildingTask` makes `ClearAreaTask` and `PlaceBuildingTask`.
- `LayBeltTask` (a belt along a path, a splitter put into a standing line among its steps): `connect_belts`. `ConnectPowerTask` → `LayPolesTask`: `wire_poles`.
- `RebuildBlueprintTask` (taken down, built anew or for good): `rebuild_depleted`, `remove`, `replace_burners`.

**Rules** (`rules.lua`, one file each in `rules/`). A new decision of the bot gets a rule of its own; mechanics (walking, making room, retrying a spot) are not rules. A rule may have `when(player)`; `-Off` leaves rules out. Six run from `tick_bot`: `jam_timeout` (drops what stood on top 10 minutes), `preempt` (urgent upkeep over whatever runs), `craft_wait` (upkeep while the character only waits for the craft queue), `pickup` (takes outputs within reach on the way), `queue_research` (every 10 s queues what the labs can take, so they don't stand idle while the bot builds), `precraft` (queues the next blueprints' buildings while the craft queue is empty). `stash_surplus` keeps slots free (a full inventory jams crafting).

**What runs on an idle tick.** With nothing to build, the `step` rules are asked every tick, so a rule must not walk belts for each building: ask the cheap state first, and share one round's lookups (`ConnectBelts.fed`/`supplied` take a `seen` table). `feed_assemblers` without this took about 35 ms a tick at the end of the logistic stage (seed 4, 2026-12-10). Nor may it search the whole surface: `find_entities_filtered`/`count_entities_filtered` without an area go through every chunk, about 5 ms with the 3000 of that run (`wire_poles` counted the poles every tick for this; it is told of them instead, `WirePoles.changed`).

**What periodic checks cost** (seed 4, minutes 75-130 from a save, 2026-12-10, profilers in a scratch copy). One check shares its lookups (`ResearchTask`'s `seen`: the lines and whose machine is whose), `Pickup.sweep` asks `near` before `is_valid` (every building of a blueprint), `ConnectBelts.open` follows each sender's belts once, and the test samples `held` every 307 ticks. Together: scripts 217 to 90 s, the run from that save 279 to 144 s with every test line the same. A `ResearchTask:achieved` went from 0.18 to 0.04 s. Left: `preempt` 14 s, `ResearchTask:achieved` 11, walking 11, `pickup` 11. With no stage to run, `MilestoneGoalTask` rests `REST` ticks between upkeep passes and asks for the research every `SUPPLY_REST` (`meanwhile`): without it a done order ran every rule every tick, 28 ms (2026-12-11).

**Burners make room** (rule `replace_burners`, user, 2026-12-08): a drill column fitting under 2/3 of its drills may stand on burner drills of its ore (and the red science against them). Not run in a game. `predict.js` says it costs time (logistic 7-23 min later on seed 1, 8-10 on 42 and 950356627), because research waits on the red machines taken down.

**Getting items.** `ResourceManager:best_resource_source`: a placed blueprint holding it → a map entity dropping it → hand-crafting → a blueprint to fuel and wait on → a research trigger → hand smelting. Blueprints are built by the order only. A building another building of the blueprint is made of is crafted last (`craft_order`).

**What tasks need.** `needs(args)` decides what `MakeRoomTask` keeps and `WaitForOutputTask` fetches. **A new task that consumes items should implement it.**

**Walking.** `MoveToPointTask`: feelers, the game pathfinder, then a step aside and an 8-way wiggle before `Unreachable`. Probe path requests one at a time (several in a tick answer "no route"). Known: seed 950356627 wedges by the water at (-36.8, 61.4) in long runs.

## Factorio Lua specifics

- **Scripted control state sticks.** `walking_state` / `mining_state` persist until changed, so tasks reset them.
- `require` resolves relative to the requiring file, then the mod root, then `core/lualib`; no `..`. `require 'util'` is the core library.
- A prototype's `collision_box` is unturned: turn it with the building (`PlaceBuildingTask.box`). A turned boiler was never placed while this was missed.
- With a full main inventory the character can't mine, and a finished hand-craft waits for a slot.
- The character mines what is selected; tree selection boxes overlap, so assign `player.selected` and check it took.
- A field of a task instance must not be named like a `Task` method (`needs`).
- A pump whose tile rules hold may fail `can_place_entity` for a tree: use `BuildBlueprintTask.pump_fits`.
- Logging: `Logger.makeLogger("Name")` → `log(msg, level)`.
