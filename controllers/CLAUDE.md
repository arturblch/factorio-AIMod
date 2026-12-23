# The bot: goal machine, tasks, rules

The mod is control stage only (there is no `data.lua`) and targets Factorio 2.1 (`info.json`). A milestone is a check in `milestone.lua`; the splits panel (`SplitsGui`) shows its time.

**Entry point.** `control.lua` requires and registers every class and exposes `AIMod.init_storage / setup_bot / tick_bot`; `setup_bot` creates a `ResourceManager` and a `GoalMachine` holding one `MilestoneGoalTask`. Tests call the same functions or wrap the mod's `on_tick`, so keep behaviour there.

**Classes and storage.** Classes are prototype tables (`X = Task:new()`). All bot state lives in `storage`. **Every class whose instances can end up in `storage` must be listed in `persistent_classes` in `control.lua`**; no functions in `storage`. The scenario test audits both.

**Goal machine.** A stack of tasks; each tick only the top one: popped if `achieved(args)`, else `tick(args)`. Sub-work is pushed on top (`pushSingle`, `pushStart`) and the parent re-ticked afterwards, so `tick` must re-plan from current state. `args = {player, machine}`.

**Who makes which task.**
- `BuildBlueprintTask` (one blueprint, from the spot to every building): `build_next`. A building that didn't go up is placed again on its tile (`REPAIRS` rounds); only then is the blueprint taken up and put elsewhere. A partial one (a drill column) missing nothing but drills stays and does without them while `min_drills` stand (`leaveOut`, 2026-12-19: for 2 drills of 13 out of reach the pair of R44 went 233 tiles off, seed 950356627; with it oil came at 107.0 min against 116.9, one game each).
- `ResearchTask`: `research`, `research_topup`. `FeedMachineTask`: `feed_assemblers`.
- `FuelBuildingTask`: `refuel`. `CollectBlueprintOutputTask`: `empty_coal` and `BlueprintResourceSource`.
- `GatherResourceTask` ("have at least `qty` in the inventory"): any task that needs items; `ResourceManager`'s sources make the tasks that get them.
- `BuildBuildingTask` makes `ClearAreaTask` and `PlaceBuildingTask`.
- A drill column (`partial`) is built from outside its area, as its drills close cells: from the nearer side, past an end where that side is not free (`PlaceBuildingTask.sideSpot`, 2026-12-16). The area is as high as the drills alone (`BuildBlueprintTask.outside_of`): with the gathering belts below in it, the middle of a pair is out of reach.
- `LayBeltTask` (a belt along a path, a splitter put into a standing line among its steps): `connect_belts`. `ConnectPowerTask` → `LayPolesTask`: `wire_poles`.
- `GatherResourceTask` then `FeedMachineTask`: `stock_chests` (steel, plastic, sulfur into the chests the blue science lines work from; each a stack, refilled below a quarter) and `carry_packs` (the packs a blueprint leaves in a chest, the blue ones, into up to 16 labs, 20 or more at a time). Without them no blue pack was made or used however the order stood (2026-12-22). An input no belt, pipe or rule brings fails `tests/unit/chests_test.lua`.
- `RebuildBlueprintTask` (taken down, built anew or for good): `rebuild_depleted`, `remove`, `replace_burners`.

**Rules** (`rules.lua`, one file each in `rules/`). A new decision of the bot gets a rule of its own; mechanics (walking, making room, retrying a spot) are not rules. A rule may have `when(player)`; `-Off` leaves rules out. Six run from `tick_bot`: `jam_timeout` (drops what stood on top 10 minutes), `preempt` (urgent upkeep over whatever runs; all upkeep over a `ResearchTask`, which need not end, once it has waited 2 minutes, 2026-12-23), `craft_wait` (upkeep while the character only waits for the craft queue), `pickup` (takes outputs within reach on the way), `queue_research` (every 10 s queues what the labs can take, so they don't stand idle while the bot builds; the queue is kept in the order of the phases, `spare` technologies last, 2026-12-22), `precraft` (queues the next blueprints' buildings while the craft queue is empty). `stash_surplus` keeps slots free (a full inventory jams crafting).

**What runs on an idle tick.** With nothing to build, the `step` rules are asked every tick, so a rule must not walk belts for each building: ask the cheap state first, and share one round's lookups (`ConnectBelts.fed`/`supplied` take a `seen` table). `feed_assemblers` without this took about 35 ms a tick at the end of the logistic stage (seed 4, 2026-12-10). Nor may it search the whole surface: `find_entities_filtered`/`count_entities_filtered` without an area go through every chunk, about 5 ms with the 3000 of that run (`wire_poles` counted the poles every tick for this; it is told of them instead, `WirePoles.changed`).

**What periodic checks cost** (seed 4, minutes 75-130 from a save, 2026-12-10, profilers in a scratch copy). One check shares its lookups (`ResearchTask`'s `seen`: the lines and whose machine is whose), `Pickup.sweep` asks `near` before `is_valid` (every building of a blueprint), `ConnectBelts.open` follows each sender's belts once, and the test samples `held` every 307 ticks. Together: scripts 217 to 90 s, the run from that save 279 to 144 s with every test line the same. A `ResearchTask:achieved` went from 0.18 to 0.04 s. Left: `preempt` 14 s, `ResearchTask:achieved` 11, walking 11, `pickup` 11. With no stage to run, `MilestoneGoalTask` rests `REST` ticks between upkeep passes and asks for the research every `SUPPLY_REST` (`meanwhile`): without it a done order ran every rule every tick, 28 ms (2026-12-11).

**Burners make room** (rule `replace_burners`, user, 2026-12-08): a drill column fitting under 2/3 of its drills may stand on burner drills of its ore (and the red science against them). What may go (`BuildBlueprintTask:burners`) includes columns out of ore that `rebuild_depleted` has not got to, and the red science left where a column was moved away (2026-12-19): passed by, a pole of that science kept the pair of R44 off its spot and the green science without iron (seed 4, 2026-12-18). A take-down for good walks even to what an earlier walk marked unreachable (`RebuildBlueprintTask:approach`, 2026-12-19): not walked to, a burner drill stopped the same pair in the next game; with both seed 4 reaches oil at 105.5 min. `predict.js` says it costs time (logistic 7-23 min later on seed 1, 8-10 on 42 and 950356627), because research waits on the red machines taken down.

**Getting items.** `ResourceManager:best_resource_source`: a placed blueprint holding it → a map entity dropping it → hand-crafting → a blueprint to fuel and wait on → a research trigger → hand smelting. Blueprints are built by the order only. A building another building of the blueprint is made of is crafted last (`craft_order`). A line's furnaces (an inserter takes their plates) are `stock`, not `outputs` (2026-12-20): a furnace holding `Blueprint.STOCK_LEAST` (10) or more is a source to take from, never one to wait at (`onlyStock`); `Pickup`, the stage check and the rates read `outputs` only.

**What tasks need.** `needs(args)` decides what `MakeRoomTask` keeps and `WaitForOutputTask` fetches. **A new task that consumes items should implement it.**

**Walking.** `MoveToPointTask`: feelers, the game pathfinder, then a way out found on a 0.1-tile grid (`squeeze_out`), a step aside and an 8-way wiggle before `Unreachable`. Steering slips through gaps the pathfinder does not see: steam engines 3 tiles apart leave a 0.5-tile slit (collision box 2.5 high, the character's 0.4), boilers 0.42. Seed 4 (2026-12-18) stood 20 minutes in such a slit of a power row, shut at its end by a chest of `MiniMallGears` (STALLED at 42.7 min); with `squeeze_out` the same game reaches steel at 48.7 min. The way out ends only where the open ground goes on for `SQUEEZE_ON` tiles (2026-12-23): in the gap between the machines of an `AdvCircuitLine` it ended in the gap's own open middle, and the bot stood there from minute 211 on. Probe path requests one at a time (several in a tick answer "no route"). Known: seed 950356627 wedges by the water at (-36.8, 61.4) in long runs.

## Factorio Lua specifics

- **Scripted control state sticks.** `walking_state` / `mining_state` persist until changed, so tasks reset them.
- `require` resolves relative to the requiring file, then the mod root, then `core/lualib`; no `..`. `require 'util'` is the core library.
- A prototype's `collision_box` is unturned: turn it with the building (`PlaceBuildingTask.box`). A turned boiler was never placed while this was missed.
- With the map open (controller `remote`) `player.character` is there but `get_main_inventory()` is nil: ask `AIMod.can_act` (the bot waits, 2026-12-22; before, opening the map crashed the mod).
- With a full main inventory the character can't mine, and a finished hand-craft waits for a slot.
- The character mines what is selected; tree selection boxes overlap, so assign `player.selected` and check it took.
- A field of a task instance must not be named like a `Task` method (`needs`).
- An offshore pump right against a chemical plant gives it no water: a pipe between them (`SulfurPlant`, 2026-12-22).
- A pump whose tile rules hold may fail `can_place_entity` for a tree: use `BuildBlueprintTask.pump_fits`.
- Logging: `Logger.makeLogger("Name")` → `log(msg, level)`.
