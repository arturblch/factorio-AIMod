"""Writes factorio_solver's replay plan (results/zaspar-1-59-full.json, STAGES.md)
into the mod:
 - blueprints/milestones.lua: the milestones (tests/scenario_test.lua measures
   them, blueprints/stages.lua follows them) - the researches the solver
   finishes, in its sequence, each with its minute, its technologies, the
   buildings that stand by then and the blocks built by then;
 - blueprints/plan_blocks.lua: what those blocks are made of.
The blocks' make-up (machines and what goes with them, per copy) and the
technologies come from factorio_solver's calibrate.py run again on the replay
data, which the mod no longer carries: --replay points at a checkout from
before 2026-11-30.

Run from the mod's folder with the solver's Python:
  ..\\factorio_solver\\.venv\\Scripts\\python.exe tools\\solver-milestones.py
"""
import argparse
import importlib.util
import json
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
SOLVER = MOD.parent / "factorio_solver"
# the scenario's job -> the technology that closes it, in the plan's sequence
MILESTONES = [("research_automation", "automation"),
              ("research_drill", "electric-mining-drill"),
              ("research_steel", "steel-processing"),
              ("research_logistic", "logistic-science-pack"),
              ("research_oil", "oil-gathering"),
              ("research_chemical", "chemical-science-pack"),
              ("research_processing", "processing-unit"),
              ("research_utility", "utility-science-pack"),
              ("research_fuel", "rocket-fuel"), ("research_silo", "rocket-silo")]
# What of the plan's buildings the mod counts: {key: (machine, the blocks)}.
# Burner drills are told apart by the ore their block is on.
COUNTED = [
    ("iron", "burner-mining-drill", ["burner_iron"]),
    ("copper", "burner-mining-drill", ["burner_copper"]),
    ("coal", "burner-mining-drill", ["burner_fuel"]),
    ("stone", "burner-mining-drill", ["burner_stone"]),
    ("furnaces", "stone-furnace", ["burner_iron", "burner_copper"]),
    ("labs", "lab", ["labs_early", "labs"]),
    ("red", "assembling-machine-1", ["science_red_early", "science_red"]),
    ("green", "assembling-machine-1", ["science_green"]),
]
# the drill and the furnace standing at the start
START = {"iron": 1, "furnaces": 1}


def load(path):
    return json.loads((SOLVER / path).read_text(encoding="utf-8"))


def built(solution, until):
    """{block: count} of the builds finished by `until`."""
    count = {}
    for build in solution["builds"]:
        if build["end"] <= until:
            count[build["block"]] = count.get(build["block"], 0) + 1
    return count


def need(count, parts, blocks):
    """{key: number} of the buildings counted, with `count` blocks standing."""
    result = {}
    for key, machine, names in COUNTED:
        total = START.get(key, 0) + sum(
            count.get(name, 0) * round(parts[name][1].get(machine, 0)) for name in names)
        if total:
            result[key] = total
    power = sum(n * blocks[name].get("supply_kw", 0) for name, n in count.items())
    if power:
        result["power"] = power
    return result


def replay_blocks(replay_data):
    """({block: (copies, {entity: count per copy})}, the scenario's block names),
    as calibrate.py makes the replay scenario's blocks."""
    sys.path.insert(0, str(SOLVER))
    import calibrate
    parts = {}
    construction = calibrate.Builder.construction

    def record(self, bid, title, copies, machines, infra, share, *args, **extra):
        made = {name: count / copies for name, count in machines.items()}
        for name, count in infra.items():
            made[name] = made.get(name, 0) + count * share / copies
        parts[bid] = (copies, made)
        return construction(self, bid, title, copies, machines, infra, share, *args, **extra)

    calibrate.Builder.construction = record
    scenario, _ = calibrate.calibrate(replay_data, "zaspar-1-59", 0, calibrate.BATCH_S)
    return {bid: parts[bid] for bid in scenario["blocks"] if bid in parts}, set(scenario["blocks"])


def replay_techs(checkout):
    spec = importlib.util.spec_from_file_location("solver_stages", MOD / "tools/solver-stages.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.replay_techs(checkout)


def lua_counts(count):
    return "{" + ", ".join('["%s"]=%d' % (name, count[name]) for name in sorted(count)) + "}"


def write(path, lines):
    (MOD / path).write_bytes(("\n".join(lines) + "\n").encode("utf-8"))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--replay", type=Path, default=MOD.parent / "factorio-AIMod-backup-2026-11-30")
    replay = parser.parse_args().replay
    blocks, names = replay_blocks(replay)
    techs = replay_techs(replay)
    solved = load("results/zaspar-1-59-full.json")
    scenario = load("scenarios/zaspar-1-59-full.json")
    if {build["block"] for build in solved["builds"]} - names:
        raise SystemExit("the replay data gives other blocks than the saved solution's")

    lines = [
        "-- Written by tools/solver-milestones.py from factorio_solver's replay plan",
        "-- (STAGES.md): the milestones, the researches it has to finish, in",
        "-- its sequence. `minute` is when it finishes one, `research` what it",
        "-- researches for it (since the milestone before), `blocks` what it has",
        "-- built by then (their make-up: plan_blocks.lua) and `need` the buildings of",
        "-- those the mod counts, the starting pair included: burner drills by ore,",
        "-- stone furnaces on burner drills, labs, red and green science assembling",
        "-- machines, and the power in kW.",
        "return {",
    ]
    ends = {}
    for job in solved["jobs"]:
        ends[job["job"]] = max(ends.get(job["job"], 0), job["end"])
    for job, tech in MILESTONES:
        count = built(solved, ends[job])
        lines.append('  {tech="%s", minute=%.1f,\n   research={%s},\n   need=%s,\n   blocks=%s},' % (
            tech, ends[job] / 60, ", ".join('"%s"' % t for t in techs[job]),
            lua_counts(need(count, blocks, scenario["blocks"])), lua_counts(count)))
    lines.append("};")
    write("blueprints/milestones.lua", lines)

    table = ["-- Written by tools/solver-milestones.py: the blocks of the solver's replay",
             "-- scenario - how many copies it may build, and what one copy is made of",
             "-- (machines and their share of the replay's belts, inserters, pipes, ...,",
             "-- rounded).",
             "return {"]
    for bid, (copies, made) in blocks.items():
        table.append('  ["%s"] = {copies=%d, parts={%s}},' % (bid, copies, ", ".join(
            '["%s"]=%d' % (name, round(made[name])) for name in sorted(made) if round(made[name]) > 0)))
    table.append("};")
    write("blueprints/plan_blocks.lua", table)
    print("\n".join(line for line in "\n".join(lines).split("\n") if "blocks=" not in line))
    print(len(blocks), "blocks")


if __name__ == "__main__":
    main()
