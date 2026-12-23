# Rocket loop state

Branch `rocket-loop`. Rules of an iteration: `docs/rocket-loop.md`.

## Where the bot stands

- Last milestone reached: `chemical-science-pack`, minute 80.3 (seed 4, one game, commit 1a15db4,
  `.claude/runs/order-by-lines-2026-12-23/`). Stalled at minute 110 before `processing-unit`.
- Best run that got further: `processing-unit` 139.3 (seed 4, 2026-12-22, older order).

## Current blocker

Deadlock: stage `engines` is set aside until its first copy gives its product (`proof`, 85.5 min); the research
supply then hand-crafts blue packs, asks for `engine-unit`, has no source, and `GatherResourceTask` loops forever,
so `engines` is never resumed (`milestone_goal_task.lua`, `meanwhile`; a regression of 1a15db4).

## Attempts

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 1 | No hand supply for a pack whose blueprint is still to be built, also while a stage waits for its proof | `engines` resumes, `blue` is built, chemical 80.3 ± 3, `processing-unit` reached by ~140 | checker passed, but game2 stalled at minute 110 as before: `step` saw packs still to come only in `blueprint.packs` (labs), `BlueScienceLine2` leaves them in a chest (`outputs`) | no |
| 2 | Attempt 1 plus `packs_of` (`packs` + `outputs`) | as in 1 | checker running; game 3 running | |

Refuted if no `Stage engines resumed` follows the first engine, or `blue` does not start.

## Run in progress

Round `.claude/runs/2026-12-23-engines-proof/` (`round.md`, `change.md`). Attempt 2 is uncommitted in the working tree
(`controllers/tasks/milestone_goal_task.lua`, `tests/unit/stage_task_test.lua`, `tests/unit/build_order_test.lua`).
Game 3 since 16:24, run by another session (branch `science-columns-steel-plan`):
`.claude/worktrees/order-by-lines/.claude/runs/order-by-lines-2026-12-23/game3-seed4.txt` (done when a line `ended ...` appears).
Checker for attempt 2 is running. Risk: if the first engine is never made, the supply stays off (stall).

## Rejected

- Attempt 1 (hand supply off only via stages' `ahead`): game2 stalled at minute 110, as before; cause incomplete.

## Questions for the user

None.
