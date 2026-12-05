# Automated-planning architectures as alternatives to AIMod's hand-written build order and recursive item gathering

Scope: GOAP, HTN (SHOP2, PANDA/HDDL, game HTNs), STRIPS/PDDL classical and numeric/temporal planning, partial-order planning, build-order scheduling (makespan), plan repair / continual replanning; game and Factorio uses; Lua libraries. The system compared: AIMod (Factorio 2.1, Lua, task stack; `orders.lua` milestones -> stages -> blueprints/research gated by `Condition`s; `GatherResourceTask` -> `ResourceManager` fixed-priority sources; offline `factorio_solver` blocks + replay-derived `STAGES.md`).

Note on sources: two primary PDFs (Churchill & Buro AIIDE 2011, Churchill/Buro/Kelly CoG 2019) were read in full text; most other claims come from abstracts, official pages or search-result excerpts and are marked as such where it matters.

## Q1. How each approach works, how it would encode this bot's domain, and its runtime cost

### Takeaway
Every approach can encode mine/craft/smelt/build/research as actions with preconditions, consumed/borrowed resources, products and durations (the BOSS action tuple is the cleanest template), but only the domain-specific forms (BOSS-style simulation + DFBB, SHOP2-style ordered HTN) are cheap enough to run near the game; general PDDL numeric/temporal planners are offline tools at best and fail at Minecraft-scale crafting problems.

### Cited Findings
**GOAP (F.E.A.R.)**
- F.E.A.R.'s character FSM has only three states; A* plans sequences of actions as well as paths — [Orkin GDC 2006 (search excerpt)](https://pages.cs.wisc.edu/~dyer/cs540/handouts/gdc2006_orkin_jeff_fear.pdf)
- GOAP changes vs STRIPS: cost per action, add/delete lists eliminated (state as a fixed set of keys), procedural preconditions and procedural effects — [Georgia Tech Game AI lecture slides (search excerpt)](https://faculty.cc.gatech.edu/~surban6/2019fa-gameAI/lectures/2019_10_21_DecisionMaking_Planning.pdf); each action mutates the state and has a cost, A* finds the cheapest path from start to goal state — [bentebent GOAP write-up (search excerpt)](https://bentebent.github.io/posts/goap)

**HTN (SHOP2, games)**
- SHOP2 (Nau et al., JAIR 20, 2003, pp. 379-404) won a distinguished-performance award at IPC 2002; it uses *ordered task decomposition*: tasks are planned in the order they will be executed, so the planner always knows the full current state — [SHOP2 JAIR / arXiv 1106.4869 (search excerpt)](https://arxiv.org/pdf/1106.4869)
- Because of that, SHOP2 supports axiomatic inference, mixed symbolic/numeric computations and calls to external programs inside preconditions; methods decompose non-primitive tasks into (partially ordered) subtasks, operators produce actions — [SHOP2 (search excerpt)](https://arxiv.org/abs/1106.4869); [UMD SHOP description](https://www.cs.umd.edu/projects/shop/description.html)
- HTN planning "represents the problem as a very high level task, and ... recursively breaks this task into smaller tasks"; unlike behaviour trees it can reason about action effects — Troy Humphreys, "Exploring HTN Planners through Example", Game AI Pro 360 (2019) pp. 103-122 — [academia.edu (excerpt)](https://www.academia.edu/71145534/Exploring_HTN_Planners_through_Example)
- HDDL is the hierarchical PDDL used by PANDA-style planners and IPC hierarchical tracks; plain HDDL cannot express numeric or temporal constraints, hence HDDL 2.1 proposals — [HDDL 2.1, arXiv 2306.07353 (search excerpt)](https://arxiv.org/pdf/2306.07353); [HDDL, arXiv 1911.05499](https://arxiv.org/pdf/1911.05499)
- Numeric reasoning in HTN planning is "still underexplored"; a 2026 paper introduces a benchmark suite for numeric totally-ordered HTN and an SMT-based HTN-SAT encoding for numeric fluents — [arXiv 2609.03938 (search excerpt)](https://arxiv.org/pdf/2609.03938)
- An HDDL "Factories" benchmark exists whose objective is to construct a factory by satisfying a dependency graph (factory-themed, not Factorio) — [KIT (search excerpt)](https://ae.iti.kit.edu/4183.php)

**Classical / numeric / temporal PDDL**
- PDDL2.1 is the standard extension for numeric fluents and durative actions — [Fox & Long, PDDL2.1](https://arxiv.org/pdf/1106.4561)
- POPF: forward-chaining temporal planner (built on COLIN) supporting much of PDDL2.1 level 5 incl. linear continuous numeric effects; temporal/metric decisions are delegated to an LP solver; anytime (writes successively improved plans). OPTIC (derived from POPF) keeps searching after the first plan to optimise plan cost/preferences; both are sensitive to how durative actions are annotated (wrong time point -> much larger search space) — [POPF page](https://nms.kcl.ac.uk/planning/software/popf.html); [OPTIC page](https://nms.kcl.ac.uk/planning/software/optic.html)
- MinePlanner (Minecraft crafting/building, auto-generated PDDL, 45 tasks = 15 types x easy/medium/hard, propositional and numeric): with a 2-hour timeout Fast Downward solved 6 tasks and ENHSP-20 (numeric) solved 8; no planner solved any hard task or any build-type task; Fast Downward often ran out of memory translating to SAS, ENHSP grounded but often found no plan — [MinePlanner, arXiv 2312.12891](https://arxiv.org/html/2312.12891v1)

**Build-order scheduling (makespan) — BOSS**
- Action = (δ duration in frames, r required, b borrowed, c consumed, p produced); e.g. "Produce Dragoon": δ=600, r={Cybernetics Core}, b={Gateway}, c={125 minerals, 50 gas, 2 supply}, p={1 Dragoon}. State S=(t, R resources incl. borrowed-until, P actions in progress with finish times, I worker income) — [Churchill & Buro, AIIDE 2011](https://davechurchill.ca/publications/pdf/aiide11-bo.pdf)
- Abstractions: gathering replaced by real-valued income rates (0.045 minerals/worker/frame, 0.07 gas/worker/frame, measured from pro games), which "eliminates the need for 'gather resource' type actions which typically dominate the complexity"; fixed 3 workers per refinery; a constant 4 s (96 frames) added per building for walking to a site, since map data is not used — [AIIDE 2011](https://davechurchill.ca/publications/pdf/aiide11-bo.pdf)
- Action legality = prerequisites available or being made, and consumed resources will become available with no further actions; a fast-forward simulation jumps to the time an action becomes legal, so no null/wait actions are searched ("the time-optimal build order ... is one in which actions are executed as soon as they are legal, since hoarding resources cannot reduce the total makespan") — [AIIDE 2011](https://davechurchill.ca/publications/pdf/aiide11-bo.pdf)
- Search: depth-first branch and bound, linear memory, anytime (return best so far at a time limit); prune if elapsed + h ≥ bound; admissible lower bounds = max of landmark (critical path of prerequisite durations) and resource-goal bound (time to gather total consumed resources) — [AIIDE 2011](https://davechurchill.ca/publications/pdf/aiide11-bo.pdf)
- Macro actions (hand-made from pro build orders, "do this action K=2 times") cut search depth "dramatically while maintaining close to time-optimal makespans" — [AIIDE 2011](https://davechurchill.ca/publications/pdf/aiide11-bo.pdf)

### Inferences
- AIMod domain in BOSS form (inference): `t` = tick; `R` = inventory items + buildings standing + techs; `P` = craft queue, buildings under construction, research in progress; `I` = income per placed blueprint (`Blueprint:productionRate`) plus hand-mining rate. Actions: `craft(x)` (δ = recipe time, b = {character crafting queue}, c = ingredients, p = x); `build(blueprint)` (r = tech, c = its buildings + walk constant, p = +income); `research(t)` (r = labs, c = packs, δ = units x time / labs); `hand_mine(ore)`, `hand_smelt`. The BOSS income abstraction removes exactly the part that AIMod does recursively today (`GatherResourceTask` -> `MineResourceTask`), which is why BOSS stays tractable.
- Factorio differs from StarCraft in ways that break some BOSS shortcuts: the hand-craft queue is a single FIFO borrowed resource (AIMod already found that queued science packs delay building materials — CLAUDE.md, R17 experiment); the character's walking is significant and map-dependent; income from a blueprint depends on fuel and transport upkeep. These become extra borrowed resources / per-action time constants rather than new search dimensions.
- GOAP's fixed-key world state + A* over all actions has no notion of quantities beyond keys; with numeric items (e.g. "have 16 drills") branching and depth explode, so GOAP is only plausible at the tactical level (which source to use for one item now) — consistent with MinePlanner's finding that generic planners fail on long crafting chains.
- Runtime: BOSS-style DFBB and SHOP2-style decomposition are both cheap per node and anytime/incremental, so they can be sliced over ticks if their search stack is plain data; POPF/OPTIC/ENHSP/Fast Downward are native binaries and can only run offline (they cannot run inside Factorio's Lua sandbox).

### Gaps
- No exact Orkin numbers (action count, planner ms per plan) were retrieved; the GDC 2006 PDF was only seen through excerpts.
- PANDA's own performance on numeric/production domains was not found.
- Partial-order planning (UCPOP/MeaPop-style) was only found via the BOSS related-work mention that MeaPop improved MEA makespans; no numbers.

## Q2. GOAP vs HTN for a long-horizon, resource-heavy build

### Takeaway
HTN fits; GOAP does not. The route is long (R01..R174, ~2 hours of game), numeric, and already exists as expert knowledge (the speedrun replay), which is exactly what HTN methods encode; GOAP's goal-regression A* has no way to use that knowledge and blows up on quantities.

### Cited Findings
- GOAP in F.E.A.R. plans short sequences of tactical actions for a character (three-state FSM + A* over actions) — [Orkin GDC 2006 (excerpt)](https://pages.cs.wisc.edu/~dyer/cs540/handouts/gdc2006_orkin_jeff_fear.pdf)
- HTN in games: Guerrilla's Decima engine uses an HTN planner for NPC high-level decisions (Horizon Zero Dawn, Horizon Forbidden West), with Prolog-like backtracking over preconditions and domains compiled to generated C++ — [Guerrilla, "HTN Planning in Decima" (AI and Games Conference 2024)](https://guerrilla-games.com/read/htn-planning-in-decima); [Guerrilla, "The AI of Horizon Zero Dawn"](https://www.guerrilla-games.com/read/the-ai-of-horizon-zero-dawn). Guerrilla has used HTN since Killzone 2; Killzone 3 and Transformers: Fall of Cybertron are listed as HTN games — [search excerpts of AAAI/AIIDE papers](https://ojs.aaai.org/index.php/AIIDE/article/download/21976/21745/26028)
- SHOP2's ordered decomposition gives a known current state at every step, enabling numeric computation and external calls in method preconditions — [SHOP2](https://arxiv.org/pdf/1106.4869)
- Off-the-shelf (non-hierarchical) planners solved no hard and no build-type MinePlanner task in 2 h — [MinePlanner](https://arxiv.org/html/2312.12891v1)
- LLM agents in FLE also fail at long horizons: the best model completed 7 of 24 lab-play tasks; agents fall into degenerate loops (78 repeated wrong calls) and short-sighted goals (300+ wooden chests over 100 steps) — [FLE, arXiv 2503.09617](https://arxiv.org/html/2503.09617v1)

### Inferences
- AIMod's current design is already a hand-written, totally ordered HTN: `MilestoneGoalTask` (compound) -> `StageTask` (compound, one method: build blueprints in order / research) -> `BuildBlueprintTask` -> `GatherResourceTask` (compound with several methods = the `ResourceManager` sources in fixed priority) -> primitives (walk, mine, craft, place). The difference from a real HTN planner is that AIMod decomposes *at execution time* and picks the first applicable method without lookahead or backtracking (like Fluid/Odai HTN's "first valid branch", not SHOP2's backtracking search).
- So the cheapest upgrade path is not "replace with a planner" but "make the existing decomposition a planner": allow a compound task to evaluate its methods against a simulated state (BOSS-style forward simulation) before committing, e.g. choose between hand-craft and waiting for a blueprint's output by estimated finish time instead of fixed priority.
- Numeric quantities are handled in HTN by computing them in method preconditions (SHOP2 style: "need = 16 - standing"), not by search; that matches how `Condition` and `needs()` already work.
- GOAP could still be borrowed locally (e.g. `MakeRoomTask` choices), but gains little there.

### Gaps
- No published comparison of GOAP vs HTN on a production/crafting domain with numbers was found; the conclusion rests on the structural arguments above plus MinePlanner/FLE.

## Q3. What StarCraft build-order planners and Factorio-specific tools do, and what can be borrowed

### Takeaway
BOSS is the most transferable prior art: an abstract simulator plus anytime DFBB with landmark/resource lower bounds, run incrementally (plan the next 30-60 s while executing the current one) and later re-run on events with a value-integral objective. Factorio-specific work offers no planner: FLE is an LLM benchmark, TAS tools are human-authored step lists, and calculators solve rates, not sequences.

### Cited Findings
**StarCraft**
- AIIDE 2011 evaluation: 520 build orders extracted from 100 Protoss replays (35 with pros Bisu, Stork, Kal, White-Ra), every 500 frames (21 s) up to 10000 frames (7 min); planner run incrementally with horizon t=60 s / increment i=15 s and t=120 s / i=30 s ("agents can implement the current increment while it plans the next") — [AIIDE 2011](https://davechurchill.ca/publications/pdf/aiide11-bo.pdf)
- Results: optimal search with 120 s increments: makespan / pro makespan 75th percentile 0.97, 90th percentile 1.00 for plans of 0-249 s, and 1.04 / 1.09 for 250-500 s; CPU time / makespan 90th percentile 1.5% (short plans) and 17.86% (long) without macros, 0.02% and 9.99% with macros; 60 s increments gave similar results with less CPU — [AIIDE 2011](https://davechurchill.ca/publications/pdf/aiide11-bo.pdf)
- Goals for BOSS (unit counts) came from hand-coded expert rules; BOSS is freely available and used in many StarCraft bots — [AIIDE 2011](https://davechurchill.ca/publications/pdf/aiide11-bo.pdf); [CoG 2019](https://skatgame.net/mburo/ps/cog2019-robust-continuous-build-order-optimization.pdf)
- In UAlbertaBot, BOSS-UG searches are re-triggered on events (build queue empty, own worker/building destroyed, enemy invisible units seen), with a 3 s time limit interleaved over frames to respect the competition's 55 ms per-frame rule; the returned build order is executed "each successive action as soon as possible" — [Churchill, Buro, Kelly, CoG 2019](https://skatgame.net/mburo/ps/cog2019-robust-continuous-build-order-optimization.pdf)
- BOSS-IM replaces unit-count goals with maximising the integral of army value over a horizon (T=3000 frames ≈ 125 s): against the top-10 2017 AIIDE bots win rate rose from 27.66% (BOSS-UG) to 37.19%, and vs the top 5 from 14.42% to 32.80% — [CoG 2019](https://skatgame.net/mburo/ps/cog2019-robust-continuous-build-order-optimization.pdf)
- A 2024 follow-up studies 17 child-ordering heuristics for DFBB (ordering matters because a good early solution tightens the bound) — [Stanley & Churchill (search excerpt)](https://www.cs.mun.ca/~dchurchill/publications/pdf/necec24searchorder.pdf); [Stanley honours thesis](https://davechurchill.ca/publications/pdf/theses/BenjaminStanley_Thesis_Honours.pdf)

**Factorio**
- FLE (Hopkins, Bakler, Khan; NeurIPS 2025 D&B): agents write Python against 23 API methods (e.g. `craft_item`, `place_entity`, `place_entity_next_to`, `connect_entities`, `harvest_resource`, `move_to`, `insert_item`, `set_research`, `nearest`, `get_resource_patch`, `production_stats`); lab-play 24 throughput tasks with 128-call budgets (Claude 21.9% ± 1.3 success, GPT-4o 16.6%); open-play scored by Production Score, Claude median ≈293k PS with 28 milestones; electric-mining-drill deployment raised PS ~1.5x; execution errors in 29.7-76.4% of open-play steps; no classical planner or HTN used — [FLE arXiv html](https://arxiv.org/html/2503.09617v1); [NeurIPS 2025](https://proceedings.neurips.cc/paper_files/paper/2025/hash/75f3a62e55187bc3e5e5961fa2a46bcf-Abstract-Datasets_and_Benchmarks_Track.html)
- A 2025 position paper argues Factorio-like automation games are good testbeds for "system engineering" agents (no planner) — [arXiv 2502.01492](https://arxiv.org/html/2502.01492v1)
- No Factorio-specific PDDL/HTN benchmark paper was found in searches (several phrasings) — see Gaps.
- TAS tooling is authoring, not optimisation: TAS Step Planner records player actions and exports them to Factorio TAS Generator, where the timeline is edited — [mods.factorio.com](https://mods.factorio.com/mod/TAS_step_planner); the AnyPct TAS mod launches a rocket on a fixed seed in 1h 21m 20s (Factorio 0.18) — [mods.factorio.com AnyPctTAS](https://mods.factorio.com/mod/AnyPctTAS); a community TAS plan notes skipping construction robotics saves 350 blue science — [speedrun.com post](https://www.speedrun.com/posts/h7pga); a genetic algorithm for build orders was only proposed on the forum — [forums.factorio.com](https://forums.factorio.com/viewtopic.php?p=492882)

### Inferences
What AIMod can borrow (inference, ordered by value/cost):
1. **BOSS simulator for `util/estimate.lua`.** AIMod already computes `expected_end` per stage from hand-craft time and research over labs; extending it to BOSS's `Sim(S, δ)` (income rates per blueprint, craft queue as borrowed resource, constant walk time per building) gives a forward model usable both offline (validating/generating `orders.lua`) and online (choosing between sources).
2. **"As soon as legal" + fast-forward.** For a fixed order, makespan is minimised by issuing each action as soon as it is legal; the search only needs to choose the *order* among ready stages, not wait times. This matches `MilestoneGoalTask`'s "first stage whose needs hold" executive.
3. **Offline DFBB over stage order** (in the solver's Python, not in Lua): branching = which ready stage/blueprint next, lower bound = max(critical path of tech/building prerequisites, total resource demand / current income), macro actions = the replay's stages (R01..R174) as units, so depth is ~174, not thousands of crafts. Output = `orders.lua` (the generation step CLAUDE.md lists as "not done yet").
4. **Incremental horizon** (plan 60-120 s ahead, execute while planning next) and **event-triggered re-search** (UAlbertaBot) as the online pattern.
5. **Objective**: per user priority (right sequence first, speed later) and memory notes, milestones reached is the metric; BOSS-IM's lesson is that an integral objective (e.g. production capacity over time) is more robust than exact unit-count goals — analogous to not hard-coding "16 iron drills" but maximising science throughput by time T. Speculative for AIMod.

### Gaps
- No public Factorio build-order optimiser (sequence + makespan) was found; the factorio_solver of the neighbouring project computes blocks/rates, not schedules (from the task context, not verified here).
- The 2011 paper's per-frame timing for BOSS in a live bot is not stated; the 3 s / 55 ms figures are from the 2019 paper.

## Q4. Offline plan + online plan repair / replanning, mapped to milestone -> stages -> tasks

### Takeaway
The proven pattern is a two-level loop: an offline (or slow, sliced) planner produces an ordered set of stages with explicit preconditions and expected effects; an online executive runs "the first step whose preconditions hold", monitors expected vs actual (time, buildings, income), and on divergence repairs locally (re-plan the remaining stages from the current state, keeping the old order where possible) rather than replanning from scratch.

### Cited Findings
- Fox, Gerevini, Long, Serina (ICAPS 2006, pp. 212-221): plan *stability* (similarity of the new plan to the old) is valuable; their LPG-based repair achieves more stability than replanning from scratch and can produce repaired plans more efficiently — [Strathclyde portal](https://pureportal.strath.ac.uk/en/publications/plan-stability-replanning-versus-plan-repair/); later work summarises it as "plan repair could provide new plans faster, and with fewer revisions, than replanning ab initio" — [HPlan 2020 paper 4](https://icaps20subpages.icaps-conference.org/hierarchical-task.net/publications/hplan/2020/HPlan2020-paper4.pdf)
- UAlbertaBot re-runs build-order search on events (queue empty, unit lost, new threat) with a sliced 3 s budget — [CoG 2019](https://skatgame.net/mburo/ps/cog2019-robust-continuous-build-order-optimization.pdf)
- BOSS was evaluated incrementally (plan horizon 60/120 s, re-plan every 15/30 s) and the authors liken this to how professionals re-plan — [AIIDE 2011](https://davechurchill.ca/publications/pdf/aiide11-bo.pdf)
- FluidHTN-style game HTN (Lua port OdaiHTN): total-order forward decomposition; replans only when a plan completes/fails or the world state changes, with early rejection of replans that cannot succeed; partial planning via `PausePlan` inside a sequence — [OdaiHTN](https://github.com/Safebox36/OdaiHTN)
- FLE agents' failure mode is the absence of good monitoring: they check single entities but not whole topology, repeat the same fix, break working structures — [FLE](https://arxiv.org/html/2503.09617v1)
- OPTIC/POPF are anytime (successively better plans) — usable as offline improvers — [POPF](https://nms.kcl.ac.uk/planning/software/popf.html)

### Inferences
Mapping to AIMod (inference):
- **Offline layer** = replay/solver -> generated `orders.lua`: milestones as landmarks, stages as macro actions with `needs` (preconditions), `result` (expected effects: buildings standing, `Milestone.counts`) and `expected_end` (duration from the simulator). This is the HTN "domain + plan skeleton"; a DFBB or simple list-scheduling pass in Python orders stages by estimated makespan.
- **Online executive** = `MilestoneGoalTask` (already picks the first stage whose `Condition` holds — a reactive, triangle-table-like executive). Missing pieces are execution monitoring and repair:
  - check `result` when a stage is through (CLAUDE.md "Not done yet" 6) and `expected_end` vs actual (already logged, nothing reads it);
  - on divergence, repair rather than replan: re-run the cheap simulator from the current state over the *remaining* stages and only reorder/insert (e.g. insert a power stage if `short of power`), keeping stability (Fox et al.); never discard completed stages;
  - triggers like UAlbertaBot's: blueprint given up ("no place to build"), drill's ore depleted, stage overdue by X% of `expected_end`, power deficit.
- **Lower level** stays as is: `GatherResourceTask` recursive decomposition is a fine HTN for single items; improvement = choose methods by simulated finish time instead of fixed priority.
- Budget: Factorio runs 60 ticks/s (≈16.7 ms per tick in total for the whole game), so any in-Lua search must be sliced: keep an explicit search stack in `storage` and expand N nodes per tick, like BOSS's 3 s spread over 55 ms frames. A whole-route DFBB belongs offline.
- Determinism and saves favour this split: the online part is a pure function of `storage` state and the generated order; no planner process needs to persist.

### Gaps
- No source found on continual planning specifically for factory/production games; the patterns are transferred from RTS and general planning literature.
- Triangle tables / PLANEX (Fikes, Hart, Nilsson 1972) as the classic executive for STRIPS plans were not retrieved; the analogy above is unsourced.

## Q5. Lua planner libraries and serialization-friendliness

### Takeaway
There is no mature, serialization-friendly Lua planner; the available Lua/Luau GOAP/HTN libraries store closures in their domains, which breaks AIMod's "no functions in `storage`" rule, so a planner would be written in-house as data + named handlers (as AIMod's classes already are).

### Cited Findings
- OdaiHTN (Safebox36): Lua port of FluidHTN (Pål Trefall's C#), total-order forward decomposition, world-state context (`HasState`/`SetState`), selectors/sequencers, partial planning, replanning on state change, 159 unit tests, uses middleclass/30log; the domain builder takes anonymous functions for conditions, operators and effects; no license stated on the page; version "2026-11-22" — [GitHub OdaiHTN](https://github.com/Safebox36/OdaiHTN)
- Goal (Roblox, Luau, MIT) — GOAP library; its DevForum post says it is deprecated — [Roblox DevForum](https://devforum.roblox.com/t/goal-a-goap-goal-oriented-action-planning-system-for-roblox/4155420); rwilliaise/goap is a Luau port of crashkonijn's Unity GOAP — [GitHub](https://github.com/rwilliaise/goap); a 2007 standalone `goap.lua` + `astar.lua` was shared on gamedev.net — [gamedev.net](https://gamedev.net/forums/topic/455837-goap-implementation-lua-source/)
- Non-Lua references: SHOP3 (Common Lisp) — [GitHub shop-planner/shop3](https://github.com/shop-planner/shop3); FluidHTN-derived `htn-ai` (TypeScript), Sandruski/htn-planner (C++) — [search results](https://github.com/Sandruski/htn-planner)

### Inferences
- In Factorio, `storage` cannot hold functions and every class with instances in `storage` must be registered (`persistent_classes`); closure-based domains (OdaiHTN, Luau GOAP) would have to be rebuilt in `on_load` and only plan *state* (task names, indices, a search stack of plain tables) persisted. That is doable but means the library gives little beyond ~300 lines of code AIMod would write itself.
- Recommended form (inference): domain as data tables (actions = `{name, duration, requires, borrows, consumes, produces}` generated from recipe prototypes and `blueprints/library.lua`), handlers looked up by name in a registry; search state as an explicit array stack so it can be sliced across ticks and saved. Planning of the whole route in the solver's Python offline.

### Gaps
- OdaiHTN's license, maintenance status and actual closure storage were inferred from its README only; no Lua planner with documented save/load support was found.

---

Overall confidence and usability for the mod (inference): ~75% that the right architecture is "offline BOSS-style scheduler generates `orders.lua` + online HTN-like executive with execution monitoring and local repair" (AIMod already has most of the executive); ~85% that GOAP or a general PDDL planner inside the mod would not pay off. Most directly usable: BOSS action/state formalism and its abstractions (income rates, walk constant, fast-forward, landmark + resource lower bounds), incremental horizon and event-triggered replanning; least usable: off-the-shelf PDDL planners and existing Lua libraries.
