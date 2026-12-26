# Rocket loop state

Branch `rocket-loop`. Rules of an iteration: `docs/rocket-loop.md`.

## Where the bot stands

- Minutes here are a record: since 2026-12-25 (user) they accept or reject nothing (`docs/rocket-loop.md`, "Goal").
- Last milestone reached: `rocket-fuel`, minute 206.8; `utility-science-pack` 181.6, `processing-unit` 127.3,
  chemical 81.5 (seed 4, one game, `-Scenario rocket`, limit 480). `rocket-silo` not reached: stalled at 300.5 in
  `productivity-module-3` (electric furnaces get no red circuits, so production packs stop at 129).
- Best run: `.claude/runs/2026-12-26-coal-join/`, accepted code 7b84c97. Saves of that game, minutes 60-300: `saves/`
  in that folder.
- `.claude/saves/` is stale (the order, the blueprints and the plan of the base changed): make anew before a step needs
  one (`docs/rocket-loop.md`, "Runs from a save").
- Round in progress: checkpoint 4a, folder `.claude/runs/2026-12-26-checkpoint-4/` (`analysis.md`, `plan.md`).

## Current blocker and checkpoints

Production packs stand in the order since 7b84c97, too few of them; nothing makes utility packs (1000 needed).
To be built (user, 2026-12-23), production first. Checkpoints (seed 4, `-Scenario rocket`, from the start; 4-6 by
recipes, not measured):

| # | Checkpoint | Number | State |
|---|---|---|---|
| 1 | steel on a belt from its own block | +36 a minute over before, 10 min mean | reached; 7b84c97: +77 (98.9 at 243), falls after 245 but stays above the run before |
| 2 | red circuits | 45 a minute, 10 min mean | reached; 7b84c97: 46.6 at 237 only; does not last |
| 3 | first production pack in a lab | 1 | reached, 7b84c97: 129 made by machines, 112 into labs, the first round at 262; none made after 284 |
| 4a | production packs go on | from the first pack made, at least one made by machines in every 10 minutes for 60 minutes | next, this round; best run: first at about 261, none after 284 |
| 4b | production packs at a rate (the old 4, unchanged) | 8 a minute, 20 min mean | after 4a; best 20 min so far 6.2 (ending 278); needs steel from its own ore (`own-ore.md`) |
| 5 | first utility pack in a lab | 1 | |
| 6 | `rocket-silo` | reached | |

- 4 split in two (2026-12-26, the round's `plan.md`): 8 a minute is held by two separate lacks, red circuits and steel,
  and one round clears one; this round's change is for the circuits.
- Deadlines taken out 2026-12-25 (user: first the rocket, then speed). 2 and 4b are rates: a slower flow does too, if the packs still
  come before the run's limit (480 min). By the recipes `rocket-silo` takes about 5300 red circuits for its 1600 production packs.

### For the next rounds (`.claude/runs/2026-12-26-coal-join/verdict.md`, `watch-verdict.md`; one game)

- First: of 719 red circuits made in minutes 280-300 the two electric furnaces got 10 (385 to `ModuleLine`, 330 to the
  blue blocks while the labs stood). They share a belt of the first circuit line with blue block 1. Modules are far
  oversupplied: 355 for 129 packs, which take 43. Plastic is short for all eight circuit machines too (carried by hand);
  which of the two is the smaller thing to mend is not settled.
- Then steel past 255: its furnaces wait for iron (72 % at 270) while iron block 2 stands with full output.
- `carry_packs` waits for 20: 17 production packs stayed with the bot. Green packs to 5 of 21 labs go by hand.
- Stage B (after the first launch): two joins on seed 1, stone with bricks and red circuits into the steel line of
  `production`, on the `KNOWN` list of `tools/planner/verdict.js`; seed 42 has one and fails on `RedScienceAtColumn`.
- Not seen in a game: the second power tail (`power-silo`) is through at 233.1 with all 12 boilers working, seed 4 only.
- Utility packs and the silo have nothing in the order.

## User decisions, 2026-12-24

- A new placement rule approved: the spots of all iron drill pairs are chosen together, so steel runs on its own
  ore (trial: `.claude/runs/2026-12-23-production-science/own-ore.md`). Planned in
  `.claude/runs/2026-12-24-iron-pairs/plan.md`: does not pass today, not in the tree.
- A new router constraint approved: a belt may not cover another port of its own two blocks; tried
  (`.claude/runs/2026-12-24-belt-ports/`), then reverted on the user's answer (seed 42 got worse). The iron pair rule
  stays out; a free strip for belts beside a block's ends, which it may need (a guess), is not asked or started.
- Headless saves with a quick check from a save: committed (54abd99, 18e7f96). A stage added after a save gets no
  planned belts.

## User decisions, 2026-12-26

- Two joins on seed 1 (plan only, rule 2): "Принять врезки". They do not keep the round out; work for stage B.
- "Принять раунд с тем, что ряд электричества на карте 4 больше нельзя продолжить, и закоммитить его в ветку
  rocket-loop без отправки на сервер?": "Принять раунд" (rule 7: the power row's free end 8 -> 0 tiles).
- Both words are for these cases only (`.claude/runs/2026-12-26-coal-join/user-decision.md`): anything else worse is
  asked anew.

## Attempts

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 12 | Checkpoint 2: red circuits for production science (`.claude/runs/2026-12-24-red-circuits/plan.md`), played with the bot's reading and the upkeep queue (`.claude/runs/2026-12-25-queue/`) | 45-48 circuits a minute, then about 40; `modules` through by 131 | 47.3 at most, 33-39 from 270; `modules` 224.8; milestones as the best run, stalled 301.3; rule 7 worse in 3 of 20 (the user: accept) | yes, e58d73d (checkpoint 2) |
| 13 | Checkpoint 3: production science in the order, late stages placed last (`.claude/runs/2026-12-25-production-pack/`) | first pack in a lab; no milestone or checkpoint lost | checkpoint 3 shown (30 made, 12 in labs); checkpoint 1 lost (+22 steel a minute, 36 asked): coal of the new power row on the iron belt; same milestones, stalled 290.8 | no (the user: A), `change.patch` kept |
| 14 | Checkpoint 3 again: attempt 13's patch, the power row's coal belt ending under its last inserter, a join check, a walk that ends in reach (`.claude/runs/2026-12-26-coal-join/`) | no coal on the iron belt; checkpoints 1 (at least 58 steel a minute), 2 and 3, no milestone lost | all true: 0 lanes with two items, steel +77, circuits 46.6, 112 packs in labs; milestones to `rocket-fuel`, stalled 300.5; rule 7 worse in 2 of 20, power row's free end 8 -> 0, two joins on seed 1 | yes, 7b84c97 (checkpoint 3; the user: accept) |

Attempts 1-11 and the seven rules of attempts 1-10: `docs/rocket-history.md`. Seven rules of 12: 1, 4, 6 not worse,
2 read, 3 passes, 5 not compared, 7 worse in 3 of 20 (the user: accept). Of 14: 1 passes by the order, not measured in a
game; 2 passes on seed 4, seed 1 two joins (the user's word); 3 passes; 4 older blocks unchanged, the pack block 17 %
cut, over 5 % as before; 5 passes in part (`history` not run); 6 not worse, excess 11 -> 9 %, still over 3 %; 7 worse in
2 of 20 and the power row's free end 8 -> 0 (the user: accept).

## Rejected

- Attempt 1 (hand supply off only via stages' `ahead`): game2 stalled at minute 110, as before; cause incomplete.
- Attempt 3 (`carried` skips machine-only inputs): game4 = game3 (80.3, 79 %, stalled 142.7, 284 packs); kept as `.claude/runs/2026-12-23-engine-wait/change.patch`.
- Attempt 4 (no well past the pipeline extent): 80.3, 47 % against 79 %, stalled 134.8, 322 packs; the gas is fixed, `change.patch` kept for re-use.
- Attempt 6 (`Plan:reseat`, engine belt): utility 187.4 against 204.9, but `rocket-fuel` not reached (stalled 231.9, 95 %; 238.3 before), bot shut in; `.claude/runs/2026-12-23-engine-belt/change.patch` kept, to be re-used with the next fix.
- Attempt 11 ("a belt keeps off the other ports of its own two blocks", both variants: all ports; ports of another item only): seed 42 loses 3 belts and 4 heads; the iron pair rule still fails; `change.patch` kept.
- Attempt 13 (production science in the order): milestones as the best run (80.0 / 126.2 / 180.8 / 205.6); checkpoint 1 lost, +22.2 steel a
  minute against +77; rule 2 worse (129 tiles of lane with two items), rule 7 worse in 2 of 20 (the user's word covers these);
  `change.patch` kept, to be re-used with the fix.

## Stop-and-ask count

- Rejected in a row at the current checkpoint (4a): 0 of 3.
- Iterations in a row that changed neither the milestone, the checkpoint nor the cause: 0 of 2.

## Questions for the user

None open.

Answered 2026-12-26:
- Accept the round with two joins on seed 1? Yes ("Принять врезки"). With the power row on seed 4 that can't be
  extended, and commit without push? Yes ("Принять раунд").
- Production science, placement: A (the first try's code) or B (the late stages `bricks` and `production` are placed last and move
  nothing placed before)? B ("Давай вариант Б"): the new placement rule is approved. Taken with it, rule 7 only: seed 4 `all` (did not
  stand before either), seed 1 `labs` loses the red circuit belt, the first try's three gains are gone. Anything else worse is asked anew.
- The game shows checkpoint 3 but loses checkpoint 1: accept? No ("давай А"): keep the code as a patch, fix the end of the coal
  belt, add a check for such joins on all four maps, play again from the start.

Answered 2026-12-25:
- The red circuits round makes rule 7 (ground kept for later) worse in 3 of 20 planner cases, all of which failed before: 950356627 iron
  and all, 42 all (better in 3: seed 4 power, seed 1 all, 950356627 labs). Accept it all the same? Yes ("Принять"): these three cases do
  not keep the round out. The word is for them only: the verdict on the game stays the judge's, and anything else worse is asked anew.

Answered 2026-12-24:
- Keep the port ban though seed 42 gets worse? No: revert.

Answered 2026-12-23:
- Go on with the order for production science? Yes: the missing sciences are to be built, production first, then
  utility. The stop on "two iterations with nothing changed" follows the revised `docs/rocket-loop.md` (b687c17):
  a change of checkpoint counts.
- May a fix that removes a proven stall and worsens no rule, but moves no milestone, be accepted? Yes; step 6 of
  `docs/rocket-loop.md` says so now, and attempt 8 is accepted.
- The `rocket` scenario's limit: raised from 240 to 480 min.
