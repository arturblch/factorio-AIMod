---
name: archive-chat
description: The user's command before a chat goes to the archive - write down everything the chat found that is not yet recorded, and leave a short summary of the chat. Run only when the user types /archive-chat.
disable-model-invocation: true
argument-hint: "[что ещё сохранить]"
---

# /archive-chat - prepare a chat for the archive

After this command the chat should be safe to archive and never reopen. Where each fact goes is the
`chat-and-docs-layout` skill (section 3). All user-visible text in Russian.

`$ARGUMENTS`, if given, is what the user wants kept in particular - handle it first.

## 1. What the chat found that is not written down

Go through the conversation and list results and measurements, decisions and their reasons (negative results
included), corrections and preferences of the user, facts about the machine or outside resources, the open
question the chat ended on. Write only what is missing, in its one place.

## 2. Loose ends

- `git status --short` and `git log --oneline -5`: uncommitted changes and commits not pushed. Do not commit or
  push yourself; list them for the user, with the branch.
- Background runs, agents or sessions still going: say so - their results must be read first.
- Files made outside the repo that are worth keeping: copy them into the project (`.claude/runs/` for run
  results).
- Memory: merge files that say the same thing, fix stale facts; `CLAUDE.md` stays short.

## 3. The chat's summary

At most ~10 lines in Russian: what was done and what came of it, where it is recorded, what is left open. Call
`wrap_up` if available, with the `archive` action as the first button when no loose end blocks it.
