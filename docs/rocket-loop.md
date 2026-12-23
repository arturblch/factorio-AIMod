# One iteration towards the rocket

To start, in a new session: `/loop Read docs/rocket-loop.md and do one iteration`

You are the coordinator. You do not read logs or big files and you do not write code yourself:
subagents do that and return a conclusion of at most 30 lines.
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

1. Read the state. If a run is still going, end the turn. If one has finished, go to step 6.
2. ANALYST (read only): from `held`, the log and `CLAUDE.md`, name the first milestone not reached
   (in stage B: the leg that lags most) and its one main cause, with numbers.
3. PLAN: the one smallest change, a prediction in minutes, and what would refute it.
   Check that it is neither among the rejected nor in "Tried and dropped".
4. IMPLEMENTER (the only one who writes code): the change and a unit test for it.
5. CHECKER (a new agent, given only the diff and the rules): `-Unit`, `make-order.js --check` and `--selftest`,
   `feed-order.js`, `verdict.js`, `keep-room.js`; for a new block, the stand (`-Science`).
   The seven rules: passes / worse / not checked, each against the same check made before the change.
   Worse on any map: back to the implementer, at most twice, then reject.
   Passed: start a game with `-Record` in the background, its result in `.claude/runs/<date>-<name>/`, and end the turn.
6. JUDGE (a new agent): compare the run with the best one by milestones, never by plates a minute.
   Further along the milestones or sooner, and no rule worse: accept and commit.
   Otherwise revert only your own changes. A difference of up to 3 minutes is noise: repeat the run or do not count it.
7. Update the state and report in 5 lines.

## Economy

- Send full command output to a file; print only the verdict, the failures and at most 20 lines.
- Search logs with Grep or read a slice, never a whole log. Do not re-read a file that has not changed.
- Run independent checks in one call, in parallel.
- Analyst and checker: Sonnet. Implementer and judge: the session's model.
- Subagents return only: conclusion, numbers, file paths. No retelling of what they did.
- Edit files in place; do not rewrite a whole file for a small change.
- No text between tool calls unless something blocks the work.
- Keep the state file under 150 lines: move old attempts to `docs/rocket-history.md`. Rejected attempts keep one line
  each in the state file, with the numbers.

## Stop and ask when

- 3 attempts in a row at the same blocker were rejected;
- a game in a window, or a change of the goal or of a threshold, is needed;
- two iterations in a row changed neither the milestone nor the cause;
- stage B: 5 iterations in a row without an improvement.
