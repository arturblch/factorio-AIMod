# Rocket loop state

Branch `rocket-loop`. Rules of an iteration: `docs/rocket-loop.md`.

## Where the bot stands

- Minutes here are a record: since 2026-12-25 (user) they accept or reject nothing (`docs/rocket-loop.md`, "Goal").
- Last milestone reached: `rocket-fuel`, minute 204.5; `utility-science-pack` 179.0, `processing-unit` 126.8,
  chemical 79.5 (seed 4, one game, `-Scenario rocket`, limit 480). `rocket-silo` not reached: stalled at 301.3
  (no production packs from machines).
- Best run: `.claude/runs/2026-12-25-queue/`, accepted code e58d73d. Saves of it (that code), minutes 60-220:
  `saves/` in that folder.
- No game in progress. Next round: `.claude/runs/2026-12-26-coal-join/` (step 2), checkpoint 3 again, on the kept patch.

## Current blocker and checkpoints

`rocket-silo` has no order: nothing makes production (1600 needed) or utility packs (1000). To be built (user,
2026-12-23), production first. Checkpoints (seed 4, `-Scenario rocket`, from the start; 2-6 by recipes, not measured):

| # | Checkpoint | Number | State |
|---|---|---|---|
| 1 | steel on a belt from its own block | +36 a minute over before, 10 min mean | reached 132 (56 a minute); lasting about 14 from 141 on |
| 2 | red circuits | 45 a minute, 10 min mean | reached, e58d73d (47.3 at most; 46 in the windows ending 250-260); does not last: 33-39 from 270 |
| 3 | first production pack in a lab | 1 | next; shown in attempt 13 (12 packs in labs from 282.6), not accepted: not in the tree |
| 4 | production packs at a rate | 8 a minute, 20 min mean | needs steel from its own ore (`own-ore.md`) |
| 5 | first utility pack in a lab | 1 | |
| 6 | `rocket-silo` | reached | |

- Deadlines taken out 2026-12-25 (user: first the rocket, then speed). 2 and 4 are rates: a slower flow does too, if the packs still
  come before the run's limit (480 min). By the recipes `rocket-silo` takes about 5300 red circuits for its 1600 production packs.

### For the next rounds

Attempt 13 (`.claude/runs/2026-12-25-production-pack/`: `verdict.md`, `watch-verdict.md`, `change.md`, `user-decision.md`):
- Re-use `change.patch` there (27 files against the HEAD of 2026-12-26, no new files; `git apply`); then make
  `tools/planner/data.js` again (`build-data.js`). Its `saves/` are of the patch's code.
- To fix (user, "А"): the new power row's coal belt (`power-silo`, `SteamPowerRow8` / `SteamPowerTail8`) ends against the side of
  the iron plate belt at (59.5, 57.5); coal fills the iron lane up to `SteelFurnaceLine`. Add a check for such joins on all
  four maps, then play again from the start.
- Not shown yet: that steel lasts with the pack block taking it. The block got rails for 30 packs, partly hand-made.

From `2026-12-25-queue/verdict.md` and `watch-verdict.md` (one game: red circuits, the bot's reading, the upkeep queue):
- Power before `ProductionScienceLine`: `rocket-silo` has no rate, so the order adds no power rows; 9.6 of 10.8 MW
  drawn at minute 245, `low_power` from 253.
- Plastic goes by hand to eight chests (red circuits lack it 16 % of the leg); after 270 circuits fall, carrying or
  plastic not settled. Green packs to 5 of 21 labs go by hand (as before).
- Steel does not last (24 over in minutes 245-255, none in 255-285, 18 over in 285-301); the second iron line leaves only about 1.2 plates/s;
  the bot carries the steel block's coal by hand.
- `ProductionScienceLine`, stone and bricks are not in the order; utility packs and the silo have nothing.

## User decisions, 2026-12-24

- A new placement rule approved: the spots of all iron drill pairs are chosen together, so steel runs on its own
  ore (trial: `.claude/runs/2026-12-23-production-science/own-ore.md`). Planned in
  `.claude/runs/2026-12-24-iron-pairs/plan.md`: does not pass today, not in the tree.
- A new router constraint approved: a belt may not cover another port of its own two blocks; tried
  (`.claude/runs/2026-12-24-belt-ports/`), then reverted on the user's answer (seed 42 got worse). The iron pair rule
  stays out; a free strip for belts beside a block's ends, which it may need (a guess), is not asked or started.
- Headless saves with a quick check from a save: committed (54abd99, 18e7f96). A stage added after a save gets no
  planned belts.

## Attempts

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 10 | Checkpoint 1: `SteelFurnaceLine` off the second iron line, coal from a chest the bot stocks (`.claude/runs/2026-12-23-production-science/`) | 55 steel a minute; stage through 136-142; milestones noise | stage 115.7-121.7; 56 a minute in 122-132, about 14 from 141; 80.7 / 130.4 / 185.4 / 210.1; stalled 302.6 | yes, 4336045 (checkpoint 1) |
| 11 | A belt may not cover another port of its own two blocks, so the iron pair rule passes (`.claude/runs/2026-12-24-belt-ports/`) | the pair rule passes, no planner map worse | planner only, no game: seed 42 loses 3 belts and 4 heads (none before); `keep-room.js` better in 6 of 20 cases, worse in 2; with 13 labs kept seeds 1 / 4 lose 1 / 3 belts | no (the user: revert) |
| 12 | Checkpoint 2: red circuits for production science (`.claude/runs/2026-12-24-red-circuits/plan.md`), played with the bot's reading and the upkeep queue (`.claude/runs/2026-12-25-queue/`) | 45-48 circuits a minute, then about 40; `modules` through by 131 | 47.3 at most, 33-39 from 270; `modules` 224.8; milestones as the best run, stalled 301.3; rule 7 worse in 3 of 20 (the user: accept) | yes, e58d73d (checkpoint 2) |
| 13 | Checkpoint 3: production science in the order, late stages placed last (`.claude/runs/2026-12-25-production-pack/`) | first pack in a lab; no milestone or checkpoint lost | checkpoint 3 shown (30 made, 12 in labs); checkpoint 1 lost (+22 steel a minute, 36 asked): coal of the new power row on the iron belt; same milestones, stalled 290.8 | no (the user: A), `change.patch` kept |

Attempts 1-9 and the seven rules of attempts 1-10: `docs/rocket-history.md`. Attempt 12, seven rules: 1, 4, 6 not worse,
2 read, 3 passes, 5 not compared, 7 worse in 3 of 20 (accepted by the user); 4 and 6 are over their limit in the
best base too.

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

- Rejected in a row at the current blocker (checkpoint 3): 1 of 3 (attempt 13).
- Iterations in a row that changed neither the milestone, the checkpoint nor the cause: 0 of 2 (attempt 13 found a new cause:
  coal on the iron belt).

## Questions for the user

None open.

Answered 2026-12-26:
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
