# Tools

**Predict before running** (user, 2026-12-08): `node tools/predict.js` (about 10 s) for a change to the order or the placement. Theory (research takes units / (red machines × 0.1/s)) checked against the `-Record` files in `.claude/runs/`: a milestone predicted from other games is off 2 % (logistic) and 9 % (steel). It predicts only `replace_burners` so far (its part 3; another change needs its own), and the recorded games are of the order before the drill pairs, so only differences count. Not modelled: walking, crafting, building, fuel, power.

**Run records.** `-Record` writes a run like the replay's action log; `node tools/compare-record.js <replay.jsonl> <record.jsonl> [minutes] [window]` compares. The replay's log: `..\factorio-AIMod-backup-2026-11-30\tools\chain\speedruns\zaspar-1-59-actions.jsonl`. Seed 950356627 in 2.1 is not the replay's map (the generator changed: same water, other ore).

**Planner** (`planner/`): the plan of the base drawn without the game; it models what the mod does and nothing else. Its two halves are ports, so a change there is made in both: `blueprints.js` of `util/blueprint_string.lua`, `util/orientation.lua`, `controllers/blueprints/library.lua` and `Floorplan.shape`; `chip.js` of `util/site_map.lua`, `router.lua` and `floorplan.lua`. `node tools/planner/check-maps.js [S W N E auto] [--mirror] [--seed s]` runs the page's code without a page and, with the lines south, compares every cell and belt with the game's own plan (2026-12-11: all the same on seeds 1, 4, 42, 950356627). `index.html` is the `planner` entry of `.claude/launch.json`; `research.md` holds the notes on how speedrunners lay a base.

The ground and the game's plan are `speedrun/maps.json`, taken from `-Record` runs at the moment the plan is made (`tests/recorder.lua`); `data.js` (not in git) is built from the library, the order and that file. After a change to the order, the blueprints or the plan: four `-Record` runs (about 7 min in parallel, each with its own `-WorkDir`), then

```powershell
node tools/planner/build-maps.js tools/planner/speedrun/maps.json 1=<record-1.jsonl> 4=<record-4.jsonl> 42=<record-42.jsonl> 950356627=<record-950356627.jsonl>
node tools/planner/build-data.js
node tools/planner/check-maps.js
```

Hand placement has no counterpart in the mod: a spot is checked like a placed blueprint (every rule against the cells before it, no building on a later one), belts do not block it and are laid anew after the edit (about 0.5 s).

**Drills in the planner.** Two counts per blueprint: `placed`, as the mod's plan has it (the whole mining area on ore, `Floorplan:check`; it decides the spot), and `built`, as the bot puts them up (any of their ore and no other, `BuildBlueprintTask`; ore and coal supply are counted from it). Until 2026-12-11 supply was counted from `placed`: the boilers' coal column showed 2 drills of 9 where a game of seed 4 had 7 (`built` there: 43 coal drills against 42 in the game). A claim about the game from the planner wants a look at a run record first.

**Layered layout** (`planner/layered.js`, 2026-12-11): a prototype, not in the mod and not part of "what the mod does"; the page's `раскладка` switch, `plan.layout = 'layered'`, lines south only. After the mod's plan, the processing blocks are placed again in rows by what they take from outside (plates, then gears, circuits, inserters), under their feeders; the mod's sender is kept where it stands free. Against the mod's plan, one run per map (seeds 1 / 4 / 42 / 950356627):

| | mod | layered |
|---|---|---|
| belt tiles | 2012 / 873 / 2684 / 3731 | 1370 / 1090 / 2063 / 2683 |
| of them coal | 632 / 533 / 1084 / 1526 | 352 / 427 / 539 / 673 |
| of them items | 1380 / 340 / 1600 / 2205 | 1018 / 663 / 1524 / 2010 |
| blocks with a top level with another's | 6/29, 8/28, 2/31, 4/31 | 9/29, 14/28, 17/31, 14/31 |
| heads with no belt | 3 / 3 / 2 / 2 | 2 / 3 / 1 / 2 |
| belts with no way | 0 / 0 / 1 / 1 | 1 / 0 / 0 / 1 |
| walk between buildings, in order | 4371 / 2796 / 4766 / 4841 | 4811 / 3662 / 5272 / 4553 |

The furnace blocks come out as one level row. The science stations, which hand plates on to one another, make one long column below them. Tried: rows by chain depth (a tower, 10 rows), senders picked anew for every block (fewer tiles, 6 unfed heads on seed 1 against 3), a column in a row cut at 30, 55, 80 tiles (no better).

**Furnace row and coal bus** were prototypes here and are in the mod's plan since 2026-12-11 (`util/CLAUDE.md`), so `chip.js` has them and `раскладка` = mod shows them. The numbers of the other prototypes below are against the plan before that.\n\n**Coal side** (the same file, `plan.layout = 'coal'`, 2026-12-11): the mod places everything, but a power row is turned or mirrored so that its coal belt lies on the landing's side of its boilers, with a lane `lane` (1) tiles wide beside it and past its head that nothing is built in; with no spot that way the row stands as in the mod. Against the mod (seeds 1 / 4 / 42 / 950356627): belt to the boilers 123 / 120 / 143 / 190 → 132 / 105 / 152 / 190 tiles, walk 4371 / 2796 / 4766 / 4841 → 4439 / 3005 / 4871 / 4886. Without the lane the first plant stands flush against the row and the coal goes round the lake (178 and 222 tiles on seeds 1 and 42). Was in the mod for a day (`Plan:either_side`), taken out for the numbers above (the game it lost, 57.6 against 39.1 min, was the block moved for one belt tile; with that fixed the same run gives 39.9).

**Trunks** (the same file, `plan.layout = 'trunk'`, 2026-12-11): the belts first, the blocks hung on them. The furnaces stand level (their heads are the coal's line), and a block that takes plates or parts is offered the spots straight on the end that feeds it (gap up to 24, as it is or mirrored); a straight head is worth `bonus` (10) of belt score against the mod's own spots. Seeds 1 / 4 / 42 / 950356627:

| | mod | row | trunk |
|---|---|---|---|
| belt tiles | 2012 / 1011 / 2684 / 3731 | 1183 / 997 / 2094 / 3242 | 1173 / 964 / 2213 / 3468 |
| of them coal | 632 / 671 / 1084 / 1526 | 409 / 308 / 725 / 919 | 424 / 397 / 737 / 933 |
| heads with no belt | 3 / 2 / 2 / 2 | 4 / 3 / 1 / 1 | 4 / 4 / 2 / 1 |
| belts with no way | 0 / 0 / 1 / 1 | 1 / 0 / 0 / 0 | 1 / 1 / 1 / 0 |
| walk between buildings | 5181 / 3261 / 5290 / 5802 | 4691 / 3470 / 5447 / 6053 | 4625 / 3367 / 5450 / 6149 |

No better than the row alone. What stays long: coal (a furnace block takes it at its head and sends it back, so no trunk runs through the blocks), ore to far furnace pairs, and plate or inserter belts across the base (the sender is the fullest line, not the nearest). Tried: the straight spots only (`soft: false`: 1368 / 995 / 2466 / 3513), no furnace row (1516 / 1260 / 2591 / 3846), no mirroring (worse on 950356627: 4206), gap 3 (6 unfed heads on seed 1), the nearest line instead of the fullest (958 to 4029, no pattern; removed).

**Game reference.** API of the installed version: `C:\Program Files (x86)\Steam\steamapps\common\Factorio\doc-html\runtime-api.json` (large: Grep it; 2.1 differs from 2.0). Prototype numbers: `...\Factorio\data\base\prototypes\`.

**Earlier removed code:** `refs/backup/pre-cleanup` (2026-11-30, also `..\factorio-AIMod-backup-2026-11-30`) and `refs/backup/pre-cleanup-2026-12-08`.
