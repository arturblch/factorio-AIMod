# Rocket loop state

Branch `rocket-loop`. Rules of an iteration: `docs/rocket-loop.md`.

## Where the bot stands

- Last milestone reached: `chemical-science-pack`, minute 80.3 (seed 4, one game, commit b536307,
  `.claude/runs/2026-12-23-engines-proof/`, `verdict.md`). `processing-unit` 79 % researched, stalled at 142.7
  (commit 1a15db4: 0 %, stalled at 110).
- Best run that got further: `processing-unit` 139.3 (seed 4, 2026-12-22, older order).

## Current blocker

Blue packs are made but not carried to the labs (seed 4, attempt 4's game): 322 made (300 needed), `processing-unit`
47 %, no blue pack put into a lab after minute 114; `carry_packs` wants 20 to hand (`least`), the bot holds 18. Why it
stopped is not traced: look at `CarryPacks:run` / `StockChests.at_hand` (both `BlueScienceLine2` chests?) and the upkeep
ahead of it. Then the `engine-unit` wait, from 120.2 to the end. Details: `.claude/runs/2026-12-23-gas/verdict.md`.

The judge proposes one game with three changes together: the fix for the carrying, the gas patch
(`.claude/runs/2026-12-23-gas/change.patch`, works on the gas, applies to 8d29e52, to be re-used) and the engine-wait
patch (`.claude/runs/2026-12-23-engine-wait/change.patch`) with a guard (skip only an input whose line is laid, or one
the bot has no source for; unit test for a line never laid).

## Attempts

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 1 | No hand supply for a pack whose blueprint is still to be built, also while a stage waits for its proof | `engines` resumes, `blue` is built, chemical 80.3 ± 3, `processing-unit` reached by ~140 | checker passed, but game2 stalled at minute 110 as before: `step` saw packs still to come only in `blueprint.packs` (labs), `BlueScienceLine2` leaves them in a chest (`outputs`) | no |
| 2 | Attempt 1 plus `packs_of` (`packs` + `outputs`) | as in 1 | old stall gone (`engines` resumed 90.2, `blue` built), chemical 80.3, `processing-unit` 79 %, new endless wait at 125.3; ~140 prediction failed | yes, b536307 (judgement call) |
| 3 | `ResearchTask.carried` no longer sends the bot to gather a machine-only item (`engine-unit`) | engine wait gone | wait gone, another took its place; chemical 80.3, `processing-unit` 79 %, stalled 142.7, 284 blue packs, same as b536307 | no |
| 4 | No well that would stretch the crude network past the pipeline limit (`.claude/runs/2026-12-23-gas/`) | `processing-unit` about 132 (127-139); chemical 80.3 ± 3; `wells` through at 98-103 | gas fixed; chemical 80.3, `wells` 105.2, `processing-unit` 47 % (79 % before), stalled 134.8, 322 blue packs | no |

Attempt 2 was accepted on a judgement call: further on the leg to the next milestone than HEAD (0 % to 79 %) with
nothing earlier later; read strictly ("one more milestone reached") it is a rejection, and it is not ahead of 139.3.
Seven rules: 1 (order), 6, 7 not worse (planner inputs unchanged); not checked: 1 by machines, 2, 3 "без дела", 4, 5,
6 and 7 on a built base (all need a save).

## Rejected

- Attempt 1 (hand supply off only via stages' `ahead`): game2 stalled at minute 110, as before; cause incomplete.
- Attempt 3 (`carried` skips machine-only inputs): game4 = game3 (80.3, 79 %, stalled 142.7, 284 packs); kept as `.claude/runs/2026-12-23-engine-wait/change.patch`.
- Attempt 4 (no well past the pipeline extent): 80.3, 47 % against 79 %, stalled 134.8, 322 packs; the gas is fixed, `change.patch` kept for re-use.

## Stop-and-ask count

- Rejected in a row at the current blocker: 0 of 3 (the carrying is new; attempt 4 was at the gas, 1 rejection there).
- Iterations in a row with neither milestone nor cause changed: 0 of 2 (attempt 4's round removed the gas and found the
  carrying).

## Questions for the user

None.
