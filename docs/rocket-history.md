# Rocket loop history

Old attempts, moved out of `docs/rocket-state.md`.

## Attempts 1-9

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

## Attempts 10-11

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 10 | Checkpoint 1: `SteelFurnaceLine` off the second iron line, coal from a chest the bot stocks (`.claude/runs/2026-12-23-production-science/`) | 55 steel a minute; stage through 136-142; milestones noise | stage 115.7-121.7; 56 a minute in 122-132, about 14 from 141; 80.7 / 130.4 / 185.4 / 210.1; stalled 302.6 | yes, 4336045 (checkpoint 1) |
| 11 | A belt may not cover another port of its own two blocks, so the iron pair rule passes (`.claude/runs/2026-12-24-belt-ports/`) | the pair rule passes, no planner map worse | planner only, no game: seed 42 loses 3 belts and 4 heads (none before); `keep-room.js` better in 6 of 20 cases, worse in 2; with 13 labs kept seeds 1 / 4 lose 1 / 3 belts | no (the user: revert) |

## Attempt 12

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 12 | Checkpoint 2: red circuits for production science (`.claude/runs/2026-12-24-red-circuits/plan.md`), played with the bot's reading and the upkeep queue (`.claude/runs/2026-12-25-queue/`) | 45-48 circuits a minute, then about 40; `modules` through by 131 | 47.3 at most, 33-39 from 270; `modules` 224.8; milestones as the best run, stalled 301.3; rule 7 worse in 3 of 20 (the user: accept) | yes, e58d73d (checkpoint 2) |

Attempt 12, seven rules: 1, 4, 6 not worse, 2 read, 3 passes, 5 not compared, 7 worse in 3 of 20 (the user: accept).

## Attempts 13-14

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 13 | Checkpoint 3: production science in the order, late stages placed last (`.claude/runs/2026-12-25-production-pack/`) | first pack in a lab; no milestone or checkpoint lost | checkpoint 3 shown (30 made, 12 in labs); checkpoint 1 lost (+22 steel a minute, 36 asked): coal of the new power row on the iron belt; same milestones, stalled 290.8 | no (the user: A), `change.patch` kept |
| 14 | Checkpoint 3 again: attempt 13's patch, the power row's coal belt ending under its last inserter, a join check, a walk that ends in reach (`.claude/runs/2026-12-26-coal-join/`) | no coal on the iron belt; checkpoints 1 (at least 58 steel a minute), 2 and 3, no milestone lost | all true: 0 lanes with two items, steel +77, circuits 46.6, 112 packs in labs; milestones to `rocket-fuel`, stalled 300.5; rule 7 worse in 2 of 20, power row's free end 8 -> 0, two joins on seed 1 | yes, 7b84c97 (checkpoint 3; the user: accept) |

Seven rules of 14: 1 passes by the order, not measured in a game; 2 passes on seed 4, seed 1 two joins (the user's word);
3 passes; 4 older blocks unchanged, the pack block 17 % cut, over 5 % as before; 5 passes in part (`history` not run);
6 not worse, excess 11 -> 9 %, still over 3 %; 7 worse in 2 of 20 and the power row's free end 8 -> 0 (the user: accept).

## Attempt 15

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 15 | Checkpoint 4a: red circuits split to the electric furnaces, the module line wider, belt ends turned off foreign belts (`.claude/runs/2026-12-26-checkpoint-4/`) | packs go on for 60 min; 100 or more circuits into the furnaces in 20 min; 4-6 packs a minute, 4b probably not | 4a true; circuits 210, 205; 7.95 a minute; milestones as the best run, checkpoints 1-3 held, stalled 404.0; furnaces waiting for circuits under 20 % at first only | yes, b42945b (checkpoint 4a) |

Seven rules of 15, none worse:
1 not worse (still not under 10 %); 2 passes; 3 passes; 4 not worse, over 5 % on shared belts as before; 5 passes in part
(`history` not run); 6 not worse, excess 9 %, still over 3 %; 7 not worse, better in 2 of 20 planner cases (8 -> 10 stand).

## Attempt 16

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 16 | Checkpoint 5a: a plastic plant with a belt out, a steel chest at the block, a wider search for late belts (`.claude/runs/2026-12-26-after-4a/`) | structures made by machines within 20 min of its stage, no milestone or checkpoint lost | true: 108; plastic by belt, none by the bot; milestones as the best run, 1 +84, 2 47.2, 3 686 packs, 4a least 48; copper now the limit; stalled 400.3 | yes, e943b28 (checkpoint 5a) |

Seven rules of 16, none worse: 1 passes; 2 passes; 3 passes; 4 not worse, the new block 10 % cut (over 5 %, shared belts); 5 passes
in part (`history` not run); 6 not worse, excess 9 %, still over 3 %; 7 not worse, 10 of 20 cases stand, the same ones.

## Attempt 17

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 17 | Checkpoint 5b: `AcidPlant` and `ProcessorLine` last in the order, iron by hand (`.claude/runs/2026-12-26-processing-units/`) | a unit by 345, then some 40 and full output; no milestone or checkpoint lost | 34 made; milestones as the best run, 1 +76, 2 49.9, 3 756 packs, 4a least 45, 5a 109; gas drained from 345; stalled 404.2 | yes, 6a0c8ae (checkpoint 5b; the user: accept) |

Seven rules of 17 (seed 4 on the base, four maps in the plan): 1 passes; 2 not worse; 3 passes; 4 passes, the processor block 4 % cut;
5 passes in part (`history` not run); 6 worse, excess 9 -> 10 % (the user: accept); 7 worse on seed 4 (the user: accept),
the same 10 of 20 planner cases stand.

## Questions answered 2026-12-23 and 2026-12-25 (moved from the state)

Answered 2026-12-25:
- The red circuits round makes rule 7 (ground kept for later) worse in 3 of 20 planner cases, all of which failed before: 950356627 iron
  and all, 42 all (better in 3: seed 4 power, seed 1 all, 950356627 labs). Accept it all the same? Yes ("Принять"): these three cases do
  not keep the round out. The word is for them only: the verdict on the game stays the judge's, and anything else worse is asked anew.

Answered 2026-12-23:
- Go on with the order for production science? Yes: the missing sciences are to be built, production first, then
  utility. The stop on "two iterations with nothing changed" follows the revised `docs/rocket-loop.md` (b687c17):
  a change of checkpoint counts.
- May a fix that removes a proven stall and worsens no rule, but moves no milestone, be accepted? Yes; step 6 of
  `docs/rocket-loop.md` says so now, and attempt 8 is accepted.
- The `rocket` scenario's limit: raised from 240 to 480 min.

## Attempt 18

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 18 | Checkpoint 5c: `BatteryPlant`, stage `batteries` last in `rocket-silo` (`.claude/runs/2026-12-26-battery/`) | a battery by 337; 4a and the milestones kept | 0 made; milestones, 1 +76, 2 49.9, 3 234 packs in labs, 5a 109, 5b 4; 4a lost (255 packs, none after 302), new stall 322.2: the bot in the slit | no (1 of 3 at 5c), `change.patch` kept |

Seven rules of 18 (four maps in the plan; the block not checked on a base): 1 passes; 2, 4, 5 not checked for the block; 3
not worse; 6 not worse, excess 10 % (limit 3 %); 7 not worse.

The stall that rejected it (`.claude/runs/2026-12-26-battery/`, `verdict.md` section 2): a fault of the code accepted then; in
the 0.5 slit between two engines of the power row the pathfinder had no route and `squeeze_out` found no way, the furnace
collecting never ended. Repeat: `saves/seed-4-min300.zip` of that folder played on to 304, the log has "(51.1, 27.0)".
Mended in attempt 19 (c5ccb9a).

## User decisions, 2026-12-24

- A new placement rule approved: the spots of all iron drill pairs are chosen together, so steel runs on its own
  ore (trial: `.claude/runs/2026-12-23-production-science/own-ore.md`). Planned in
  `.claude/runs/2026-12-24-iron-pairs/plan.md`: does not pass today, not in the tree.
- A new router constraint approved: a belt may not cover another port of its own two blocks; tried
  (`.claude/runs/2026-12-24-belt-ports/`), then reverted on the user's answer (seed 42 got worse). The iron pair rule
  stays out; a free strip for belts beside a block's ends, which it may need (a guess), is not asked or started.
- Headless saves with a quick check from a save: committed (54abd99, 18e7f96). A stage added after a save gets no
  planned belts.

## Questions answered 2026-12-26 (moved from the state)

Answered 2026-12-26:
- Production science, placement: A (the first try's code) or B (the late stages `bricks` and `production` are placed last and move
  nothing placed before)? B ("Давай вариант Б"): the new placement rule is approved. Taken with it, rule 7 only: seed 4 `all` (did not
  stand before either), seed 1 `labs` loses the red circuit belt, the first try's three gains are gone. Anything else worse is asked anew.
- The game shows checkpoint 3 but loses checkpoint 1: accept? No ("давай А"): keep the code as a patch, fix the end of the coal
  belt, add a check for such joins on all four maps, play again from the start.
