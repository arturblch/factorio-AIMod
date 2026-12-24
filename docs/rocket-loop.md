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
Stage B, after A: a rocket on seeds 1, 42 and 950356627, then sooner.

## Checkpoints

A blocker that one round cannot clear (a science nothing makes, a new kind of supply) is split into checkpoints
before any code: the first round's planner writes them into its `plan.md`, the clerk copies them into the state.
A checkpoint is one thing a game from the start shows, with a number and the minute (steel on a belt at N/s, the
first production pack in a lab); the stand alone is not one. The last checkpoint is the milestone. Each round goes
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

The last milestone reached and its minute; the current blocker and its checkpoints; the best run and its commit;
a table of attempts (hypothesis, prediction, result, accepted or not); what was rejected; questions for the user.

## Steps

1. CLERK (the only one who reads and writes the state): reads it, checks "Stop and ask when", and returns what is next:
   a run finished (`game.txt` ends with `ended`) and not judged: its folder, go to step 6; a run with `game.ps1` and no
   `ended`: still going, end the turn (if you started no game in this session, it is dead: start it again);
   a question: put it to the user and stop; otherwise the name of a new round, whose folder it makes, go to step 2.
2. ANALYST (read only but for its file), `analysis.md`: from `held`, the log and `CLAUDE.md`, the first milestone or
   checkpoint not reached (in stage B: the leg that lags most) and its one main cause, with numbers. A fault of the same
   kind as the one the last round fixed is looked for in the whole code, not only where the log shows it. What the log
   does not show (lanes, a machine's state at a minute) it reads from a run from a save ("Runs from a save").
3. PLANNER, from `analysis.md`, `plan.md`: the smallest change that reaches the next checkpoint or removes the cause
   (and the checkpoints, when the blocker needs them), a prediction in minutes, and what would refute it.
   It checks that the change is neither among the rejected in the state nor in "Tried and dropped".
4. IMPLEMENTER (the only one who writes code), from `plan.md`: if the change touches the order, the kit, a blueprint,
   the plan of the base or belt routing, first the checks of step 5 as they are before the change, `before.md`; then the
   change and a unit test for it, `change.md` with the list of files changed.
5. CHECKER, from `change.md`, `before.md`, the diff and the rules only, `check.md`: always `-Unit`. For a change of the
   kinds named in step 4 also `make-order.js --check` and `--selftest`, `feed-order.js`, `verdict.js`, `keep-room.js`,
   and for a new block the stand (`-Science`). The seven rules: passes / worse / not checked, each against `before.md`.
   A change that acts late (after about minute 60) gets the run from a save below before the game: always, not by
   choice; `check.md` says which save, what was seen, or why no save can show it.
   Worse on any map, or the quick check shows it does not work: a new implementer with `check.md`, at most twice, then step 6 with no run: the judge
   rejects and reverts.
   Passed: it writes `game.ps1` in the round's folder: the game (`-Record`), its output to `game.txt`, the logs and the
   record copied next to it, and last the line `ended <time>` whatever the exit code. You run it in the background with
   `powershell -ExecutionPolicy Bypass -File <folder>\game.ps1` and end the turn.
6. JUDGE, from the round's folder, `verdict.md`: compares the run with the best one by milestones and checkpoints, never
   by plates a minute. Exit code 1 is normal (goal not reached, or a 20-minute stall) and not a reason to repeat.
   Accept and commit, if no rule is worse, when any of these holds:
   - further along the milestones, or sooner;
   - the checkpoint of the round is reached, with no milestone later beyond the noise;
   - a proven stall of the bot (seen in an earlier run's log) is gone, with no milestone later beyond the noise
     (user, 2026-12-23).
   Otherwise revert only the changes listed in `change.md`. A difference of up to 3 minutes is noise: repeat the run or
   do not count it.
7. CLERK, from the round's folder: updates the state and returns the report to the user, 5 lines in Russian (the one
   answer longer than 3 lines). Pass it on as it is.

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
  `opus` for the planner, implementer and judge. So the session itself may run on Sonnet.
- What a subagent found goes into its file, not into its answer: conclusion, numbers, paths. No retelling of what it did.
- Edit files in place; do not rewrite a whole file for a small change.
- No text between tool calls unless something blocks the work.
- Keep the state file under 150 lines: move old attempts to `docs/rocket-history.md`. Rejected attempts keep one line
  each in the state file, with the numbers.

## Stop and ask when

- 3 attempts in a row at the same blocker or checkpoint were rejected;
- a game in a window, or a change of the goal or of a threshold, is needed;
- two iterations in a row changed neither the milestone, the checkpoint nor the cause;
- stage B: 5 iterations in a row without an improvement.

Ask all open questions at once, each readable on its own, and stop the loop's wake-ups.
