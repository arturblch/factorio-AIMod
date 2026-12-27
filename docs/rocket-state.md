# Rocket loop state

Branch `rocket-loop`. Rules of an iteration: `docs/rocket-loop.md`.

## Where the bot stands

- Minutes here are a record: since 2026-12-25 (user) they accept or reject nothing (`docs/rocket-loop.md`, "Goal").
- Last milestone reached: `rocket-fuel`, minute 206.3; `utility-science-pack` 181.6, `processing-unit` 126.5,
  chemical 81.5 (seed 4, one game, `-Scenario rocket`, limit 480). `rocket-silo` not reached.
- Best run: `.claude/runs/2026-12-26-processing-units/`, accepted code 6a0c8ae. Saves of that game, minutes 60-385:
  `saves/` in that folder (their `made.txt` names 2a3266d plus the files since committed as 6a0c8ae).
- How it ended: stalled at 404.2 in `land-mine`, the same end as the run before (military packs by hand). The one
  research left on the way is `rocket-silo`, which needs 1000 utility packs nobody makes (5c-5e).
- `.claude/saves/` is stale: make anew before a step needs one ("Runs from a save"), or use the best run's.
- 9597283 (2026-12-27, user, outside the rounds): shorter, quicker code, the accepted game to the byte (`.claude/runs/2026-12-27-code-speed/result.md`);
  best run, saves, snapshots stay valid, compare with 6a0c8ae as before; line numbers in earlier rounds' files are of the old code.

## Current blocker and checkpoints

Production packs stand in the order and last, too slowly (756 made of 1600); nothing makes utility packs (1000 needed).
To be built (user, 2026-12-23), production first. Checkpoints (seed 4, `-Scenario rocket`, from the start; in the order
to be reached: a maker before its taker; among equals, the one that needs least that is new):

| # | Checkpoint | Number | State |
|---|---|---|---|
| 1 | steel on a belt from its own block | +36 a minute over before, 10 min mean | reached; b42945b: +76 (98.6 at 241) |
| 2 | red circuits | 45 a minute, 10 min mean | reached; b42945b: 48.9 at 277 |
| 3 | first production pack in a lab | 1 | reached; b42945b: 723 made, 713 into labs |
| 4a | production packs go on | from the first pack made, at least one made by machines in every 10 minutes for 60 minutes | reached, b42945b: first at 267, least in any 10 minutes of the next 60: 42; none without up to the end |
| 5a | low density structure made by machines, its plastic brought by belt | 1 | reached, e943b28: 108 made (first 79 at 300); then stands full, nobody takes it before 5e |
| 5b | processing unit made by machines | 1 | reached, 6a0c8ae: 34 made (first by 301); then both machines stand full, nobody takes units before 5e |
| 5c | battery made by machines | 1 | open; 18 rejected, the block untried in a game; after the stall below |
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

### The next round's blocker: the bot stalls between two steam engines (`.claude/runs/2026-12-26-battery/`)

- Round under way: `.claude/runs/2026-12-27-bot-stuck/` (`analysis.md` done, the planner at work).
- An older fault of the accepted code (`verdict.md` section 2, `watch-verdict.md`; proved on the best run's save too): in
  the 0.5 slit between two engines of the power row the pathfinder has no route and `squeeze_out` finds no way; the
  furnace collecting then never ends (a round of 11 takes 70 s, the unreachable mark lasts 60 s).
- With the battery patch in, the same tree plays the same game and runs into it at 302.25, so it comes before 5c.
  Repeat: `saves/seed-4-min300.zip` of that folder played on to 304 (under a minute); the log then has "(51.1, 27.0)".
- The battery block: not refuted, untried in a game; `change.patch` of that folder is kept, to be used again.
- Not measured: how he got in; that the `batteries` stage would have had its turn, or that 5c comes, without the trap;
  acid to a second taker; sulfur rounds by the acid's level; rules 2, 4, 5 for the block on a base; the critical path.

### What holds 5c and after (`.claude/runs/2026-12-26-processing-units/verdict.md`, `watch-verdict.md`; one game)

- **Gas, shared by acid, plastic and the rest:** `AcidPlant` works until its tank is full and the bot keeps its sulfur chest
  stocked (35 rounds, the plan 1-2), so from about 345 the tanks are empty: plastic 75 -> 40 a minute, red circuits
  36 -> 21 to the end. No checkpoint falls by its wording; 5e, 5f and 4b live on both. For 5c: acid lies ready (11870
  in the tank), the sulfur the plant takes has to follow what the units use, before anything else is hung on gas.
- **Copper ore holds processing units:** about 26 of 216 plates a minute (0.7 units a minute); the 8 electric drills
  give 240 and all of it is used. Enough for 5e (34 units lie ready); 5f and `rocket-silo` (667 units for 1000 utility
  packs) need more ore first: 8 burner drills with their furnaces stand full on the patch, on no belt.
- **5f:** iron by belt instead of the chest the bot stocks (the next limit of `ProcessorLine`); crude.
- **Ground on seed 4, to be mended when copper is redone:** the 16-lab row's free sides 60+ and 70 -> 4 and 9 tiles (the
  copper belt; about 12 more labs fit beside it, up to 59 may be needed); the red circuit row's free side 60+ -> 5.
- Seen, not repaired (the run before): a pole on a planned tile of `circuits#1` made the bot move the half-built block 9 tiles.

### What holds 4b, for when it returns (`.claude/runs/2026-12-26-checkpoint-4/verdict.md`, `watch-verdict.md`; one game)

- Plastic for the red circuits, minutes 295-350: 74-76 a minute reach circuit machines that want 250-261, the plant's
  one way out (a long-handed inserter) is 72 a minute. Start at it, then at crude.
- Then iron ore for steel block 1 (355 on). From 362 only `rocket-silo` takes production packs, and it waits for
  utility packs; at 6.3 a minute its 1000 take about 160 minutes, the limit is 480.
- No joins left on the four planner maps (seed 42 fails on `RedScienceAtColumn`).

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
- "Принять круг с теснотой у лабораторий и красных схем на карте 4 и закоммитить его в ветку `rocket-loop` без отправки
  на сервер?": "Да". Covers, on seed 4, for that round only: the two free sides above, excess belt length 9 -> 10 %
  (limit 3 %), the acid plant draining the gas. No change of the rules or thresholds, no consent to later worsening
  (`.claude/runs/2026-12-26-processing-units/user-decision.md`).

## Attempts

| # | Hypothesis | Prediction | Result | Accepted |
|---|---|---|---|---|
| 18 | Checkpoint 5c: `BatteryPlant`, stage `batteries` last in `rocket-silo` (`.claude/runs/2026-12-26-battery/`) | a battery by 337; 4a and the milestones kept | 0 made; milestones, 1 +76, 2 49.9, 3 234 packs in labs, 5a 109, 5b 4; 4a lost (255 packs, none after 302), new stall 322.2: the bot in the slit | no (1 of 3 at 5c), `change.patch` kept |

Attempts 1-17 and the seven rules of attempts 1-10, 12 and 14-17: `docs/rocket-history.md`.
Of 18 (four maps in the plan; the block not checked on a base): 1 passes; 2, 4, 5 not checked for the block; 3 not worse;
6 not worse, excess 10 % (limit 3 %); 7 not worse.

## Rejected

- Attempt 1 (hand supply off only via stages' `ahead`): game2 stalled at minute 110, as before; cause incomplete.
- Attempt 3 (`carried` skips machine-only inputs): game4 = game3 (80.3, 79 %, stalled 142.7, 284 packs); kept as `.claude/runs/2026-12-23-engine-wait/change.patch`.
- Attempt 4 (no well past the pipeline extent): 80.3, 47 % against 79 %, stalled 134.8, 322 packs; the gas is fixed, `change.patch` kept for re-use.
- Attempt 6 (`Plan:reseat`, engine belt): utility 187.4 against 204.9, but `rocket-fuel` not reached (stalled 231.9, 95 %; 238.3 before), bot shut in; `.claude/runs/2026-12-23-engine-belt/change.patch` kept, to be re-used with the next fix.
- Attempt 11 ("a belt keeps off the other ports of its own two blocks", both variants: all ports; ports of another item only): seed 42 loses 3 belts and 4 heads; the iron pair rule still fails; `change.patch` kept.
- Attempt 13 (production science in the order): milestones as the best run (80.0 / 126.2 / 180.8 / 205.6); checkpoint 1 lost, +22.2 steel a
  minute against +77; rule 2 worse (129 tiles of lane with two items), rule 7 worse in 2 of 20 (the user's word covers these);
  `change.patch` kept, to be re-used with the fix.
- Attempt 18 (the battery block): 5c not reached and 4a lost by the older stall, not by the block; `change.patch` kept.

## Stop-and-ask count

- Rejected in a row at the current checkpoint (5c): 1 of 3.
- Iterations in a row that changed neither the milestone, the checkpoint nor the cause: 0 of 2 (18 changed the cause).

## Questions for the user

Open, holds nothing yet:
- The limit of 480 minutes (`plan.md`, section 7). Not reached: the last game stalled at 404. It will matter at 5f: 1000
  utility packs from about minute 330 need 6.7 a minute, and the silo, the rocket parts and the launch come after them.
  Production packs come at 6.4 a minute now.
  Once a run is cut off with packs still going into the labs: (a) keep 480 and raise the rates, (b) raise it, to 720 for
  example, (c) no limit but the 20-minute stall. Recommended: (b), asked when it happens.

Answered 2026-12-26:
- Production science, placement: A (the first try's code) or B (the late stages `bricks` and `production` are placed last and move
  nothing placed before)? B ("Давай вариант Б"): the new placement rule is approved. Taken with it, rule 7 only: seed 4 `all` (did not
  stand before either), seed 1 `labs` loses the red circuit belt, the first try's three gains are gone. Anything else worse is asked anew.
- The game shows checkpoint 3 but loses checkpoint 1: accept? No ("давай А"): keep the code as a patch, fix the end of the coal
  belt, add a check for such joins on all four maps, play again from the start.

Answers of 2026-12-23 and 2026-12-25: `docs/rocket-history.md`.
