# Reading a base and a run

How to see, from a save and a run record, what holds the next milestone and why (2026-12-25, user). It reads the state of the
game; what stands where and for what reason is `tools/explain-layout.js`, the plan is `tools/planner/`. The notions and how they
hang together: `reports/Схема понятий.svg`; where each criterion comes from: `reports/Чтение карты и процессов.md`.

```powershell
powershell -ExecutionPolicy Bypass -File tools\dump-layout.ps1 -Save <save.zip> -Out .claude\runs\layouts\<name>.json -Flow 18000
```

```powershell
node tools/read-base.js --base <name>
```

```powershell
node tools/read-run.js <record.jsonl>
```

`-Flow 18000` lets the base run on for five minutes **without the bot** (the dump loads the base game only, the mod is absent; about
15 s a save). The first minute is close to the game, the later ones are the base left to itself. `--page <out.html>` draws several
minutes on one map (`--base a,b,c`), with the bot's time from `--run <record.jsonl>` under it; the page says what share of the
buildings stands on the same tiles in the record, as the two may be of different games.

## In what order to read

0. **ИТОГ.** The rest in a few sentences: what the milestone lacks, what to do, what is broken, what would be short next, what stops
   without the bot. The lines below are its grounds.
1. **ВЕХА, ТЕМП.** What is left of the milestone, and how long it takes at the goal's rate (`base.lua`) and by labs alone.
2. **БЕЗ БОТА.** The labs' work minute by minute. Falls to 0: the base does not run by itself, whatever the milestones say.
3. **ЧТО ДЕРЖИТ.** For each pack the labs lack, the chain up to the first link that has all it needs. Its kind says what to do:

| Kind | Seen by | The fix |
|---|---|---|
| РАЗРЫВ (gap) | makers have it, only the bot brings it, and he does not keep up | a belt or a pipe |
| ДОСТАВКА (delivery) | a belt leads there, the makers stand with full output | the belt, its lanes, the inserters |
| МАШИНЫ (machines) | the makers work all the time (`BUSY`, 80 %) | more of them |
| ПИТАНИЕ (supply) | no ore, fuel or power | that |
| ЗАСОР (foreign) | an item nobody down the lane takes stands on it | the joint where it gets on, named with its tiles |
| НЕТ БЛОКА (nobody) | nothing makes it | a block |
| ТОЛЬКО РУКАМИ (locked) | no machine that can make it is researched yet | the bot's hands, or the research that opens the machine |

   "носит бот и пока успевает" is no fault of now: the chain goes on past it, but it stops with the bot.
4. **НОСИТ БОТ.** Inputs nothing but the bot feeds, and for how many minutes what lies there will do. Less than one round of the
   bot (about 10 min) is the alarm, not the chest itself.
5. **СЛОИ.** Every layer in one measure, packs a minute: `выдержит` (its machines at full work) against `даёт` (the game's own count of
   the first minute) and the goal. Below the goal in the first column: machines. Only in the second: the line says what they stand for.
6. **БЛОКИ.** Counted by machine, never as a mean: "6 of 22 work, 16 stand" is a blocked line, not a slow one. Also blocks that
   have given no product at all, and those that give to nobody.
7. `read-run.js`: each milestone against the replay's minute, each leg against its research alone, what the bot's time went to, the
   what it carried to machines, how often and for how long, ten minutes at a time (rounds of an item that stop or thin out while
   another's grow: that one took the bot's turn), the
   next stages and what they wait for (by the present `orders.lua`: a game of an older order may not have had them), and the alarms: stands more than 2 min (at what
   task and item), nothing built or no packs brought for 10 min.

The page asks the same questions of the map: what holds, what the bot carries, are there machines enough, what is on the belts, how
long it lasts, where there is room (free strips at the rows, `why-room.js --grow`). A click on a link gives its inputs in numbers.

A technology may open by a deed and not by packs (`oil-processing`: crude oil mined; the first three: iron, copper, a lab made). Then packs
are not all the milestone waits for: the ИТОГ says so ("Условие"), the graph has it in `goal.deeds`. Found by a blind reading of the bot's log
(2026-12-25): at minute 60 of seed 4 the reading named green science only, while the pumpjack was not standing.

## The same as data

```powershell
node tools/read-base.js --base <name> --graph <out.json>
```

`--graph` writes the base as a graph of flows (about 30 KB), the form an algorithm works with: a node is a block (what it gives and takes, its
state), an edge is what one block gives another and over what way, `items` is need / can / now / stock of each product and what one piece is
made of, `goal` is what is asked.
There is nothing of Factorio's rules in it: the recipes are already worked into the numbers. `tools/flow-graph.js` holds the form (its
head), `check` (is the data sound) and `holds` (what holds the goal, from the graph alone). `holds` comes to the same end of the chain
as `read-base.js` in 67 of 67 chains of 32 saves (seeds 1, 4, 42, 950356627), so nothing that this decision needs is missing from the
graph; its rule was brought into step with `read-base.js` on the same saves (66 of 67 before). A drawing of the flows (a Sankey) is made
from this file when asked for, it is not kept here (user, 2026-12-25).

Not measured: how a product is shared among its takers (`now` of an edge) is worked out from what makers and takers gave, not counted on
the belts. Only saves give such a graph so far, not the plan of the base.

## The mod reads it too

Since 2026-12-25 the bot writes the same conclusion to its log every five minutes (`grep "BaseReading>" output.log`;
`controllers/base_reading.lua`, rule `read_base`). It says it in every recorded or headless run, without a save or a dump.

- **Checked against `read-base.js`** on the same five minutes with the bot standing still: seed 4 at minutes 45, 60, 90, 125, 150
  and 180, all 11 chains the same, and the lists of what only the bot carries; seeds 1, 42 and 950356627, two minutes each, all 14.
  The labs' share of work is up to 3 points off: 30 looks against 300. (`.claude/runs/2026-12-25-reading-lua/`: `check.sh`, `compare.js`.)
- **With the bot playing it may differ, and then it is the truer one:** a dump lets the base run without him, so what he would have
  built or carried in those minutes is missing there.
- **Cost** (one game alone, minutes 45-51 / 180-186 of seed 4, 185-191 of 950356627): a look 2.3 / 3.8 / 4.7 ms every 10 s, the conclusion
  17 / 33 / 35 ms every 5 min. With six games at once two to three times that.
- **A stall it names by itself:** the red-circuits attempt of 2026-12-24 (`red.log`): from minute 160 on "chemical-science-pack: gap",
  brought by hand, 128 and then 186 of them ready.
- **Not in it:** the clog (a belt full of what its takers do not want), layers in packs a minute, how long the ore lasts, the bot's
  own faults. For these the dump and the record stay.

## What does not say why

- `plates ... SHORT`, counts of buildings, plates a minute: capacity, not the lack.
- `missing_science_packs` alone: it says that packs are missing, not where they stop.
- Any rate in a block's first 20 minutes; nor, until a rocket is launched, a milestone's minute: it says how
  fast, not whether (user, 2026-12-25; `CLAUDE.md`, Priority).
- A mean over a row of machines.

## Limits

- Items and flow on belts are of the first 20 s after the save; the shares of work are of the whole window.
- A port the bot fills in the game may be empty at the save: "запаса на 0 мин" is of that moment.
- The need is worked back from one goal: a block kept for a later milestone shows as "вехе не нужны".
- Tried on one game each of seeds 1, 4, 42 and 950356627 (32 minutes in all) and on small made-up bases (`--selftest`).
- The ground the plan keeps (`reserve`) and why a block has no place are known to the mod only; neither the save nor the record of
  2026-12-23 has them.
- Nothing measures the critical path: which delay of a stage delays the milestone.
