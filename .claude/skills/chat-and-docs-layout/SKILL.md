---
name: chat-and-docs-layout
description: How to lay out replies in this project's chat, how to load context without filling it, and where to record what a session found (CLAUDE.md, memory). Use it whenever you write a reply that reports results, numbers, causes or a recommendation, whenever you are about to read a log, a big file or a session transcript, and whenever something learnt in the session has to be written down, even if the user only says "запиши".
---

# Chat and documentation layout (factorio-AIMod)

## 1. Replies in the chat

**Language.** Russian in everything the user sees: the message, the `wrap_up` recap, its question and buttons,
plan steps, chapter titles. Code, commit messages and `CLAUDE.md` stay in English.

**Order: answer first, then the grounds.**
- The first line is the answer itself: the verdict, the recommendation, what is now true.
- Then the reasons, each one claim with its number. Then what follows.
- If the user asked for N points, give exactly N, numbered, each with a bold lead of a few words that says the
  point on its own, then one to four lines of evidence.

**Numbers carry their comparison.** What it is compared against and on what ("сталь 25,9–30,2 → 37,0–44,8 мин,
карты 1, 4, 42, 1234567"). Before/after or variant-by-run comparisons with more than two numbers go in a table.

**Shape.**
- Short paragraphs; `**bold lead.**` at the start of a list item, not bold scattered through sentences.
- Files as markdown links relative to the repo, code names in backticks, a command the user may run in its own
  `powershell` block.
- No pasted logs: quote the numbers that matter and say where the rest is.
- Say plainly what was not done or not checked.
- End with the one open decision as a short question, if there is one.

## 2. Loading context

Reuse what is already in the conversation. Tool output is most of what a chat carries: in the 29 chats of this
repo (measured 2026-12-15) 61 % of the characters were tool results and 29 % tool calls, the user's own text
0.1 %; 69 % of the calls ran above 200k tokens, 20 % above 400k, and 350 of 806 Reads were a repeat of an earlier
Read of the same file (some of them right, after an edit).

- **Logs.** Grep (`%TEMP%\aimod-headless\run-<seed>.log`, `output.log`) or read a slice; never a whole log.
- **Big files** (`util/floorplan.lua`, `tools/planner/planner.js`, `PLAN.md` are 45-55k characters each): Grep
  first, then Read with offset and limit. Do not Read again what is already in the conversation unless it changed.
- **Session transcripts** (`.claude/projects/**/*.jsonl`): never Read whole; use a script or Grep.
- **Wide digging** (many files, a long log, a comparison of runs): give it to a subagent (Sonnet, as
  `sonnet-for-simple-tasks` in memory says) with the question and the form of the answer, so that only the
  conclusion comes back.
- **A settled choice.** Write it where section 3 says, say that it is settled, and put the next question to a
  fresh session (`/clear`) rather than carry the old context along.

## 3. Recording what the session found

One fact lives in one place.

| What | Where |
|---|---|
| what decides what to do next: where the bot stands, what blocks a milestone, a strategic finding or decision | root `CLAUDE.md`, a line or two in its section |
| an invariant, an API trap, a command, how a subsystem works | the folder's `CLAUDE.md` (the table at the end of the root one) |
| why a piece of code is the way it is | a comment at that code |
| a user preference or correction, a fact about the machine or outside resources | memory (one file per fact + a line in `MEMORY.md`) |

Dates absolute; a measurement is written with what produced it and what it is compared against; negative results
are recorded too. `CLAUDE.md` keeps no history of measurements: where the bot stands is its route table, an
experiment that was dropped is one line under "Tried and dropped". The root file stays about strategy (user,
2026-12-08): technical detail goes down to the folder docs.
