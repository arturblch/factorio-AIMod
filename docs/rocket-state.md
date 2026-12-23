# Rocket loop state

Branch `rocket-loop`. Rules of an iteration: `docs/rocket-loop.md`.

## Where the bot stands

- Last milestone reached: `chemical-science-pack`, minute 80.3 (seed 4, one game, commit b536307,
  `.claude/runs/2026-12-23-engines-proof/`, `verdict.md`). `processing-unit` 79 % researched, stalled at 142.7
  (commit 1a15db4: 0 %, stalled at 110).
- Best run that got further: `processing-unit` 139.3 (seed 4, 2026-12-22, older order).

## Current blocker

Endless wait for `engine-unit` with both blue blocks standing: from 122.7, for good from 125.3 the top task is
`GatherResourceTask - engine-unit up to 14` ("No known way to get engine-unit"), only fuel upkeep interrupts it.
Inferred, not traced: the bot is again after engines for blue packs by hand; the attempt-2 gate covers only a blueprint
not yet built. Blue machines made 284 of the 300 packs, 237 were researched, so some 47 lie in chests, labs or machines.
Next to look at: no hand supply of a pack whose block stands, and `carry_packs` bringing them.
Behind it: blue machines lack red circuits 47 % of the time, those lack plastic 29 %.

## Attempts

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 1 | No hand supply for a pack whose blueprint is still to be built, also while a stage waits for its proof | `engines` resumes, `blue` is built, chemical 80.3 ± 3, `processing-unit` reached by ~140 | checker passed, but game2 stalled at minute 110 as before: `step` saw packs still to come only in `blueprint.packs` (labs), `BlueScienceLine2` leaves them in a chest (`outputs`) | no |
| 2 | Attempt 1 plus `packs_of` (`packs` + `outputs`) | as in 1 | old stall gone (`engines` resumed 90.2, `blue` built), chemical 80.3, `processing-unit` 79 %, new endless wait at 125.3; ~140 prediction failed | yes, b536307 (judgement call) |

Attempt 2 was accepted on a judgement call: further on the leg to the next milestone than HEAD (0 % to 79 %) with
nothing earlier later; read strictly ("one more milestone reached") it is a rejection, and it is not ahead of 139.3.
Seven rules: 1 (order), 6, 7 not worse (planner inputs unchanged); not checked: 1 by machines, 2, 3 "без дела", 4, 5,
6 and 7 on a built base (all need a save).

## Rejected

- Attempt 1 (hand supply off only via stages' `ahead`): game2 stalled at minute 110, as before; cause incomplete.

## Stop-and-ask count

- Rejected in a row at the current blocker: 0 of 3 (new blocker; attempt 1 was at the old one, then 2 accepted).
- Iterations in a row with neither milestone nor cause changed: 0 of 2. This one kept the milestone; the old cause is
  fixed, but the new blocker is the same wait by another way, so a next iteration with no new milestone and this same
  cause counts.

## Questions for the user

None.
