# Rocket loop state

Branch `rocket-loop`. Rules of an iteration: `docs/rocket-loop.md`.

## Where the bot stands

- Minutes here are a record: since 2026-12-25 (user) they accept or reject nothing (`docs/rocket-loop.md`, "Goal").
- Last milestone reached: `rocket-fuel`, minute 207.2; `utility-science-pack` 181.3, `processing-unit` 127.2,
  chemical 81.5 (seed 4, one game, `-Scenario rocket`, limit 480). `rocket-silo` not reached.
- Best run: `.claude/runs/2026-12-26-after-4a/`, accepted code e943b28. Saves of that game, minutes 60-350:
  `saves/` in that folder (their `made.txt` names 408800c plus the files since committed as e943b28).
- How it ended: stalled at 400.3 in `land-mine`, the same end as the run before (military packs by hand). The one
  research left on the way is `rocket-silo`, which needs 1000 utility packs nobody makes (5b-5e).
- `.claude/saves/` is stale: make anew before a step needs one ("Runs from a save"), or use the best run's.

## Current blocker and checkpoints

Production packs stand in the order and last, too slowly (723 made of 1600); nothing makes utility packs (1000 needed).
To be built (user, 2026-12-23), production first. Checkpoints (seed 4, `-Scenario rocket`, from the start; in the order
to be reached: a maker before its taker; among equals, the one that needs least that is new):

| # | Checkpoint | Number | State |
|---|---|---|---|
| 1 | steel on a belt from its own block | +36 a minute over before, 10 min mean | reached; b42945b: +76 (98.6 at 241) |
| 2 | red circuits | 45 a minute, 10 min mean | reached; b42945b: 48.9 at 277 |
| 3 | first production pack in a lab | 1 | reached; b42945b: 723 made, 713 into labs |
| 4a | production packs go on | from the first pack made, at least one made by machines in every 10 minutes for 60 minutes | reached, b42945b: first at 267, least in any 10 minutes of the next 60: 42; none without up to the end |
| 5a | low density structure made by machines, its plastic brought by belt | 1 | reached, e943b28: 108 made (first 79 at 300); then stands full, nobody takes it before 5e |
| 5b | processing unit made by machines | 1 | open, next; new: sulfuric acid by pipe from a shore plant; red circuits by belt to a third taker |
| 5c | battery made by machines | 1 | new: a second taker on the acid |
| 5d | lubricant in a tank, made by the base | 1 | new: advanced oil, water by pipe, two fluids into one blueprint, several out (`oil-mod-needs.txt`); may need splitting by its own planner |
| 5e | first utility pack in a lab (the old 5) | 1 | new: green circuits on a belt (no blueprint yet), frames, `UtilityScienceLine` |
| 4b | production packs, 8 a minute, 20 min mean | unchanged (the old 4) | open, later; b42945b: 7.95 (159 packs in 280-300), does not last (6.9 at 320, 6.0 at 340) |
| 5f | utility packs go on | from the first pack made, one or more made by machines in every 10 minutes for 60 minutes | new: crude, copper, red circuits |
| 6 | `rocket-silo` | reached | |

- 4b is kept for later, not a gate (`plan.md`, section 1): at 0 utility packs a minute no rate of production packs reaches
  `rocket-silo`; after minute 362 only `rocket-silo` takes production packs, and it waits for utility packs.
- 4b is work again when a run shows production packs as the last to arrive (utility packs in the labs, production packs
  short), or when a run is cut off by its limit with research going on. Until then it is not "the first checkpoint not
  reached" (`watch-plan.md`).
- 4 split in two (2026-12-26, the round's `plan.md`): 8 a minute is held by two separate lacks, red circuits and steel,
  and one round clears one; this round's change is for the circuits.
- Deadlines taken out 2026-12-25 (user: first the rocket, then speed). 2 and 4b are rates: a slower flow does too, if the packs still
  come before the run's limit (480 min). By the recipes `rocket-silo` takes about 5300 red circuits for its 1600 production packs.

### What holds 5b and after (`.claude/runs/2026-12-26-after-4a/verdict.md`, `watch-verdict.md`; one game)

- **Copper ore is the limit:** all 240 plates a minute are used, the 8 electric drills on the patch work all the time.
  Before the change copper lay full on 50 % of its lanes, now it runs thin on 79 % (337). The module line already
  starves (0.8 modules a minute against 2.0 in 362-399; 141 ready at 385). A processing unit takes 20 green circuits,
  from the same copper: one unit may do for 5b; 5e, 5f and 4a going on need more ore.
- **5f, gas:** the tanks are empty at about 404 at today's use (estimate), about 58 plastic a minute after that; then
  the structures' belt takes from the circuits. Crude comes before the plant's inserter.
- Rule 7 on seed 4, not worse (watchman): two rows lost their only long free side (4 old labs 60+ -> 12, red science
  60+ -> 6; green science 9 -> 5). This **rests on no growth being due** for them: if `rocket-silo` gets a higher
  rate, red and green must grow, and rule 7 is judged anew.
- Seen, not repaired: at 82.6 a pole on a planned tile of `circuits#1` made the bot move the half-built block 9 tiles.

### What holds 4b, for when it returns (`.claude/runs/2026-12-26-checkpoint-4/verdict.md`, `watch-verdict.md`; one game)

- Plastic for the red circuits, minutes 295-350: 74-76 a minute reach circuit machines that want 250-261, the plant's
  one way out (a long-handed inserter) is 72 a minute. Start at it, then at crude.
- Then iron ore for steel block 1 (355 on). From 362 only `rocket-silo` takes production packs, and it waits for
  utility packs; at 6.3 a minute its 1000 take about 160 minutes, the limit is 480.
- No joins left on the four planner maps (seed 42 fails on `RedScienceAtColumn`). Rule 7, told: the blue science row's
  free north end 32 -> 0 tiles; its south end stays free for 60+.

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
| 15 | Checkpoint 4a: red circuits split to the electric furnaces, the module line wider, belt ends turned off foreign belts (`.claude/runs/2026-12-26-checkpoint-4/`) | packs go on for 60 min; 100 or more circuits into the furnaces in 20 min; 4-6 packs a minute, 4b probably not | 4a true; circuits 210, 205; 7.95 a minute; milestones as the best run, checkpoints 1-3 held, stalled 404.0; furnaces waiting for circuits under 20 % at first only | yes, b42945b (checkpoint 4a) |
| 16 | Checkpoint 5a: a plastic plant with a belt out, a steel chest at the block, a wider search for late belts (`.claude/runs/2026-12-26-after-4a/`) | structures made by machines within 20 min of its stage, no milestone or checkpoint lost | true: 108; plastic by belt, none by the bot; milestones as the best run, 1 +84, 2 47.2, 3 686 packs, 4a least 48; copper now the limit; stalled 400.3 | yes, e943b28 (checkpoint 5a) |

Attempts 1-14 and the seven rules of attempts 1-10, 12 and 14: `docs/rocket-history.md`. Of 15, none worse:
1 not worse (still not under 10 %); 2 passes; 3 passes; 4 not worse, over 5 % on shared belts as before; 5 passes in part
(`history` not run); 6 not worse, excess 9 %, still over 3 %; 7 not worse, better in 2 of 20 planner cases (8 -> 10 stand).
Of 16, none worse: 1 passes; 2 passes; 3 passes; 4 not worse, the new block 10 % cut (over 5 %, shared belts); 5 passes
in part (`history` not run); 6 not worse, excess 9 %, still over 3 %; 7 not worse, 10 of 20 cases stand, the same ones.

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

- Rejected in a row at the current checkpoint (5b): 0 of 3.
- Iterations in a row that changed neither the milestone, the checkpoint nor the cause: 0 of 2.

## Questions for the user

Open, holds nothing yet:
- The limit of 480 minutes (`plan.md`, section 7). Not reached: the last game stalled at 404. It will matter at 5f: 1000
  utility packs from about minute 330 need 6.7 a minute, and the silo, the rocket parts and the launch come after them.
  Once a run is cut off with packs still going into the labs: (a) keep 480 and raise the rates, (b) raise it, to 720 for
  example, (c) no limit but the 20-minute stall. Recommended: (b), asked when it happens.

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
