# The plan of the base and orientation

**The plan of the base** (rule `floorplan`, nauvis; `site_map.lua`, `router.lua`, `floorplan.lua`, `controllers/floorplan.lua`). Computed once before anything is built (9-38 s: a pause at the start). Cells are the order's entries, nets are belts with flows; burners near the landing, drill columns on ore, power on the shore, then annealing; `Router` is A* with underground pairs and negotiated tiles. The planned ground is held (`Floorplan.covers`/`avoid`); a cell whose spot fails is replanned alone, else the bot's own search. Labs and other cells with no belt, ore or water are not planned. Of each ore only the patch nearest the landing is used through R21 (`C.FAR_*`; not mirrored in `chip.js`, not run in a game). The plan does not follow what the game did and has no cost for power.

`tools/planner/chip.js` mirrors `floorplan.lua`: keep them in step. `ratios.lua` gives the single rates the plan counts flows by; the planner's `RATE`/`MW` repeat them.

**Orientation** (`orientation.lua`): the whole base turned by quarters and/or mirrored (`storage.orientation`); a blueprint with a burner drill is never mirrored (its drop point is not symmetric). Smoke-run only.
