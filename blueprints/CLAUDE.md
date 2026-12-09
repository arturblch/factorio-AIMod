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
- `fed_by`: belongs to one blueprint, joined only to its end (the furnaces of a drill column).
- `partial = {min_drills=n}`: the drills go where they can, the rest of the blueprint must fit.
- `shared = <ore>`: stands against another's burner buildings (`RedScienceAtColumn` at an `IronColumn4`).
- The drill pair (`tools/make-smelter-pair.js`): two columns merged by a splitter, 24 furnaces. Needs logistics. The patches rarely hold its 18 drills; all 24 furnaces are built all the same.

## Generated files

Never edited by hand: `tools/replay-stages.py` writes `STAGES.md`, `tools/replay-milestones.py` writes `milestones.lua` (solver's Python, replay data in the backup folder). `plan_blocks.lua` is the solver's block make-ups, read by the stage check; its generator is gone.

Not in git: `blueprints/src/drill-pair-merged.json` and `furnace-line24.json` (`node tools/make-smelter-pair.js` rewrites them from the column and block sources; the blueprint strings are in `library.lua`). `tools/planner/speedrun/numbers.json` is one line, made by `tools/prototype-numbers.js`.
