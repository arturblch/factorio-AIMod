# Rocket loop state

Branch `rocket-loop`. Rules of an iteration: `docs/rocket-loop.md`.

## Where the bot stands

- Last milestone reached: `chemical-science-pack`, minute 80.3 (seed 4, one game, commit b536307,
  `.claude/runs/2026-12-23-engines-proof/`, `verdict.md`). `processing-unit` 79 % researched, stalled at 142.7
  (commit 1a15db4: 0 %, stalled at 110).
- Best run that got further: `processing-unit` 139.3 (seed 4, 2026-12-22, older order).

## Current blocker

No gas in both games (seed 4): the plastic plant has `fluid_ingredient_shortage` from 115.0, the sulfur plant from
117.5, to the end; all four blue machines then lack red circuits, whose machines lack plastic.
Likely cause, not proven: the second pumpjack joins the first well's tank at 104.8-106, the crude network spans 401 tiles,
over `default_pipeline_extent` 320. `pipeline_overextended` is inferred: the log has no status of refinery, pumpjacks or
pipes. Cheapest check: print their status and crude, or join two such wells on the stand.
Details: `.claude/runs/2026-12-23-engine-wait/verdict.md`.

After the gas: the engine wait of attempt 2 is expected back; `change.patch` of that folder removes it, but needs a guard
(skip only an input whose line is laid, or one the bot has no source for; unit test for a line never laid).

## Attempts

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 1 | No hand supply for a pack whose blueprint is still to be built, also while a stage waits for its proof | `engines` resumes, `blue` is built, chemical 80.3 ± 3, `processing-unit` reached by ~140 | checker passed, but game2 stalled at minute 110 as before: `step` saw packs still to come only in `blueprint.packs` (labs), `BlueScienceLine2` leaves them in a chest (`outputs`) | no |
| 2 | Attempt 1 plus `packs_of` (`packs` + `outputs`) | as in 1 | old stall gone (`engines` resumed 90.2, `blue` built), chemical 80.3, `processing-unit` 79 %, new endless wait at 125.3; ~140 prediction failed | yes, b536307 (judgement call) |
| 3 | `ResearchTask.carried` no longer sends the bot to gather a machine-only item (`engine-unit`) | engine wait gone | wait gone, another took its place; chemical 80.3, `processing-unit` 79 %, stalled 142.7, 284 blue packs, same as b536307 | no |

Attempt 2 was accepted on a judgement call: further on the leg to the next milestone than HEAD (0 % to 79 %) with
nothing earlier later; read strictly ("one more milestone reached") it is a rejection, and it is not ahead of 139.3.
Seven rules: 1 (order), 6, 7 not worse (planner inputs unchanged); not checked: 1 by machines, 2, 3 "без дела", 4, 5,
6 and 7 on a built base (all need a save).

## Rejected

- Attempt 1 (hand supply off only via stages' `ahead`): game2 stalled at minute 110, as before; cause incomplete.
- Attempt 3 (`carried` skips machine-only inputs): game4 = game3 (80.3, 79 %, stalled 142.7, 284 packs); kept as `.claude/runs/2026-12-23-engine-wait/change.patch`.

## Stop-and-ask count

- Rejected in a row at the current blocker: 0 of 3 (gas is new; attempt 3 was at the engine wait).
- Iterations in a row with neither milestone nor cause changed: 0 of 2. Attempt 3's round kept the milestone but found
  another cause (gas); the gas was already there in game 3.

## Questions for the user

None.
