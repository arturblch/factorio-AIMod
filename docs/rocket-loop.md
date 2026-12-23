# One iteration towards the rocket

To start, in a new session: `/loop Read docs/rocket-loop.md and do one iteration`

You are the coordinator: you only dispatch. After this file never open a file, a log or a diff yourself, the state
included, and never write code.
- Each step below is a new subagent: never a fork (it copies your context), never a resumed one.
- Give it its role, the path of this file (it reads its own step and the sections it needs), the round's folder
  `.claude/runs/<date>-<name>/` and the paths of the files it starts from. Do not retell what they say.
- It writes its result to its file in that folder and returns at most 3 lines: verdict, path, next step.
- Only you start the game, in the background: a subagent never waits for one.
Reports and questions to the user are in Russian; code, commits and the state file are in English.

## Goal

Stage A: the bot launches a rocket by itself (seed 4, `-Peaceful`, a game from the start, no help from scripts).
The stand does not count.
Stage B, after A: a rocket on seeds 1, 42 and 950356627, then sooner.

## Allowed without asking

- Changing `base.lua`, the blueprints, the plan of the base and the mod's code for the sake of the current blocker
  (this lifts item 9 of `CLAUDE.md`).
- Starting subagents and headless games, comparison runs included.
- Committing to the branch `rocket-loop`, only files you changed.

Not allowed: push, PRs, a game in a window, deleting files you did not create, changing the seven rules or their
thresholds, weakening tests or scenarios to make them pass.

## State: `docs/rocket-state.md` (create it if missing)

The last milestone reached and its minute; the current blocker; the best run and its commit;
a table of attempts (hypothesis, prediction, result, accepted or not); what was rejected; questions for the user.

## Steps

1. CLERK (the only one who reads and writes the state): reads it, checks "Stop and ask when", and returns what is next:
   a run still going: end the turn; a run finished: its folder, go to step 6; a question: put it to the user and stop;
   otherwise the name of a new round, whose folder it makes, go to step 2.
2. ANALYST (read only but for its file), `analysis.md`: from `held`, the log and `CLAUDE.md`, the first milestone not
   reached (in stage B: the leg that lags most) and its one main cause, with numbers.
3. PLANNER, from `analysis.md`, `plan.md`: the one smallest change, a prediction in minutes, and what would refute it.
   It checks that the change is neither among the rejected in the state nor in "Tried and dropped".
4. IMPLEMENTER (the only one who writes code), from `plan.md`: first the checks of step 5 as they are before the change,
   `before.md`; then the change and a unit test for it, `change.md` with the list of files changed.
5. CHECKER, from `change.md`, `before.md`, the diff and the rules only, `check.md`: `-Unit`, `make-order.js --check` and
   `--selftest`, `feed-order.js`, `verdict.js`, `keep-room.js`; for a new block, the stand (`-Science`).
   The seven rules: passes / worse / not checked, each against `before.md`.
   Worse on any map: a new implementer with `check.md`, at most twice, then step 6 with no run: the judge
   rejects and reverts.
   Passed: it returns the command of the game (`-Record`, its output into the round's folder). A CLERK notes the run in
   the state, you start the game in the background and end the turn.
6. JUDGE, from the round's folder, `verdict.md`: compares the run with the best one by milestones, never by plates a minute.
   Further along the milestones or sooner, and no rule worse: accept and commit.
   So is a fix that removes a proven stall of the bot (seen in an earlier run's log, gone in this one) with no milestone
   later beyond the noise and no rule worse, though it moves no milestone (user, 2026-12-23).
   Otherwise revert only the changes listed in `change.md`. A difference of up to 3 minutes is noise: repeat the run or
   do not count it.
7. CLERK, from the round's folder: updates the state and returns the report to the user, 5 lines in Russian (the one
   answer longer than 3 lines). Pass it on as it is.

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

- 3 attempts in a row at the same blocker were rejected;
- a game in a window, or a change of the goal or of a threshold, is needed;
- two iterations in a row changed neither the milestone nor the cause;
- stage B: 5 iterations in a row without an improvement.
