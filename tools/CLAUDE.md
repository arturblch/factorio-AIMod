# Tools

**Predict before running** (user, 2026-12-08): `node tools/predict.js` (about 10 s) for a change to the order or the placement. Theory (research takes units / (red machines × 0.1/s)) checked against the `-Record` files in `.claude/runs/`: a milestone predicted from other games is off 2 % (logistic) and 9 % (steel). It predicts only `replace_burners` so far (its part 3; another change needs its own), and the recorded games are of the order before the drill pairs, so only differences count. Not modelled: walking, crafting, building, fuel, power.

**Run records.** `-Record` writes a run like the replay's action log; `node tools/compare-record.js <replay.jsonl> <record.jsonl> [minutes] [window]` compares. The replay's log: `..\factorio-AIMod-backup-2026-11-30\tools\chain\speedruns\zaspar-1-59-actions.jsonl`. Seed 950356627 in 2.1 is not the replay's map (the generator changed: same water, other ore).

**Planner** (`planner/`): the plan of the base drawn without the game; it models what the mod does and nothing else. `node tools/planner/build-data.js` writes `data.js` (not in git) from the library, the order and `speedrun/maps.json` (seeds 1, 4, 42, 950356627); `index.html` is the `planner` entry of `.claude/launch.json`; `node tools/planner/check-maps.js [S W N E auto] [--mirror] [--seed s]` runs it without a page. `chip.js` mirrors `util/floorplan.lua`: keep them in step. `research.md` holds the notes on how speedrunners lay a base.

**Game reference.** API of the installed version: `C:\Program Files (x86)\Steam\steamapps\common\Factorio\doc-html\runtime-api.json` (large: Grep it; 2.1 differs from 2.0). Prototype numbers: `...\Factorio\data\base\prototypes\`.

**Earlier removed code:** `refs/backup/pre-cleanup` (2026-11-30, also `..\factorio-AIMod-backup-2026-11-30`) and `refs/backup/pre-cleanup-2026-12-08`.
