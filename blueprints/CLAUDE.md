# Build order and blueprints

## Build order

`orders.lua`, played by `MilestoneGoalTask`. Milestones, each with stages that build blueprints or research technologies (`id` = the stage of `STAGES.md`). One `StageTask` at a time: the first stage not through whose `needs` hold (`controllers/condition.lua`). It asks `MilestoneGoalTask.work`: upkeep rules, then one step. Stage fields:
- `research`: waits for a lab; goes to the `background` once the labs hold all its packs.
- `fill = {a, b}`, `fill_max`: a, b, a, b, ... until one finds no place; `optional`: no place is no failure.
- `remove = {names}`: takes those blueprints down first.
- `at` (game minutes): goes ahead of the rest once due, the running stage suspended (only R06).

A blueprint given up on is never retried, and "no place to build" drops every later entry of that name. A finished stage logs what stands against what should (`StageTask:check`).

The stage check's report (what every milestone still lacks) is in `unit.log`.

## Blueprints

Strings in `library.lua` (sources `src/*.json`, `node tools/blueprint.js encode|show`), read by `util/blueprint_string.lua`. The library holds what the order builds; the tests' own are in `tests/lib/fixtures.lua`.
- `sends`/`takes`: an open belt end or head; `connect_belts` joins them, and `findInLine` puts a taker right after an end. The tiles beside the ports stay free.
- A port is `{index, item, kind="in"|"out", carrier="belt", lane}`; the library entry only names the items (`takes`/`sends`, `lanes = {item = "right"}` to put an item on one lane), the parser finds the belts and checks them. `Blueprint:portRate(kind, item)` is what the port moves at full work, from the machines (assemblers take as fast as the machines after them; furnaces make plates; nil when unknown). `ConnectBelts.budget` sets each line's makers against its takers' demand: `held` prints it as `plates ...`, the stage check warns `Belt supply short`. Only belt ports are acted on; a pipe port (fluids) is to be added in `util/blueprint_string.lua` next to the belt ones, with its own carrier.
- Two items may share one belt end or head when each has a lane of its own (`lanes = {inserter = "left", ["transport-belt"] = "right"}`: `PreGreenScience` → `GreenScience` → `ScienceStation`): the parser gives each a port at the same tile, the plan and `connect_belts` make one line for both. A planned line whose other end is a slot of a finished stage that was never built is dropped when the stage ends (`Floorplan.release_unbuilt`): R49's copper line was planned but the fill found no place, and `PreGreenScience` waited on it for good.
- `PackStation` (`src/pack-station.json`, made by a script, not by hand): a long-handed inserter takes iron over the copper belt, and `ResearchTask.groups` follows a pack belt (machine → inserter → belt → inserters → labs) as one group. The order in which a blueprint lists `takes` changes the plan (the offline planner and the game's plan lay nets in that order): `PackStation` lists the plates first, else the plan broke the iron chain of the red lines.
- Power rows (`resource="water"`): `carried = true` marks a row later ones carry on, placed for the whole line of `C.ROW_BOILERS` (16) leading away from the base; `tail = "name"` is what is built instead where a row has room (no pump), and `anchor = n` says the tail's last n buildings are the row's own end, not built. A tail is turned as the row it carries on (`Plan:append`, `BuildBlueprintTask:findAtTail`).
- Coal to boilers (2026-12-10): a power row has a burner inserter under each boiler and a belt under them. The row `takes` coal at its head by the pump; a tail `carries` it (`carries = items`: the head brings them with no port to lay, its belt goes on from the row's). A burner the line feeds gets an input `{slot="fuel", line=true, via=<the belt its inserter takes from>}` and `refuel` leaves it while that belt has coal; a burner inserter needs nothing, it takes its own off the belt, from empty too (checked in a game). `CoalBeltColumn` sends it; `SteamPower` and the second plant of the oil stage have no line.
- **No open belt ends** (2026-12-10): a line laid past an end gets what that belt carries (the furnace blocks' ore went onto the coal lines through their free row, and the inserters took it into the furnaces' coal lane). The last tile turns into an inserter beside it, or poles take the tiles after it; so does the splitter's free output. Checked by "belt ends of the library" in `tests/unit/blueprint_library_test.lua` (power rows excepted: the tail carries their coal on).
- Coal to furnaces (2026-12-10): a furnace block `takes` coal at a head west of its ore head and `sends` it on from the end beside it; an inserter takes it off that belt into the ore belt's west feeder, all on the free tiles of the head row (a row more made the plan drop a drill pair on seed 1). A second `CoalBeltColumn` of R48 starts the chain (`Plan:chain_coal`: nearest end to head, once everything stands). Burner furnaces at drill columns are the bot's.
- `fed_by`: belongs to one blueprint, joined only to its end (the furnaces of a drill column); coal from any.
- `partial = {min_drills=n}`: the drills go where they can, the rest of the blueprint must fit.
- `shared = <ore>`: stands against another's burner buildings (`RedScienceAtColumn` at an `IronColumn4`).
- `takes`/`sends` may be lists, a belt each (`RedScienceLine`: iron and copper plates at two heads, both passed on). A line that reaches a head is not a line that brings plates: `ConnectBelts.supplied` (joined and the machine holds some) is what stops the bot carrying the item by hand. Ports of different blueprints and items must not meet on one tile (one blueprint's two lanes may): the plan rejects such a spot (`Plan:check`), and `connect_belts` logs where a laid line stops when it does not reach its head.
- The drill pair (`tools/make-smelter-pair.js`): two columns merged by a splitter, 24 furnaces. Needs logistics. The patches rarely hold its 18 drills; all 24 furnaces are built all the same.

## Generated files

Never edited by hand: `tools/replay-stages.py` writes `STAGES.md`, `tools/replay-milestones.py` writes `milestones.lua` (solver's Python, replay data in the backup folder). `plan_blocks.lua` is the solver's block make-ups, read by the stage check; its generator is gone.

Not in git: `blueprints/src/drill-pair-merged.json` and `furnace-line24.json` (`node tools/make-smelter-pair.js` rewrites them from the column and block sources; the blueprint strings are in `library.lua`). `tools/planner/speedrun/numbers.json` is one line, made by `tools/prototype-numbers.js`.
