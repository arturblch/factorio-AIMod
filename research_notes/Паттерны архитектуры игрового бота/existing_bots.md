# Existing autonomous bots for builder / automation / RTS games: architecture compared with AIMod

Scope: StarCraft bots (UAlbertaBot, Steamhammer, PurpleWave), Minecraft bots (Baritone, Mineflayer plugins, Voyager), Factorio bots (FLE, TAS Generator, factorio-bot, AI-player mods), colony sims (RimWorld, ONI). The compared system is AIMod: a task stack ("goal machine"), a hand-written build order of milestones -> stages gated by declarative conditions, a priority list of named switchable rules, and a resource manager choosing where each item comes from.

Note on method: ~24 tool calls. Several primary pages could not be fetched (UAlbertaBot wiki page, PurpleWave 2019 survey on cs.mun.ca refused connection, Ludeon forum 403, RimWorld modding wiki page 404). Where only my background knowledge covers a point, it is marked "unverified" and kept out of Cited Findings.

## 1. How do these bots split responsibilities, and what are the analogues of goal machine / build order / rules / resource manager?

### Takeaway
Every mature bot separates (1) a *what-to-make-next* queue fed by a scripted opening and later by a planner/strategy component, (2) an *executor* that turns the head of the queue into actions, with resource reservation, and (3) *arbitration* between concurrent drives by priority (Baritone processes, RimWorld think-tree priority nodes, ONI priorities). AIMod already has all three (order -> `StageTask`, `GatherResourceTask`/`ResourceManager`, rules), but merges queue and executor inside `MilestoneGoalTask.work` and has no resource reservation and no "who is in control" handover.

### Cited Findings
**UAlbertaBot (StarCraft: Brood War, C++; SC2 counterpart is CommandCenter)**
- Project unmaintained since early 2021; SC2 users are pointed to CommandCenter, from which UAlbertaBot also took its BaseLocationManager — [UAlbertaBot README](https://github.com/davechurchill/ualbertabot)
- `ProductionManager::update()` per frame: `BuildingManager.update()`, `BOSSManager.update(BOSSTimePerFrame)` (anytime build-order search, time-sliced per frame), `manageBuildOrderQueue()`, a new search if the queue is empty, a supply-deadlock check every 24 frames, a reaction to cloaked enemies — [ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- `manageBuildOrderQueue()` takes `m_queue.getHighestPriorityItem()`, finds a producer, checks `canMakeNow`; issues at most one item per call; if the item cannot be made and `canSkipItem()` is true it looks at the next item, else waits (blocking) — [ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- Resource reservation: free minerals = current minerals − `BuildingManager.getReservedMinerals()`; `canMakeNow` compares the price with free resources — [ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- Buildings are handed to the BuildingManager as building tasks (`addBuildingTask(type, startLocation, ...)`): placement and the worker's walk are its job, not production's — [ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- `predictWorkerMovement()`: while a building is waiting for money, a worker is sent walking to the site once `willHaveResources(...)` says the money will be there on arrival — [ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- Opening: the constructor loads `StrategyManager.getOpeningBookBuildOrder()`; afterwards an empty queue triggers `BOSSManager.startNewSearch(Strategy.getBuildOrderGoal())` — i.e. the strategy manager states a *goal* (unit counts) and the BOSS search produces the sequence — [ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- The BuildOrderQueue exposes `queueAsHighestPriority`, `queueAsLowestPriority`, `skipItem`, `clearAll` — [UAlbertaBot BuildOrderQueue docs (wisc.edu mirror)](https://pages.cs.wisc.edu/~starr/bots/UAlbertaBot_src/html/classBuildOrderQueue.html)

**Steamhammer (fork of UAlbertaBot by Jay Scott)**
- Keeps UAlbertaBot's queue, which "lays out the exact order of units to make, research to do"; the opening from the config fills it first, then BOSS (terran/protoss, long sequences) or the zerg "strategy boss" (short sequences) — [Steamhammer blog: improved queue reordering](https://www.satirist.org/ai/starcraft/blog/archives/531-Steamhammers-improved-queue-reordering.html)
- `ProductionJamFrameLimit` (Steamhammer: 1440 frames): if no macro action is taken for that long, the production manager clears the queue — [Steamhammer 1.2 configuration](https://www.satirist.org/ai/starcraft/steamhammer/1.2/configuration.html) (via search snippet)
- Starter guide to the code (manager layout) — [Steamhammer 1.3 "So you want to make a bot"](https://www.satirist.org/ai/starcraft/steamhammer/1.3)

**PurpleWave (Brood War, Scala, Dan Gant)**
- Scala/Maven, entry `Lifecycle.Main`, uses JBWAPI, BWEM, BWEB/JBWEB (map analysis and building placement libraries) — [PurpleWave README](https://github.com/dgant/PurpleWave)
- Described as structuring high-level decisions as a "task network" and choosing strategies from results of previous games vs the same opponent/race/map — [search summary of PurpleWave repo/surveys](https://github.com/dgant/PurpleWave); [2017 survey](https://www.cs.mun.ca/~dchurchill/starcraftaicomp/2017/survey/PurpleWave_Survey.txt) (not fetched, search snippet only)

**Baritone (Minecraft)**
- Behaviours are `IBaritoneProcess` classes: `MineProcess`, `BuilderProcess`, `FarmProcess`, `BackfillProcess`, `FollowProcess`, `CustomGoalProcess`, `GetToBlockProcess`, `ExploreProcess`, `InventoryPauserProcess`, `ElytraProcess` — [baritone/process](https://github.com/cabaletta/baritone/tree/master/src/main/java/baritone/process)
- `PathingControlManager.executeProcesses()` each tick: syncs the active list with each process's `isActive()`, sorts by `priority()` descending (ties: most recently activated first), then calls `onTick()` in order; a process returning `DEFER` passes control down, any other `PathingCommand` takes control; if the winner is not `isTemporary()`, every lower process gets `onLostControl()` — [PathingControlManager.java](https://github.com/cabaletta/baritone/blob/master/src/main/java/baritone/utils/PathingControlManager.java)
- On a handover between two real processes, the current path segment is cancelled if safe; a temporary process (e.g. a pause) takes over without displacing the processes below — [PathingControlManager.java](https://github.com/cabaletta/baritone/blob/master/src/main/java/baritone/utils/PathingControlManager.java)
- Processes do not walk themselves: they return a command (set goal / set goal and path / revalidate / request pause) and the single path executor carries it out — [PathingControlManager.java](https://github.com/cabaletta/baritone/blob/master/src/main/java/baritone/utils/PathingControlManager.java)

**Mineflayer plugins**
- `mineflayer-collectblock`: one call `bot.collectBlock.collect(block)` = pathfind (mineflayer-pathfinder) + pick tool (mineflayer-tool) + mine + collect drops; deposits into a chest when the inventory is full, fetches a needed tool from a chest, queues several targets — [mineflayer-collectblock](https://github.com/PrismarineJS/mineflayer-collectblock)

**Voyager (LLM agent on Minecraft/Mineflayer)**
- Three parts: automatic curriculum (GPT-4 proposes the next task from inventory, equipment, nearby blocks, biome, health, position, completed and failed tasks), skill library (executable code; key = embedding of a GPT-3.5 description, value = program; top-5 retrieval), iterative prompting with environment feedback, execution errors and a GPT-4 critic for self-verification; at most 4 rounds per task, then the curriculum moves on — [Voyager paper HTML](https://arxiv.org/html/2305.16291)
- Control primitives are built on Mineflayer's JS API — [Voyager paper HTML](https://arxiv.org/html/2305.16291)
- Results vs prior SOTA: 3.3x more unique items, tech-tree milestones up to 15.3x faster — [arXiv abstract](https://arxiv.org/abs/2305.16291)

**Factorio**
- FLE (Hopkins, Bakler, Khan; arXiv 2503.09617 v1, 6 Mar 2025): agent writes Python programs in a persistent REPL namespace ("episodic symbolic memory"); ~23 API methods: queries (`get_entities`, `nearest`, `nearest_buildable`, `inspect_inventory`, `get_resource_patch`, `production_stats`, `can_place_entity`, `get_research_progress`) and actions (`place_entity`, `place_entity_next_to`, `connect_entities`, `rotate_entity`, `set_entity_recipe`, `pickup_entity`, `move_to`, `set_research`, `harvest_resource`, `craft_item`, `insert_item`, `extract_item`, `sleep`) — [FLE paper HTML](https://arxiv.org/html/2503.09617v1)
- FLE: Python client talks to a Lua server over RCON; `connect_entities` connects two entities/positions "with belts, pipes or power" and is the slowest call (25–48 ops/s) because of pathfinding — [FLE paper HTML](https://arxiv.org/html/2503.09617v1)
- FLE errors are typed exceptions with context on stderr; observations are snapshots that "may become stale" — [FLE paper HTML](https://arxiv.org/html/2503.09617v1)
- Factorio TAS Generator: a list of steps (stored in a CSV-like file, edited in a grid) is converted into a Factorio mod that drives the character through Lua; bound by character reach; no construction robots; archived read-only since 30 Aug 2024, successor fork by theis999 — [Factorio-TAS-Generator](https://github.com/MortenTobiasNielsen/Factorio-TAS-Generator)
- windfisch/factorio-bot (C++17, Factorio 0.16.51): Lua mod exports the map, C++ client drives walking/placing/mining/crafting via RCON-like remote control; has an "action scheduler / task concept" with priorities: a high-priority task interrupts current work and the bot returns to the earlier task afterwards; files `goal.cpp`, `mine_planning.cpp`, `pathfinding.cpp`, `doc/scheduler.md` — [factorio-bot](https://github.com/windfisch/factorio-bot)
- AI Player v3 (Factorio 2.0, v0.4.2): Lua mod holds deterministic "skills" (basic loops) and tier-0 primitives (place, mine, craft, set_recipe, insert, take, chat) plus a read-only query registry; an external Python bridge runs a small LLM router choosing skill + params over RCON; if `build_ghosts` fails it gathers/crafts missing items and retries; open issues listed: furnace bootstrap loops, starved furnaces, burner-miner setups — [AI Player v3 mod page](https://mods.factorio.com/mod/ai-player-v3)
- Other character-driving mods (2.0): Chat AI Player (patrol/collect, build ghosts, auto-craft), FV Embodied Agent (pathfinding movement, queued hand-crafting), Factorio Play API, Factorio AI Coworker, naklecha/factorio-automation (remote interfaces for agents, WIP) — [search results: mods.factorio.com, GitHub](https://mods.factorio.com/mod/chat-ai-player); [FV Embodied Agent](https://mods.factorio.com/mod/fv_embodied_agent); [factorio-automation](https://github.com/naklecha/factorio-automation)

### Inferences
Mapping to AIMod:
| AIMod | UAlbertaBot/Steamhammer | Baritone | RimWorld | FLE / AI Player |
|---|---|---|---|---|
| `GoalMachine` stack | none (managers ticked every frame; BuildingManager keeps a list of building tasks with states) | path executor + one controlling process | the current Job with its JobDriver/Toils (unverified detail) | the Python program in flight |
| build order (`orders.lua`) | opening book + BuildOrderQueue, then BOSS search from a goal | `BuilderProcess` schematic | — | the LLM's plan |
| rules | emergency inserts at highest priority (supply, detection), worker/probe rules | processes with `priority()` / `isActive()` | ThinkTree priority nodes, work-type priorities | skills chosen by router |
| `ResourceManager` | free = current − reserved; producers per item | collectblock / MineProcess | WorkGivers that find haul/craft targets (unverified) | `harvest_resource`, `craft_item` |
- The clearest difference: AIMod's rules and order share one stack and arbitration happens only when `MilestoneGoalTask.work` is re-entered; Baritone re-arbitrates every tick with explicit `onLostControl`. AIMod's design (re-plan on return to top) is closer to RimWorld's "finish the job, then think again" than to Baritone's preemption.
- No bot found keeps a Factorio-style production-rate goal inside a per-tick in-game mod; the Factorio projects with rate goals (FLE) are external LLM harnesses.

### Gaps
- UAlbertaBot wiki architecture page could not be read (fetch returned the edit form); manager list (GameCommander, WorkerManager, BuildingManager, StrategyManager, ScoutManager, CombatCommander) is from my background knowledge, unverified here.
- PurpleWave's request/"Get"/"Pump" production model and its Bank/Recruiter could not be confirmed (README has no architecture; survey server refused). Background knowledge (unverified): PurpleWave gameplans express macro as declarative requests (`Get(n, unit)`, `Pump(unit)`, `RequireMiningBases(n)`) re-evaluated every frame against current counts.
- python-sc2 (BotAI `already_pending`, `can_afford`, `distribute_workers`) and CommandCenter internals: not fetched.
- FLE follow-up versions after v1 (2025) and the repo's current state as of 2026: not checked.

## 2. How do they handle production-rate goals ("keep N workers / X items per minute") versus one-off build steps?

### Takeaway
RTS bots treat steady production ("keep making workers") as a *reactive rule that inserts into the head of the queue each frame when a producer is idle*, kept outside the scripted build order; one-off steps stay in the queue. Unit-count goals are turned into sequences by a search (BOSS). FLE is the only surveyed Factorio system with explicit throughput goals, and it measures them from production statistics over a holdout window rather than planning them.

### Cited Findings
- Steamhammer/Locutus: probe production was taken out of the build order; each frame the bot checks for an idle nexus and queues a probe at the top of the queue "if we're not in an emergency" — [Steamhammer blog, search snippet / comment on reordering post](https://www.satirist.org/ai/starcraft/blog/archives/531-Steamhammers-improved-queue-reordering.html)
- Steamhammer queue reordering: when the head item waits (for gas, for a free producer, or for tech), a later item (up to 4 back) whose dependencies are met and that is affordable now may jump ahead; no income prediction; risk: an unimportant item takes a shared resource from an important one (larva for scourge). Helps protoss/terran (long BOSS sequences), rarely triggers for zerg (short sequences) — [Steamhammer blog](https://www.satirist.org/ai/starcraft/blog/archives/531-Steamhammers-improved-queue-reordering.html)
- UAlbertaBot: the strategy manager gives a *goal* (target counts) to BOSS, which searches a build sequence; an empty queue triggers a new search; a lost worker or building also triggers a re-search — [ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- UAlbertaBot supply rule: every 24 frames, if the next item needs more supply than free and no supply provider is in progress, a supply provider is queued at highest priority (skipped once supply total reaches 390) — [ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- UAlbertaBot emergency: first sight of cloaked enemies queues detection at highest priority (protoss: Forge + 2 cannons; terran: Engineering Bay + 2 turrets) — [ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- FLE lab-play: 24 throughput tasks, 128 API calls per trajectory, success = throughput above target (16 per 60 s for solid items, 250 for fluids) at any step in a 60-second holdout window; 4 runs per task — [FLE paper HTML](https://arxiv.org/html/2503.09617v1)
- FLE open-play score: PS(t) = Σ V(i)·(P_i(t) − C_i(t)), item values from recipe costs with complexity multiplier β^(n−2), β ≈ 1.025; open-play runs up to 5000 steps, 8 runs, median — [FLE paper HTML](https://arxiv.org/html/2503.09617v1)
- FLE findings: LLMs find electric drilling but fail at complex automation such as electronic-circuit manufacturing; "still lack strong spatial reasoning" — [FLE abstract](https://arxiv.org/abs/2503.09617); failure modes: entities placed too close/on top of each other, wrong inserter placement, fixing symptoms not topology, one GPT-4o run repeated a failing call 78 steps — [FLE paper HTML](https://arxiv.org/html/2503.09617v1)
- AI Player v3 judges growth by reading production statistics (plates, circuits, packs, research count) — [AI Player v3](https://mods.factorio.com/mod/ai-player-v3)

### Inferences
- For AIMod's "raise production of item X to rate R": the transplantable pattern is UAlbertaBot's *goal → planner → queue* (state the target, let a planner emit a sequence of one-off build steps, re-plan when the queue empties or something is lost), with the rate check itself taken from FLE (measure via the game's production statistics, e.g. `LuaForce.get_item_production_statistics`, over a window). The task is "achieved" when the measured rate holds; its `tick` pushes the next block (BuildBlueprintTask/LayBeltTask) the planner says is short.
- "Keep N of something running" (furnaces fed, drills fuelled, assemblers fed) maps to Steamhammer's probe rule: a per-tick rule that inserts at the head when a producer is idle, *unless an emergency is active*. AIMod's upkeep rules already have this shape; the missing piece is the emergency gate and a jam timeout (Steamhammer's 1440-frame `ProductionJamFrameLimit` ≈ AIMod's 20-minute stall check, but acting on the queue instead of failing the run).
- Steamhammer's reordering (let a later stage whose `needs` already hold go ahead while the head waits, max lookahead 4, only if affordable now) is a direct analogue of AIMod's `background` research stages, generalisable to build stages; the risk noted (stealing a shared input) applies to the bot's single craft queue (CLAUDE.md: FIFO craft queue made R17 slower).
- UAlbertaBot's `predictWorkerMovement` (walk to the site while resources accumulate) maps to walking to the next blueprint's spot while hand-crafting finishes.

### Gaps
- No source found on how any Factorio bot *plans* belts between blocks for a rate goal; FLE leaves it to the LLM using `connect_entities`; the paper does not describe its routing algorithm.
- python-sc2 worker saturation helpers (`distribute_workers`) not verified.

## 3. How do RimWorld ThinkTrees / work priorities or ONI chores arbitrate upkeep against progress?

### Takeaway
RimWorld decides by a priority-ordered tree evaluated top-down where the first node that yields a job wins (needs, emergencies, then work), and inside "work" by the player's work-type priority, then a fixed order, then the WorkGiver's own priority, then distance. ONI uses player-set errand priorities with proximity as the tiebreaker. Both re-decide only when the current job ends or is interrupted, never mid-step.

### Cited Findings
- RimWorld pipeline: ThinkTree → ThinkNode/JobGiver → JobDriver/Toil; the humanlike tree's root is a `ThinkNode_Priority`; the tree stops at the first JobGiver that returns a job, otherwise it advances to the next line — [Ludeon tutorial, Alpha 12d, via search snippet](https://ludeon.com/forums/index.php?msg=177011) (old version, page itself 403)
- Vanilla job choice inside work, in order: 1) priority of the work type, 2) left-to-right order of work types, 3) the "natural" (hidden) priority of the WorkGiver, 4) distance to the target — [Spatial Priorities mod description](https://catalogue.smods.ru/?p=56453) (via search snippet)
- Mods that change the order replace `JobGiver_Work` (e.g. Spatial Priorities adds area priority); exceptions in `JobGiver_Work.TryIssueJobPackage` show that it iterates WorkGivers — [Spatial Priorities](https://catalogue.smods.ru/?p=56453); [Steam workshop changelog](https://steamcommunity.com/sharedfiles/filedetails/changelog/2069684319?p=3) (search snippets)
- Work Tab mod splits work types into per-WorkGiver priorities; mod authors space work-type priority numbers to leave room for inserts — [WorkTab](https://github.com/MrClon/WorkTab) (search snippet)
- Modders insert nodes into existing think trees by an insert tag and priority — [EBSG Framework wiki: Think Tree Stuff](https://github-wiki-see.page/m/KonradHeinser/EBSGFramework/wiki/Think-Tree-Stuff) (search snippet)
- ONI: priority panel (L) per duplicant × errand type, and per-building sub-priority 1–9 (P overlay); each building maps to errand types (e.g. Oxygen Diffuser: Life Support or Supplying) — [ONI wiki: Priority Overlay](https://oxygennotincluded.wiki.gg/wiki/Priority_Overlay); [Steam discussion](https://steamcommunity.com/app/457140/discussions/0/2785991898411166558)
- ONI player reports (unverified): within one priority level duplicants take the nearest task; a task claimed by another duplicant is skipped even when closer; the yellow-alert priority acts as a very high priority — [Klei forum 141968](https://forums.kleientertainment.com/forums/topic/141968-priorities-are-so-broken-why-do-they-exist/); [Klei forum 114055](https://forums.kleientertainment.com/forums/topic/114055-another-thread-about-dupes-prioritization/)
- factorio-bot: a high-priority task interrupts current work and the bot returns to the earlier task afterwards; low-priority waits its turn — [factorio-bot README](https://github.com/windfisch/factorio-bot)
- Baritone: arbitration every tick by `priority()` with `DEFER` and temporary processes that pause without cancelling the others — [PathingControlManager.java](https://github.com/cabaletta/baritone/blob/master/src/main/java/baritone/utils/PathingControlManager.java)

### Inferences
- AIMod's rule list run "in list order, upkeep first, then the next step" is RimWorld's `ThinkNode_Priority` with one level. The RimWorld refinement worth taking: within upkeep, rank by (rule priority, then distance to the target), and let the "natural" priority be a property of the rule, not its list position, so a far refuel trip doesn't beat a near one of equal urgency.
- The colony sims never pre-empt a job mid-toil except through the constant/emergency branch (fire, danger, starvation). For AIMod this argues for: urgency thresholds (a burner drill with <N seconds of fuel left) that may interrupt the current stage step, and everything else waiting until the current task pops — which is how the task stack already behaves.
- ONI's per-target sub-priority (1–9) suggests per-blueprint priority (e.g. the smelter feeding science outranks a coal patch) instead of one priority per rule.

### Gaps
- Exact RimWorld classes (`ThinkNode_PrioritySorter`, constant think tree, `WorkGiver_Scanner.PotentialWorkThingsGlobal/HasJobOnThing/JobOnThing`, `ThinkResult`) could not be confirmed from a fetched page; known from background only.
- Dwarf Fortress job dispatch: not researched (no source fetched).
- ONI's actual selection algorithm (chore groups, "personal priority" ±, proximity setting added in later updates): no official source found; only player reports.

## 4. Which ideas are directly transplantable to a single-character Factorio bot running in Lua with save-serialized state?

### Takeaway
The cheapest high-value imports are data-only and deterministic: UAlbertaBot-style resource reservation and highest-priority emergency inserts, Steamhammer-style lookahead reordering and jam timeout, Baritone's priority/isActive/defer arbitration for rules, RimWorld's (priority, distance) tiebreak, and FLE's measured-throughput success check for a "rate" goal. LLM-driven pieces (Voyager curriculum, FLE agent loop, AI Player router) don't fit an in-game, save-serialized, deterministic mod, but their *skill library* idea already exists as blueprints + tasks.

### Cited Findings
- Resource reservation (free = have − reserved by pending buildings) and the "walk ahead while resources accumulate" trick — [UAlbertaBot ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- Highest-priority inserts for deadlocks (supply) and threats (detection), checked periodically (every 24 frames) — [ProductionManager.cpp](https://raw.githubusercontent.com/davechurchill/ualbertabot/master/UAlbertaBot/Source/ProductionManager.cpp)
- Lookahead reordering with "dependencies met and affordable now", lookahead 4 — [Steamhammer blog](https://www.satirist.org/ai/starcraft/blog/archives/531-Steamhammers-improved-queue-reordering.html)
- Jam timeout that clears the queue after 1440 frames without a macro action — [Steamhammer configuration](https://www.satirist.org/ai/starcraft/steamhammer/1.2/configuration.html)
- Process arbitration with `priority()`, `isActive()`, `DEFER`, `isTemporary()`, `onLostControl()` — [Baritone PathingControlManager](https://github.com/cabaletta/baritone/blob/master/src/main/java/baritone/utils/PathingControlManager.java)
- Composite "collect" primitive (path, tool, mine, pick up, empty to chest when full) — [mineflayer-collectblock](https://github.com/PrismarineJS/mineflayer-collectblock)
- Step list → generated Lua mod driving the character (TAS Generator), the closest prior art to a hand-written route — [Factorio-TAS-Generator](https://github.com/MortenTobiasNielsen/Factorio-TAS-Generator)
- Typed errors with context, stale-snapshot warnings, and the observation that agents repeat failing calls (78 steps) — [FLE paper HTML](https://arxiv.org/html/2503.09617v1)
- Voyager ablation: without the skill library progress plateaus and the diamond tool is never reached; without self-verification discovered items drop 73% — [Voyager HTML](https://arxiv.org/html/2305.16291)
- AI Player v3's in-Lua split: deterministic skills + primitives + read-only queries in the mod, decision router outside — [AI Player v3](https://mods.factorio.com/mod/ai-player-v3)

### Inferences
Concrete proposals for AIMod, ordered by fit (all serialisable as plain tables in `storage`, no closures):
1. **Rule arbitration à la Baritone.** Give each `Rule` a numeric `priority(player)` (may depend on state, e.g. fuel urgency) beside `when(player)`; each re-entry of `MilestoneGoalTask.work` sorts active rules and the first that returns a task wins; a rule may "defer". Add an "urgent" flag that may push on top of a running stage step (RimWorld's constant branch / Baritone non-temporary takeover with `onLostControl` → the interrupted task re-plans on return, which the stack already supports).
2. **Reservation.** `ResourceManager` keeps `storage.reserved[item]` for started-but-unbuilt blueprints so an upkeep rule (feeding assemblers, crafting packs) can't eat the plates the next building needs — UAlbertaBot's `getFreeMinerals`.
3. **Lookahead within the order.** Generalise background research stages: when the head stage waits on something (labs, smelting output), allow the next ≤3–4 stages whose `needs` hold and whose materials are on hand to start — Steamhammer's rule, with its caveat about a shared input (the FIFO hand-craft queue).
4. **Jam handling.** Instead of only failing after 20 stalled minutes, a jam timeout that drops/gives up the head stage step (Steamhammer clears the queue) and logs it.
5. **Rate goal = goal + planner + measured check.** A `RaiseProductionTask{item, rate}`: `achieved` reads production statistics over a window (FLE's holdout idea); `tick` asks a planner (the solver's blocks, as UAlbertaBot asks BOSS for a sequence) for the next missing block and pushes `BuildBlueprintTask` + `LayBeltTask.connect`. Re-plan when a block is lost or runs dry, as UAlbertaBot re-searches on unit loss.
6. **Order generated from a goal.** UAlbertaBot's opening book + search split matches the project's plan: keep the replay route as the "opening book" up to where it is reliable, then generate stages from the solver plan.
7. **Repeat-failure guard.** FLE's 78-step repeat shows the value of AIMod's existing "given up, never retried" and `storage.power_failed`; extend it to every task type with a per-target failure count.
- Not transplantable: LLM curriculum/critic loops (non-deterministic, external process, cannot be saved in `storage`), BOSS-style real-time search at full scale (per-tick budget in Lua; but time-slicing per tick as `BOSSTimePerFrame` does is a usable pattern for any planner run inside the mod).

### Gaps
- No Factorio mod found (2.0/2.1) that runs a full autonomous speedrun-style bot in Lua without an external process; the existing 2.0 mods (AI Player v3, Chat AI Player, AI Coworker) rely on an external LLM or player commands. Mod portal pages for "Autopilot" are 0.16-era and deprecated — [Autopilot mod](https://mods.factorio.com/mod/autopilot-mod).
- EZRaiderz TAS and the theis999 successor fork of TAS Generator: not examined.
- Confidence: high for UAlbertaBot/Baritone/FLE/Voyager details (read from source/papers); medium for Steamhammer (blog + snippets); low for PurpleWave, RimWorld internals and ONI algorithm (snippets and player reports only).
