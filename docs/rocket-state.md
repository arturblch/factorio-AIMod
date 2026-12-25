# Rocket loop state

Branch `rocket-loop`. Rules of an iteration: `docs/rocket-loop.md`.

## Where the bot stands

- Minutes here are a record: since 2026-12-25 (user) they accept or reject nothing (`docs/rocket-loop.md`, "Goal").
- Last milestone reached: `rocket-fuel`, minute 210.1; `utility-science-pack` 185.4, `processing-unit` 130.4,
  chemical 80.7 (seed 4, one game, `-Scenario rocket`, limit 480, accepted code 4336045,
  `.claude/runs/2026-12-23-production-science/`, `verdict.md`). `rocket-silo` not reached: stalled at 302.6
  (no production packs from machines).
- Best run: all accepted runs since b304417 are within noise (80.7 / 132.2 / 186.9 / 211.8).
- No game in progress. **`.claude/runs/2026-12-25-queue/` (below) is judged: ACCEPTED, checkpoint 2 reached** (`check.md`,
  `verdict.md`, 2026-12-25, by the session that wrote the queue). Not committed: the user's word is awaited. Step 6a: PASS (`watch-verdict.md`). Next: step 7.

## Current blocker and checkpoints

`rocket-silo` has no order: nothing makes production (1600 needed) or utility packs (1000). To be built (user,
2026-12-23), production first. Checkpoints (seed 4, `-Scenario rocket`, from the start; 2-6 by recipes, not measured):

| # | Checkpoint | Number | State |
|---|---|---|---|
| 1 | steel on a belt from its own block | +36 a minute over before, 10 min mean | reached 132 (56 a minute); lasting about 14 from 141 on |
| 2 | red circuits | 45 a minute, 10 min mean (15-18 now) | next; see below |
| 3 | first production pack in a lab | 1 | |
| 4 | production packs at a rate | 8 a minute, 20 min mean | needs steel from its own ore (`own-ore.md`) |
| 5 | first utility pack in a lab | 1 | |
| 6 | `rocket-silo` | reached | |

- Deadlines taken out 2026-12-25 (user: first the rocket, then speed). 2 and 4 are rates: a slower flow does too, if the packs still
  come before the run's limit (480 min). By the recipes `rocket-silo` takes about 5300 red circuits for its 1600 production packs.
- The red circuits round (its code is in the tree, not committed): 45.1 a minute, checkpoint 2, but the bot stalled. With the
  `stock_chests.lua` of the tree the stall is gone in runs from a save: `processing-unit` and `utility-science-pack` both reached
  (134.7 / 190.8). That they come later than before (131.3 / 185.1) no longer speaks against it. The game from the start: next section.
  Rule 7 is worse on seeds 42 and 950356627: accepted by the user all the same (2026-12-25, "Questions for the user").

### The game to be judged: `.claude/runs/2026-12-25-queue/` (2026-12-25, ended 16:54)

Seed 4, `-Scenario rocket`, one game, exit by the 20-minute stall at 301.3. It played the code of the tree, all of it: the red circuits
round **and** the reading of the base with the upkeep queue on top, so it is also the game from the start that checkpoint 2 lacked. The two
can't be told apart by it.
- Read from its output and record (facts, no verdict): all milestones of the best run reached, `rocket-silo` not. As a record: chemical 79.5,
  `processing-unit` 126.8, `utility-science-pack` 179.0, `rocket-fuel` 204.5 (best run 80.7 / 130.4 / 185.4 / 210.1, stalled 302.6).
- Red circuits: 47.3 a minute at best over 10 min (ending 249; checkpoint 2 asks 45). `modules` was through at 224.8; means of 20 min from
  240: 46.0, 36.3, 38.9.
- The bot's own reading: 130-200 engines (too few machines); from 205 on nothing makes utility packs, production packs neither.
- Its folder is not of the loop's form: `prediction.md` stands for `plan.md`, `quick-result.md` for the run from a save. No `change.md`,
  `before.md`, `check.md`: the checker writes `check.md` (seven rules, `-Unit`) before the judge.
  Another session was reading the rules on this base from 16:55 on (`rule-*.txt` there): use what it left, do not run it again.
  Its `verdict.md` (16:57) judges the upkeep queue only: no word on accepting, the seven rules not named. So step 6 is still to be
  done: a judge starts from it, and from `check.md`; not step 6a.
- Its files, for the commit: those of `.claude/runs/2026-12-24-red-circuits/change.md`, and `controllers/base_reading.lua`,
  `controllers/rules/read_base.lua`, `controllers/rules/upkeep_queue.lua`, `controllers/rules/stock_chests.lua`, `controllers/rules.lua`,
  `control.lua`, `controllers/CLAUDE.md`, `blueprints/src/plastic-plant.json`, `tests/unit_runner.lua`, `tests/unit/chests_test.lua`,
  `tests/unit/read_base_test.lua`, `tests/unit/upkeep_queue_test.lua`. The other changed files of the tree (tools, docs, reports,
  `.gitignore`) are not the game's.
- Saves of it, minutes 60-220: `saves/` in that folder.

### For the next rounds

- Next analyst: why the second iron line leaves only about 1.2 plates/s (it feeds the red circuit lines too);
  a save at minute 145 or later would show the lanes. Rates are read from 20 min after a block is through.
- The bot carries the steel block's coal by hand, and its steel comes off the iron line (beside the user's
  decision of 2026-12-18).
- Time only, not worked on: blue machines still lack engines at times.

## User decisions, 2026-12-24

- A new placement rule approved: the spots of all iron drill pairs are chosen together, so steel runs on its own
  ore (trial: `.claude/runs/2026-12-23-production-science/own-ore.md`). Planned in
  `.claude/runs/2026-12-24-iron-pairs/plan.md`: does not pass today, not in the tree.
- A new router constraint approved: a belt may not cover another port of its own two blocks; tried
  (`.claude/runs/2026-12-24-belt-ports/`), then reverted on the user's answer (seed 42 got worse). The iron pair rule
  stays out; a free strip for belts beside a block's ends, which it may need (a guess), is not asked or started.
- Headless saves with a quick check from a save: done and committed (54abd99, 18e7f96;
  `.claude/runs/2026-12-24-saves/report.md`). A stage added after a save gets no planned belts.
  Saves of seed 4 at minutes 60, 90, 110, 125, 150, 180 (made from 54abd99): `.claude/saves/2026-12-24-seed4/`.

## Attempts

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 1 | No hand supply for a pack whose blueprint is still to be built, also while a stage waits for its proof | `engines` resumes, `blue` is built, chemical 80.3 ± 3, `processing-unit` reached by ~140 | checker passed, but game2 stalled at minute 110 as before: `step` saw packs still to come only in `blueprint.packs` (labs), `BlueScienceLine2` leaves them in a chest (`outputs`) | no |
| 2 | Attempt 1 plus `packs_of` (`packs` + `outputs`) | as in 1 | old stall gone (`engines` resumed 90.2, `blue` built), chemical 80.3, `processing-unit` 79 %, new endless wait at 125.3; ~140 prediction failed | yes, b536307 (judgement call) |
| 3 | `ResearchTask.carried` no longer sends the bot to gather a machine-only item (`engine-unit`) | engine wait gone | wait gone, another took its place; chemical 80.3, `processing-unit` 79 %, stalled 142.7, 284 blue packs, same as b536307 | no |
| 4 | No well that would stretch the crude network past the pipeline limit (`.claude/runs/2026-12-23-gas/`) | `processing-unit` about 132 (127-139); chemical 80.3 ± 3; `wells` through at 98-103 | gas fixed; chemical 80.3, `wells` 105.2, `processing-unit` 47 % (79 % before), stalled 134.8, 322 blue packs | no |
| 5 | A research step that does not end starves the upkeep, `carry_packs` with it: ask all upkeep after 2 min with none, with the gas patch of 4 (`.claude/runs/2026-12-23-carry/`) | `processing-unit` about 131 (126-137); chemical 80.3 ± 3; blue packs into labs by 119 | `processing-unit` reached at 130.4, chemical 80.3, 316 blue packs; blue rounds into labs from 118.0 | yes, 6d24b31 |
| 6 | A block fed by a pass-through is moved to the makers after placing (`Plan:reseat`): `engines-3` gets a belt to `blue-2` | blue packs 9 -> ~12 a minute; chemical 80.7 ± 3, `processing-unit` ~129, utility ~185 (180-191), rocket fuel ~210; refuted: utility after 195 | `utility-science-pack` 187.4 (204.9), 11.5 packs a minute; `rocket-fuel` not reached, stalled 231.9 at 95 % (bot shut in); chemical 80.7, `processing-unit` 132.3 | no |
| 7 | `squeeze_out` ends only where the open ground goes on (`SQUEEZE_ON` = 4), with the engine belt patch of 6 (`.claude/runs/2026-12-23-shut-in/`) | chemical 80.7 ± 3, `processing-unit` 132 ± 3, utility 187 (183-192), rocket fuel 213 (209-219); refuted: utility after 195, rocket fuel not reached or after 235 | chemical 80.7, `processing-unit` 132.2, `utility-science-pack` 186.9, `rocket-fuel` 211.8; squeezed out of the pocket of 6, no stall; 12.0 blue packs a minute | yes, b304417 |
| 8 | No engine gather that stops a new stage: `ResearchTask` skips inputs whose line is laid or that have no source; no hand supply of packs a feed cannot find (`.claude/runs/2026-12-23-silo-order/`) | chemical 80.7, `processing-unit` 132, utility 187, rocket fuel 212 (all ± 3); refuted: an engine gather over a minute, a wait of ~10 min after 135 | `ResearchTask` wait gone, but `CarryPacks` crafts packs by hand: engine wait 220.5-230.4; 80.7 / 130.7 / 185.7 / 211.5 (noise), `rocket-silo` not reached | yes, a17024b (rejected by the judge, accepted by the user's decision of 2026-12-23) |
| 9 | `CarryPacks` takes only packs that exist (inventory and chests), never crafts them (`.claude/runs/2026-12-23-pack-gather/`) | no engine gather or wait, milestones equal (noise) | gone: same as attempt 8 to 220.5, then packs collected instead of a 10 min engine wait; 80.7 / 130.7 / 185.7 / 211.5; `railway` 231.3 (237.0), stalled 300.3 for lack of production packs | yes, 758bc80 (proven stall removed) |
| 10 | Checkpoint 1: `SteelFurnaceLine` off the second iron line, coal from a chest the bot stocks (`.claude/runs/2026-12-23-production-science/`) | 55 steel a minute; stage through 136-142; milestones noise | stage 115.7-121.7; 56 a minute in 122-132, about 14 from 141; 80.7 / 130.4 / 185.4 / 210.1; stalled 302.6 | yes, 4336045 (checkpoint 1) |
| 11 | A belt may not cover another port of its own two blocks, so the iron pair rule passes (`.claude/runs/2026-12-24-belt-ports/`) | the pair rule passes, no planner map worse | planner only, no game: seed 42 loses 3 belts and 4 heads (none before); `keep-room.js` better in 6 of 20 cases, worse in 2; with 13 labs kept seeds 1 / 4 lose 1 / 3 belts | no (the user: revert) |

Attempt 2 was accepted on a judgement call: further on the leg to the next milestone than HEAD (0 % to 79 %) with
nothing earlier later; read strictly ("one more milestone reached") it is a rejection, and it is not ahead of 139.3.
Seven rules: 1 (order), 6, 7 not worse (planner inputs unchanged); not checked: 1 by machines, 2, 3 "без дела", 4, 5,
6 and 7 on a built base (all need a save).

The run after 5 (no change, a replay of 6d24b31): `processing-unit` 131.7 against 130.4 (noise), two new milestones.
Seven rules: none worse (no change); 1 and 3 have a fault seen (`engines-3` product has no taker); 2, 4-7 not checked
on that base (need a save).

Attempt 7, seven rules: 1 passes without a game, 7 not worse; 6: the excess share not checked, in the plan belts
+1.3 / +1.1 / -0.1 / +1.1 % (seeds 1 / 4 / 42 / 950356627, on seed 4 the added line; judged not worse), walk shorter; not
checked: 1 by machines, 2, 3, 4, 5 (need a save).

Attempt 8, seven rules: 1 passes without a game, 7 not worse (equal; its known failure stays); 6 plan belts unchanged,
excess share not checked; not checked: 1 by machines, 2, 3, 4, 5, 6 excess (need a save).

Attempt 9, seven rules: 1 passes by the order, 7 not worse (same bytes; its known failure stays), 3 no new blueprint;
not checked: 1 by machines, 2, 3 "без дела", 4, 5, 6 excess (need a save).

Attempt 10, seven rules: none worse; 1 passes by the order, 3 the block works; not checked: 1 by machines, 2,
3 "без дела", 4, 5, 6 excess (need a save); 7's known failure stays.

## Rejected

- Attempt 1 (hand supply off only via stages' `ahead`): game2 stalled at minute 110, as before; cause incomplete.
- Attempt 3 (`carried` skips machine-only inputs): game4 = game3 (80.3, 79 %, stalled 142.7, 284 packs); kept as `.claude/runs/2026-12-23-engine-wait/change.patch`.
- Attempt 4 (no well past the pipeline extent): 80.3, 47 % against 79 %, stalled 134.8, 322 packs; the gas is fixed, `change.patch` kept for re-use.
- Attempt 6 (`Plan:reseat`, engine belt): utility 187.4 against 204.9, but `rocket-fuel` not reached (stalled 231.9, 95 %; 238.3 before), bot shut in; `.claude/runs/2026-12-23-engine-belt/change.patch` kept, to be re-used with the next fix.
- Attempt 11 ("a belt keeps off the other ports of its own two blocks", both variants: all ports; ports of another item only): seed 42 loses 3 belts and 4 heads; the iron pair rule still fails; `change.patch` kept.

## Stop-and-ask count

- Rejected in a row at the current blocker (checkpoint 2): 1 of 3.
- Iterations in a row that changed neither the milestone, the checkpoint nor the cause: 1 of 2 (attempt 11;
  reset before by the user's answer of 2026-12-23).

## Questions for the user

None open.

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
