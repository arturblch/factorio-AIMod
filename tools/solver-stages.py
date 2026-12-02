"""Writes STAGES.md: the plan factorio_solver found for a speedrun replay's
blocks (results/zaspar-1-59-full.json, the one its Gantt chart draws) as one
table of numbered stages in queue order - builds, hand work, research starts and
milestones - for the user and later work to refer to by number (R01..).
The technologies behind each research come from the replay data: --replay points
at a checkout from before 2026-11-30.

Run from the mod's folder with the solver's Python:
  ..\\factorio_solver\\.venv\\Scripts\\python.exe tools\\solver-stages.py
"""
import argparse
import json
import re
from collections import Counter
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
SOLVER = MOD.parent / "factorio_solver"
SOLUTION = "results/zaspar-1-59-full.json"
SCENARIO = "scenarios/zaspar-1-59-full.json"

RESOURCES = {
    "iron": "iron plates", "copper": "copper plates", "coal": "coal", "fuel": "fuel",
    "stone": "stone", "iron_ore": "iron ore", "copper_ore": "copper ore",
    "iron_plate": "iron plates", "copper_plate": "copper plates", "steel_plate": "steel",
    "stone_brick": "bricks", "belts": "belts", "green_circuit": "green circuits",
    "red_circuit": "red circuits", "blue_circuit": "blue circuits", "plastic": "plastic",
    "sulfur": "sulfur", "petroleum": "petroleum gas", "light_oil": "light oil",
    "heavy_oil": "heavy oil", "low_density": "low density structures",
    "rocket_fuel": "rocket fuel", "pack_red": "red packs", "pack_green": "green packs",
    "pack_blue": "blue packs", "pack_purple": "purple packs", "pack_yellow": "yellow packs",
}
PACKS = [("pack_red", "red"), ("pack_green", "green"), ("pack_blue", "blue"),
         ("pack_purple", "purple"), ("pack_yellow", "yellow")]
MACHINES = {
    "burner-mining-drill": "burner drills", "electric-mining-drill": "electric drills",
    "stone-furnace": "stone furnaces", "steel-furnace": "steel furnaces",
    "assembling-machine-1": "assemblers 1", "assembling-machine-2": "assemblers 2",
    "lab": "labs", "boiler": "boilers", "steam-engine": "steam engines",
    "offshore-pump": "offshore pumps", "chemical-plant": "chemical plants",
    "oil-refinery": "refineries", "pumpjack": "pumpjacks", "storage-tank": "tanks",
    "rocket-silo": "rocket silo", "beacon": "beacons", "speed-module": "speed modules",
    "productivity-module-3": "productivity modules 3",
}
INFRA = [("belts", ("transport-belt", "underground-belt", "splitter", "fast-transport-belt")),
         ("inserters", ("inserter", "burner-inserter", "fast-inserter", "long-handed-inserter")),
         ("poles", ("small-electric-pole",)), ("pipes", ("pipe", "pipe-to-ground", "pump")),
         ("chests", ("iron-chest",))]
BLOCKS = {
    "starter_start": "starting drill and furnace",
    "burner_iron": "burner drills with furnaces, iron",
    "burner_copper": "burner drills with furnaces, copper",
    "burner_stone": "burner drills, stone",
    "burner_fuel": "burner drills, coal",
    "iron_mine_early": "first electric drills, iron",
    "copper_mine_early": "first electric drills, copper",
    "fuel_mine_early": "first electric drills, coal",
    "iron_smelter_early": "iron smelting, early",
    "copper_smelter_early": "copper smelting, early",
    "belt_mall_early": "belts, early",
    "green_circuits_early": "green circuits, early",
    "science_red_early": "red science, early",
    "power_plant_early": "first steam engines",
    "labs_early": "first labs",
    "iron_mine": "iron mine", "copper_mine": "copper mine", "stone_mine": "stone mine",
    "coal_mine": "coal for production", "fuel_mine": "coal for fuel",
    "iron_smelter": "iron smelting", "copper_smelter": "copper smelting",
    "brick_furnace": "brick smelting", "steel_furnace": "steel smelting",
    "belt_mall": "belts", "green_circuits": "green circuits", "red_circuits": "red circuits",
    "blue_circuits": "blue circuits", "plastic": "plastic", "sulfur": "sulfur",
    "low_density": "low density structures", "rocket_fuel": "rocket fuel",
    "science_red": "red science", "science_green": "green science",
    "science_blue": "blue science", "science_purple": "purple science",
    "science_yellow": "yellow science", "oil_refinery": "oil refining",
    "solid_fuel": "solid fuel", "power_plant": "steam power plant", "labs": "labs",
    "rocket_silo": "rocket silo with beacons",
}
HAND = {
    "hand_mining": "break rocks", "hand_circuits": "craft circuits",
    "hand_belts": "craft belts", "hand_science": "craft red packs",
}
# research job of the plan -> the replay technology that closes it (a milestone)
CLOSES = {"research_automation": "automation", "research_drill": "electric-mining-drill",
          "research_steel": "steel-processing", "research_logistic": "logistic-science-pack",
          "research_oil": "oil-gathering", "research_chemical": "chemical-science-pack",
          "research_processing": "processing-unit", "research_utility": "utility-science-pack",
          "research_fuel": "rocket-fuel", "research_silo": "rocket-silo"}
OTHER_JOBS = {"rocket_parts": "100 rocket parts", "rocket_launch": "rocket launch"}


def load(path):
    return json.loads((SOLVER / path).read_text(encoding="utf-8"))


def clock(s):
    return "%d:%02d" % (s // 60, s % 60)


def num(value):
    return "%g" % round(value, 1)


def per_minute(plan, bid):
    """{resource: a minute} one copy of the block gives at full work."""
    cycle = plan["blocks"][bid].get("cycle")
    if not cycle:
        return {}
    return {r: q * 60 / cycle["time_s"] for r, q in cycle["outputs"].items() if r != "bot_s"}


def rates(items):
    return ", ".join("%s %s" % (num(q), RESOURCES[r]) for r, q in items.items())


def ready(plan, bid, copies):
    """When the first output of these copies arrives, or None."""
    block = plan["blocks"][bid]
    starts = [c["start"] for c in plan["solution"]["cycles"]
              if c["block"] == bid and c["copy"] in copies]
    if not starts:
        return None
    delay = block.get("output_delay_s", plan["settings"]["output_delay_s"])
    return min(starts) + block["cycle"]["time_s"] + delay


def events(plan):
    solution, blocks = plan["solution"], plan["blocks"]
    found = []  # (time, order at equal times, kind, data)
    for build in solution["builds"]:
        found.append((build["start"], 2, "build", build))
    for bid in HAND:
        cycles = [c for c in solution["cycles"] if c["block"] == bid]
        if bid in blocks and cycles:
            found.append((min(c["start"] for c in cycles), 3, "hand", (bid, cycles)))
    chunks = {}
    for chunk in solution["jobs"]:
        chunks.setdefault(chunk["job"], []).append(chunk)
    for job, parts in chunks.items():
        found.append((min(p["start"] for p in parts), 1, "research", (job, parts)))
        found.append((max(p["end"] for p in parts), 0, "done", (job, parts)))
    found.sort(key=lambda e: e[:2])
    # builds of one block that follow each other are one stage
    merged = []
    for time, order, kind, data in found:
        if kind == "build":
            last = merged[-1] if merged else None
            if last and last[1] == "build" and last[2][0]["block"] == data["block"]:
                last[2].append(data)
                continue
            data = [data]
        merged.append((time, kind, data))
    return merged


def stages(plan):
    """The rows of the stage table."""
    rows, built, total = [], Counter(), Counter()

    def add(time, kind, what, details):
        rows.append("| R%02d | %s | %s | %s | %s |" % (len(rows) + 1, time, kind, what, details))

    start = []
    for bid, block in plan["blocks"].items():
        if block.get("prebuilt") and bid not in HAND and bid != "character":
            built[bid] += block["prebuilt"]
            total.update(per_minute(plan, bid))
            start.append(bid)
    for bid in start:
        add("0:00", "start", "`%s` %s" % (bid, BLOCKS[bid]),
            "%s a minute" % rates(per_minute(plan, bid)))
    for time, kind, data in events(plan):
        if kind == "build":
            bid = data[0]["block"]
            copies = {b["copy"] for b in data}
            built[bid] += len(data)
            gain = {r: q * len(data) for r, q in per_minute(plan, bid).items()}
            total.update(gain)
            details = []
            if gain:
                details.append("+%s a minute (total %s)" % (
                    rates(gain), ", ".join(num(total[r]) for r in gain)))
                first = ready(plan, bid, copies)
                details.append("first output %s" % clock(first) if first is not None
                               else "never runs in the plan")
            supply = plan["blocks"][bid].get("supply_kw")
            if supply:
                details.append("+%d kW" % (supply * len(data)))
            add("%s–%s" % (clock(time), clock(max(b["end"] for b in data))), "build",
                "`%s` %s ×%d (now %d)" % (bid, BLOCKS[bid], len(data), built[bid]),
                "; ".join(details))
        elif kind == "hand":
            bid, cycles = data
            minutes = plan["blocks"][bid]["cycle"]["time_s"] / 60
            made = {r: q * minutes * len(cycles) for r, q in per_minute(plan, bid).items()}
            add(clock(time), "hand", HAND[bid], "%s over the plan; last at %s" % (
                rates(made), clock(max(c["start"] for c in cycles))))
        elif kind == "research":
            job, parts = data
            inputs = plan["jobs"][job].get("inputs") or {}
            packs = ", ".join("%s %s" % (num(inputs[k]), name) for k, name in PACKS if k in inputs)
            if packs:
                cost = "packs: " + packs
            elif inputs:
                cost = "uses " + rates({k: v for k, v in inputs.items() if k != "fuel"})
            else:
                cost = "uses no items"
            end = max(p["end"] for p in parts)
            busy = sum(p["end"] - p["start"] for p in parts)
            until = "until %s" % clock(end)
            if busy < end - time:
                until += " with breaks (%s of work)" % clock(busy)
            techs = plan["techs"].get(job)
            what = ", ".join("`%s`" % t for t in techs) if techs else OTHER_JOBS[job]
            add(clock(time), "research", what, "%s; %s" % (cost, until))
        else:
            job, _ = data
            name = "`%s`" % CLOSES[job] if job in CLOSES else OTHER_JOBS[job]
            add("**%s**" % clock(time), "**milestone**" if job in CLOSES else "**done**",
                "**%s**" % name, "**minute %.1f**" % (time / 60))
    assert sum(built.values()) - sum(
        b.get("prebuilt", 0) for i, b in plan["blocks"].items()
        if i not in HAND and i != "character") == len(plan["solution"]["builds"])
    return rows


def catalogue(plan, parts):
    rows = ["| Block | One copy | Gives a minute | Takes a minute |", "|---|---|---|---|"]
    for bid, block in plan["blocks"].items():
        if bid == "character" or bid in HAND:
            continue
        made = parts.get(bid, {})
        machines = ["%s: %d" % (MACHINES[n], c) for n, c in made.items() if n in MACHINES]
        infra = []
        for name, entities in INFRA:
            count = sum(made.get(e, 0) for e in entities)
            if count:
                infra.append("%s %d" % (name, count))
        unknown = set(made) - set(MACHINES) - {e for _, es in INFRA for e in es}
        assert not unknown, unknown
        what = ", ".join(machines)
        if infra:
            what += ("; " if what else "") + "with " + ", ".join(infra)
        cycle = block.get("cycle") or {}
        takes = {r: q * 60 / cycle["time_s"]
                 for r, q in cycle.get("inputs", {}).items() if r != "bot_s"}
        gives = per_minute(plan, bid)
        extra = "%d kW" % block["supply_kw"] if block.get("supply_kw") else ""
        if bid == "starter_start":
            what = "burner drill and furnace"
        rows.append("| `%s` %s | %s | %s | %s |" % (
            bid, BLOCKS[bid], what or "–", rates(gives) or extra or "–", rates(takes) or "–"))
    return rows


def replay_parts():
    """blueprints/plan_blocks.lua, written by tools/solver-milestones.py."""
    text = (MOD / "blueprints/plan_blocks.lua").read_text(encoding="utf-8")
    result = {}
    for bid, body in re.findall(r'\["(\w+)"\] = \{copies=\d+, parts=\{(.*?)\}\},', text):
        result[bid] = {n: int(c) for n, c in re.findall(r'\["([\w-]+)"\]=(\d+)', body)}
    return result


def replay_techs(checkout):
    """{research job: the technologies the player finished for it, in order}."""
    jobs = {tech: job for job, tech in CLOSES.items()}
    path = checkout / "tools/chain/speedruns/zaspar-1-59-actions.jsonl"
    result, window = {}, []
    with open(path, encoding="utf-8") as log:
        for line in log:
            event = json.loads(line)
            if event["k"] != "researched":
                continue
            window.append(event["n"])
            if event["n"] in jobs:
                result[jobs[event["n"]]], window = window, []
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--replay", type=Path, default=MOD.parent / "factorio-AIMod-backup-2026-11-30")
    args = parser.parse_args()
    scenario = load(SCENARIO)
    plan = dict(solution=load(SOLUTION), blocks=scenario["blocks"], jobs=scenario["jobs"],
                settings=scenario["settings"], techs=replay_techs(args.replay))
    rows = stages(plan)
    lines = [
        "# Stages of the plan",
        "",
        "Written by `tools/solver-stages.py` (not the mod's STAGES.md: that is tools/replay-stages.py) from `factorio_solver/%s`; don't edit by" % SOLUTION,
        "hand. The plan is the solver's schedule for the blocks of Zaspar's 1:59 speedrun,",
        "from the landing to the rocket. It is a model: not checked in the game, not proven",
        "optimal.",
        "",
        "## Entities",
        "",
        "- **Stage** (`R01`..): a step of the speedrun route, an object of its own that the table",
        "  below shows one to a line, in order of start time. Its parts: what stands before it,",
        "  the action (its kind) and what stands after it. The numbers stay as long as the",
        "  solution isn't recomputed. Consecutive builds of one block are one stage. In the",
        "  mod a stage is a task of the goal machine (`StageTask`) for the stages the mod has",
        "  blueprints for (blueprints/orders.lua).",
        "  - Kinds: `start` (the starting pair), `hand` (hand work), `build` (blocks built),",
        "    `research` (one research), `done` (a research finishing), and the bold",
        "    `milestone` (below).",
        "- **Milestone**: the research that closes the stages above it; the table marks it with a",
        "  bold stage of kind `milestone`. In the mod it is no task but a check: only reached",
        "  or not, with how far it is until it is (`controllers/milestone.lua`). No time is",
        "  kept for it.",
        "- **Block**: the solver's unit, machine counts and rates, not a layout (the",
        "  catalogue at the end). A stage builds blocks; the mod builds blueprints for them.",
        "- Time is minutes:seconds of game time in the plan. Rates are at full work, not what",
        "  is actually produced.",
        "",
        "| Stage | Plan time | Kind | What | Details |",
        "|---|---|---|---|---|",
    ] + rows + [
        "",
        "## Blocks",
        "",
        "A block's machines and its share of the replay's belts and other entities, rounded;",
        "it is not a layout.",
        "",
    ] + catalogue(plan, replay_parts())
    (MOD / ".claude" / "runs" / "solver-plan-stages.md").write_bytes(("\n".join(lines) + "\n").encode("utf-8"))
    print("%d stages" % len(rows))


if __name__ == "__main__":
    main()
