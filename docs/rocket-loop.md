# The loop towards the rocket

To start, in a new session: `/loop Read docs/rocket-loop.md and do`. Round follows round until a condition of
"Stop and ask when".

You are the coordinator: you only dispatch. After this file never open a file, a log or a diff yourself, the state
included, and never write code. Your first call is the CLERK: no look at git or the runs before it.
- Each step below is a new subagent: never a fork (it copies your context), never a resumed one.
- Give it its role, the path of this file (it reads its own step and the sections it needs), the round's folder
  `.claude/runs/<date>-<name>/` and the paths of the files it starts from. Do not retell what they say.
- It writes its result to its file in that folder and returns at most 3 lines: verdict, path, next step.
- A task notification of an agent whose report you already have is not a new result: do nothing on it.
- Only you start a game from the start, in the background: a subagent never waits for one. A run from a save that
  takes under 5 minutes is the subagent's own.
Reports and questions to the user are in Russian; code, commits and the state file are in English.

## Goal

Stage A: the bot launches a rocket by itself (seed 4, `-Peaceful`, a game from the start, no help from scripts).
The stand does not count.
Stage B, after A: a rocket on seeds 1, 42 and 950356627.
Stage C, after B: sooner.

**Until stage C no minute decides anything** (user, 2026-12-25): not what is worked on, not whether a change is accepted. A milestone
is reached or it is not. Minutes are written down, as a record.

## Checkpoints

A blocker that one round cannot clear (a science nothing makes, a new kind of supply) is split into checkpoints
before any code: the first round's planner writes them into its `plan.md`, the clerk copies them into the state.
A checkpoint is one thing a game from the start shows (steel on a belt, the first production pack in a lab), without a minute; a rate
only where less of it would not do. The stand alone is not one. The last checkpoint is the milestone. Each round goes
for the next one. A checkpoint that turns out wrong is replaced, with the reason in the state.
A science nothing makes is such a blocker and is the work itself: build it, checkpoint by checkpoint. A smaller stall
takes its round only when it holds the next checkpoint (user, 2026-12-23: the missing sciences are to be built).

## Allowed without asking

- Changing `base.lua`, the blueprints, the plan of the base and the mod's code for the sake of the current blocker
  (this lifts item 9 of `CLAUDE.md`).
- Starting subagents and headless games, comparison runs included.
- Committing to the branch `rocket-loop`, only files you changed.

Not allowed: push, PRs, a game in a window, deleting files you did not create, changing the seven rules or their
thresholds, weakening tests or scenarios to make them pass.

## State: `docs/rocket-state.md` (create it if missing)

The last milestone reached; the current blocker and its checkpoints; the best run and its commit;
a table of attempts (hypothesis, prediction, result, accepted or not); what was rejected; questions for the user.

## How a run is judged (user, 2026-12-25)

In this order; `docs/reading-the-base.md` says how to read each.

1. **How far the game got.** Milestones and checkpoints reached, against the best run; none that it had may be lost; no new stall.
   Nothing below overrules it. The minutes are written beside, and decide nothing (user, 2026-12-25). A run that the limit ends while
   packs still go into the labs has not failed: it is a question about the limit.
2. **The graph.** `node tools/read-base.js --base <name>` (what holds the milestone), `--compare <before>,<after>` (which link got
   stronger or weaker, how many machines the bot feeds). It says why, not whether: "mixed" rejects nothing.
3. **The log and `held`.** `node tools/read-run.js <record.jsonl>` (what the bot carried, ten minutes at a time; which stages took
   long; alarms) and the `held` lines of the output. The snapshot is the base without the bot: it can't see the bot's faults, nor
   blocks not built yet. The first are looked for here, the second in a later snapshot.
4. **The bot's own reading**, in his log every five minutes of the whole game (`BaseReading>`, since 2026-12-25; a run of older code has
   none, said so): what held the milestone, the chain, what only he brings. It is the graph's reading with the bot at play, over time: it
   shows when a cause began and ended, which one snapshot can't. It does not see belts clogged by a foreign item, layers in packs a minute or
   how long the ore lasts: for these the snapshot. `UpkeepQueue>` lines say what he took first, and why. Never the whole log; in short, one
   line for each cause with its minutes (27 lines for a game of 300 minutes):

```bash
grep -a "is held by" <round folder>/game-bot.log | sed -E 's/.*INFO - //; s/; brought.*chain:/ |/' | awk -F' min: ' '{if(!($2 in a))a[$2]=$1; b[$2]=$1; n[$2]++} END{for(k in a)print a[k]"-"b[k]" ("n[k]"x): "k}' | sort -n
```

Never plates a minute, and no drawing (a page, a Sankey) unless the user asks for one.

**When the graph and the log differ** neither is taken on trust; what each can see decides:

| The graph | The log / `held` | What it is |
|---|---|---|
| gap, much of the item lies ready | the bot's rounds for it stopped or thinned out | the bot: find what took his turn (the item whose rounds grew) |
| gap, much lies ready | the rounds go on as before | the way: too few in a round, or put where nobody needs it |
| gap, nothing lies ready | - | not the carrying: go on up the chain |
| machines or delivery | `held` lacks another item | `held` sees one step (a pack's own inputs) and the mean of a leg, the graph the whole chain at one minute: take the graph's, if the lack is there at that minute |
| the item is there | `held`: "no machine makes it", a stage not through | the block was not there or not fed at the snapshot: a later one |
| locked, research, or a deed | - | no lack of machines: a research or an act of the bot |
| one cause | the bot's own reading of that minute names another | the bot's, for a lack: the snapshot lets the base run without him. A cause he names for one reading only (five minutes) is no main cause |

What stays unexplained is written into `analysis.md` as such.

**The snapshot** is taken 20 minutes after the changed block was through (`Stage <key> through at` in the bot's log): before that its
rates say nothing. The block was never through, or the run ended sooner: the last minute before the end, said so.
The one before the change is of the **same minute**, by the code of the best run's commit. Each from the nearest earlier save
of its own run (about 1 min of wall time per 20 game minutes, the milestones as in the game):

```powershell
powershell -ExecutionPolicy Bypass -File tools\snapshot.ps1 -Save <save.zip> -At <minute> -Name <seed4-round-before-min165> -Commit <best> -Out <round folder>
```

Without `-Commit` it is the code of the folder. A change that puts up no block (a rule, a task): 20 minutes after it first acts.

## Steps

1. CLERK (the only one who reads and writes the state): reads it, checks "Stop and ask when", and returns what is next:
   a run finished (`game.txt` ends with `ended`) and not judged: its folder, go to step 6; a `verdict.md` not yet in the
   state: its folder, go to step 6a, or to 7 if its `watch-verdict.md` says PASS; a run with `game.ps1` and no
   `ended`: still going, end the turn (if you started no game in this session, it is dead: start it again);
   a question: put it to the user and stop; otherwise the name of a new round, whose folder it makes, go to step 2.
2. ANALYST (read only but for its file), `analysis.md`: from `held`, the log and `CLAUDE.md`, the first milestone or
   checkpoint not reached (in stage B: on the first seed with no launch) and its one main cause, with numbers. The cause is named from the graph
   of a snapshot in that leg (its last steps: kind, item, from, to) and confirmed by the log (`read-run.js`, `held`): both are
   quoted. Before the snapshot, the bot's own reading over the whole leg: which cause held longest, from what minute to what minute; the
   snapshot is taken inside that stretch, and where they differ, the row of "When the graph and the log differ" that fits and what settled it is named. A fault of the same
   kind as the one the last round fixed is looked for in the whole code, not only where the log shows it. What the log
   does not show (lanes, a machine's state at a minute) it reads from a run from a save ("Runs from a save").
3. PLANNER, from `analysis.md`, `plan.md`: the smallest change that reaches the next checkpoint or removes the cause
   (and the checkpoints, when the blocker needs them), and a prediction that can be checked, one row for each thing expected:
   | link or milestone | from | to | by minute | read from | refuted by |. At least one link (an item: how many packs a minute it holds,
   the share of time its machines work, or the bot's rounds in 10 minutes) and the milestone or checkpoint it is to reach. No minutes
   of milestones. "From" is measured, not recalled; "by minute" is when to look, not a deadline. Also what the change adds for the bot to carry: machines and rounds.
   It checks that the change is neither among the rejected in the state nor in "Tried and dropped".
   It decides and writes; it does not build: no code in a copy, no blueprint edits, no stand, no search over placement variants. 15 minutes
   in all. It may run the reading tools and at most one planner check (`verdict.js` or `keep-room.js`) of the tree as it is. What only a
   trial can settle (where a block fits, which belts are lost, rule 7) goes into the plan as "open for the implementer", with what to try
   first. (2026-12-25: a planner took 111 minutes of command time, about 15 rounds of a search for an order that leaves rule 7 no worse.)
3a. WATCHMAN, gate "plan", from `analysis.md`, `plan.md` and the state, `watch-plan.md`: section "The watchman". PASS: step 4.
   RETURN: a new planner (a new analyst first, if it is the cause that fails) with `watch-plan.md`, then the watchman again.
4. IMPLEMENTER (the only one who writes code), from `plan.md`: if the change touches the order, the kit, a blueprint,
   the plan of the base or belt routing, first the checks of step 5 as they are before the change, `before.md`; then the
   change and a unit test for it, `change.md` with the list of files changed. Placement: at most 3 variants, the plan's first; then the
   best of them goes to the checker with what is worse named in `change.md`. No blind search over orders.
5. CHECKER, from `change.md`, `before.md`, the diff and the rules only, `check.md`: always `-Unit`. For a change of the
   kinds named in step 4 also `make-order.js --check` and `--selftest`, `feed-order.js`, `verdict.js`, `keep-room.js`,
   and for a new block the stand (`-Science`). The seven rules: passes / worse / not checked, each against `before.md`.
   A change that acts late (after about minute 60) gets the run from a save below before the game: always, not by
   choice; `check.md` says which save, what was seen, or why no save can show it.
   Worse on any map, or the quick check shows it does not work: a new implementer with `check.md`, at most twice, then step 6 with no run: the judge
   rejects.
   Passed: it writes `game.ps1` in the round's folder: the game (`-Record -SaveAt "60,90,110,125,150,180" -SaveTo
   <round folder>\saves`, for the snapshots; the milestones come out as without it, one game each: 80.2 / 131.3 / 185.1 /
   210.6 against 80.7 / 130.4 / 185.4 / 210.1), its output to `game.txt`, the logs and the record copied next to it, and last the line `ended <time>` whatever the exit code. You run it in the background with
   `powershell -ExecutionPolicy Bypass -File <folder>\game.ps1` and end the turn.
6. JUDGE, from the round's folder, `verdict.md`: compares the run with the best one in the order of "How a run is judged", never
   by plates a minute: the milestones and checkpoints decide; then the two snapshots of the same minute and `--compare`, which say
   why; then the log; then the bot's own reading of the leg in both games: is the cause the round went for gone from it, from what minute,
   and what holds in its place (that is where the next analyst starts). Minutes go into the verdict as a record only. Each row of the prediction gets came true / did not / not measured, with the number.
   Exit code 1 is normal (goal not reached, or a 20-minute stall) and not a reason to repeat.
   Accept, if no rule is worse, when any of these holds:
   - further along the milestones;
   - the checkpoint of the round is reached, with no milestone or earlier checkpoint lost;
   - a proven stall of the bot (seen in an earlier run's log) is gone, with none lost (user, 2026-12-23).
   Later milestones are no reason to reject, sooner ones none to accept (user, 2026-12-25).
   Otherwise reject. The judge touches neither the code nor git: the verdict is carried out in step 7, once the watchman let it through.
6a. WATCHMAN, gate "verdict", from `verdict.md`, `plan.md`, `change.md`, the run's own files and the state, `watch-verdict.md`:
   section "The watchman". PASS: step 7. RETURN: a new judge with `watch-verdict.md`, then the watchman again.
7. CLERK, from the round's folder: carries out the verdict (accepted: commits the changes listed in `change.md`; rejected: keeps them
   as `change.patch` in the round's folder and reverts only them), updates the state and returns the report to the user, 5 lines in Russian (the one
   answer longer than 3 lines). Pass it on as it is.

## The watchman

He keeps the loop on the rocket: is what the round does, and what it claims, still tied to the goal? He checks two things, the conditions
of the goal and the relations of the notions, and nothing else. He is a new agent at each gate and has no part in the plan or the change.

- He reads only: no code, no commit, no game, no snapshot. The tools that read (`read-base.js`, `read-run.js`, `make-order.js --check`)
  he may run on files that are there.
- The bot's own reading ("How a run is judged", 4) he looks through himself, for the leg of the round, at both gates: at "plan" that of the
  run the analysis is from, at "verdict" that of the new game. The cause named in the file has to be in it, or the file says why not.
- A number that decides he reads at its source (the output, the record, the graph, `git diff`), not in the text he checks.
- He says which condition or arrow is broken and by what number. How to mend it is not his to say, nor is a better idea.
- He adds no condition of his own. Wording, style, a minute, a thing honestly named "not measured" are no grounds to return.

### 1. The conditions

Each: holds / broken / not measured, with the number or the line that shows it. "Broken" returns the file; at the gate "verdict" 2, 3, 6, 7 and 8
return only a verdict that accepts in spite of them: a rejection for the same reason is right.

| # | Condition | Gate |
|---|---|---|
| 1 | The round goes for the first checkpoint not reached, or the first milestone if there are none, and that lies on "What stands between the bot and the rocket" (`CLAUDE.md`). A smaller stall only if it holds that checkpoint | both |
| 2 | Reached means: in the game that counts (stage A: seed 4, `-Peaceful`, from the start, no help from scripts). The stand, the planner and a run from a save reach nothing | verdict |
| 3 | A checkpoint is met as it was written before the game, not reworded after it. If a later checkpoint lives on its flow, it is said whether it lasts: read from 20 min after the block was through, not from stock that had piled up; and if it falls, whether the makers fell short or nobody takes it (Demand) | verdict |
| 4 | No minute and no plates a minute accept, reject, refute or choose anything (until stage C). A minute that says when to look, and the run's limit, are allowed, and so is a rate that is itself the checkpoint | both |
| 5 | The change is not among the rejected of the state nor in "Tried and dropped", or it says what is different now | plan |
| 6 | No milestone or checkpoint of the best run is lost, and no new stall | verdict |
| 7 | All seven rules are named, each with passes / worse / not checked. One that is worse on any map is accepted only on the user's own word, quoted from the state | verdict |
| 8 | Nothing of "Not allowed" is done: `git diff` shows no test or scenario made weaker, no threshold moved, no file outside `change.md` that this round touched | verdict |
| 9 | "Stop and ask when", counted anew from the table of attempts, not taken from the state's own count: if it holds, the answer is ASK | plan |

### 2. The relations

The picture is `reports/Схема понятий.svg`; its arrows, all 34, as read off it on 2026-12-25 (numbers in brackets: the picture's own;
what each means: `reports/Чтение карты и процессов.md`, section 3). If the picture is changed later, the picture is right: say so in the file.

| Notion | Is fed by | Read from |
|---|---|---|
| Goal (Цель) | Milestone | `read-base`: ТЕМП |
| Milestone (Веха) | Research | `read-base`: what is left; the milestones of the output |
| Research (Исследование) | Self-running, Pace, Growth | `read-run`: the leg against its research alone |
| Self-running (Самостоятельность) | Flow | `read-base`: БЕЗ БОТА |
| Pace (Темп) | Flow | `read-base`: СЛОИ, packs a minute |
| Growth (Рост) | Flow | `why-room.js` (in part) |
| Reserve (Резерв) | Growth (9) | `keep-room.js` (in part) |
| **Flow (Поток)** | Feed (1), Demand, Capacity, Critical path | `read-base`: ЧТО ДЕРЖИТ; over the game: `BaseReading>`, "is held by" |
| Feed (Подача) | Routing (2), Dependency graph (3), Executor (4) | `read-base`: gaps, НОСИТ БОТ, ЗАСОР; over the game: `BaseReading>`, "only the bot brings", and `UpkeepQueue>` |
| Demand (Спрос) | Goal (8), Dependency graph | `read-base --all`: need |
| Capacity (Пропускная способность) | Block, Routing | `read-base --all`: can |
| Critical path (Критический путь) | Order | nothing measures it: always "not measured" |
| Routing (Трассировка) | Placement | `why-belts.js` |
| Placement (Размещение) | Constraints, Block, Order (6), Reserve (9), Routing (10) | `verdict.js`, `explain-layout.js` |
| Block (Блок) | Port, Dependency graph | `read-base`: БЛОКИ |
| Order (Порядок) | Dependency graph (the main one), Executor, Flow (5), Research (7) | `make-order.js --check`, `read-run`: ЧТО ДАЛЬШЕ |
| Dependency graph (Граф зависимостей) | Recipe | `read-base`: the chain |

Recipe, Port, Constraints and Executor (Рецепт, Порт, Ограничения, Исполнитель) are fed by nothing: the ground everything stands on.

1. **Where the change acts:** the notions it changes, by name.
2. **The way up:** from each of them along the arrows to the Goal, the shortest way through Flow. Every arrow on it, for the item of this
   round: holds / broken / not measured, by what tool and number. That a way is drawn proves nothing, every notion has one; what counts is
   the state of its arrows. A broken arrow must be what the change mends, or a later checkpoint by name. Else the change does not reach
   the rocket: RETURN.
3. **The sides:** the other arrows out of the notions it changes. What else moves by them is in the plan's prediction or in its checks;
   one that is in neither: RETURN, with the arrow.
4. **Always, whatever the change** (most stalls so far were the bot's turn or a missing link):
   (4) what more the bot has to carry, and does he keep up; (5) a stage counts once its block has given its product, not once it stands;
   (8) what is needed is counted from the goal's rate, not from what the base happens to give.
5. **At the gate "verdict":** the arrows named broken in `watch-plan.md` once more, on the snapshot after the change. Mended / still broken /
   not measured. An arrow that held before and is broken now is told, and returns the verdict only if the verdict is silent about it.

### 3. His answer

The file: the first line `PASS`, `RETURN` or `ASK`; then the table of conditions, the table of arrows (arrow, state, number, source), and last
**what this round leaves between the bot and the rocket**, one line for each of the three things in `CLAUDE.md`. Under 60 lines.
- RETURN: only for a broken condition, for 2, 3 and 5 of the relations as said there, or for a cause that the bot's own reading does not have
  and the file is silent about. All faults at once, each with its number.
- ASK: condition 9, or the same file returned twice: the question goes to the user as in "Stop and ask when". A returned plan is no attempt.
- "Not measured" on the way up does not return a plan; it is to be in the prediction, so that the game measures it.

## Runs from a save

A run from a save shows in minutes whether a late change works at all (the stage starts, the block stands, is fed and
makes its item), and lets a stall be looked at without playing up to it. It accepts nothing: a change is accepted by
the game from the start only.

- Run: `tools\run-headless.ps1 -Save <zip> -Minutes <n> -Record -WorkDir <own>`, from the last save before the change acts
  (about 1 min of wall time per 20 game minutes); output in the round's folder, `quick.txt`. Without the change too, if
  the save has no such run yet.
- Saves: `.claude/saves/`, `made.txt` beside them says from which commit. After an accepted change of the order, the
  blueprints or the plan of the base they are stale: the coordinator makes them anew in the background (about 15 min)
  before the next round's step 2 needs them, or along with the next game:
  `powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Scenario rocket -Seed 4 -Peaceful -SaveAt "60,90,110,125,150,180" -SaveOnly -SaveTo .claude\saves\<date>-seed4 -WorkDir <own>`
- Limit: the plan of the base is the save's. Rules, tasks and hand-fed blocks can be checked from any save; a new block
  fed by belts gets none there, and "made nothing" then says nothing about it. For it make a save with the change in
  the order, up to just before its stage: later fixes of the code are then checked from that one.

## Economy

- Send full command output to a file; print only the verdict, the failures and at most 20 lines.
- Search logs with Grep or read a slice, never a whole log. Do not re-read a file that has not changed.
- Run independent checks in one call, in parallel.
- Every role is a `general-purpose` agent, with `model` always given: `sonnet` for the clerk, analyst and checker,
  `opus` for the planner, implementer, judge and watchman. So the session itself may run on Sonnet.
- What a subagent found goes into its file, not into its answer: conclusion, numbers, paths. No retelling of what it did.
- Edit files in place; do not rewrite a whole file for a small change.
- No text between tool calls unless something blocks the work.
- A subagent silent for 20 minutes: the coordinator looks at the times of the files it writes (the round's folder, its scratch folder),
  not at the size of its output file, which stays 0 while it works. New files: it works. None: stop it, start a new one from what it left.
- Keep the state file under 150 lines: move old attempts to `docs/rocket-history.md`. Rejected attempts keep one line
  each in the state file, with the numbers.

## Stop and ask when

- 3 attempts in a row at the same blocker or checkpoint were rejected;
- a game in a window, or a change of the goal or of a threshold, is needed;
- two iterations in a row changed neither the milestone, the checkpoint nor the cause;
- stage B: 5 iterations in a row with no seed further along;
- the watchman answers ASK.

Ask all open questions at once, each readable on its own, and stop the loop's wake-ups.
