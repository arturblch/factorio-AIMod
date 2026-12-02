"""Writes blueprints/milestones.lua from the speedrun replay (the data of
factorio_solver's replay Gantt chart, as STAGES.md has it): each milestone with
the minute the replay researched it, the technologies it researches since the
milestone before (kept from the file as it stands) and `need`, the buildings of
the replay that stand by then, as the mod counts them: burner drills by ore,
stone furnaces on them (one to each iron and copper drill), labs, red and green
science assembling machines and the power of the steam engines in kW.

The replay's data (tools/chain) is in the backup of 2026-11-30 (--replay), the
solver's code in ..\factorio_solver. Run from the mod's folder with the solver's
Python:
  ..\factorio_solver\.venv\Scripts\python.exe tools\replay-milestones.py
"""
import argparse
import re
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(MOD.parent / "factorio_solver"))
from calibrate import IGNORED, Replay  # noqa: E402

ORES = {"iron-ore": "iron", "copper-ore": "copper", "coal": "coal", "stone": "stone"}
PACKS = {"automation-science-pack": "red", "logistic-science-pack": "green"}
ENGINE_KW = 900
KEYS = ["iron", "copper", "coal", "stone", "furnaces", "labs", "red", "green", "power"]


def entities(replay):
    """Every machine the player built: {name, ore, recipe, t, gone} (ticks)."""
    alive, records = {}, []
    for e in replay.log:
        if "p" not in e or e["k"] not in ("build", "robot", "pick", "recipe"):
            continue
        pos = (round(e["p"][0], 1), round(e["p"][1], 1))
        if e["k"] in ("build", "robot"):
            if e["n"] != "entity-ghost":
                if pos in alive:
                    alive[pos]["gone"] = e["t"]
                alive[pos] = {"name": e["n"], "ore": e.get("o"), "recipe": e.get("r"), "t": e["t"], "gone": None}
                records.append(alive[pos])
        elif e["k"] == "recipe" and pos in alive:
            alive[pos]["recipe"] = e["r"]
        elif e["k"] == "pick" and alive.get(pos, {}).get("name") == e["n"]:
            alive.pop(pos)["gone"] = e["t"]
    return [r for r in records if r["name"] not in IGNORED]


def need(records, tick):
    standing = [r for r in records if r["t"] <= tick and (r["gone"] is None or r["gone"] > tick)]
    count = dict.fromkeys(KEYS, 0)
    for r in standing:
        if r["name"] == "burner-mining-drill" and r["ore"] in ORES:
            count[ORES[r["ore"]]] += 1
        elif r["name"] == "lab":
            count["labs"] += 1
        elif r["name"] == "assembling-machine-1" and r["recipe"] in PACKS:
            count[PACKS[r["recipe"]]] += 1
        elif r["name"] == "steam-engine":
            count["power"] += ENGINE_KW
    count["furnaces"] = count["iron"] + count["copper"]
    return {k: v for k, v in count.items() if v}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--replay", type=Path, default=MOD.parent / "factorio-AIMod-backup-2026-11-30")
    parser.add_argument("--run", default="zaspar-1-59")
    args = parser.parse_args()
    replay = Replay(args.replay, args.run)
    path = MOD / "blueprints" / "milestones.lua"
    text = path.read_text(encoding="utf-8")
    old = [(m.group(1), re.findall(r'"([^"]+)"', m.group(2)))
           for m in re.finditer(r'tech="([^"]+)".*?research=\{([^}]*)\}', text, re.S)]
    done = {name: when for when, name in replay.researched}  # seconds
    records = entities(replay)
    lines = [
        "-- Written by tools/replay-milestones.py from the speedrun replay (STAGES.md):",
        "-- the milestones, the researches it finishes, in its sequence. `minute` is",
        "-- when the replay finishes one, `research` what it researches for it (since",
        "-- the milestone before) and `need` the buildings of the replay standing by then",
        "-- that the mod counts: burner drills by ore, stone furnaces on burner drills,",
        "-- labs, red and green science assembling machines, and the power in kW.",
        "return {"]
    for tech, research in old:
        when = done[tech]
        lines.append('  {tech="%s", minute=%.1f,\n   research={%s},\n   need={%s}},' % (
            tech, when / 60.0, ", ".join('"%s"' % t for t in research),
            ", ".join('["%s"]=%d' % (k, v) for k, v in sorted(need(records, when * 60).items()))))
    lines.append("};")
    path.write_bytes(("\n".join(lines) + "\n").encode("utf-8"))
    print("\n".join(l for l in lines if "need=" in l or "minute" in l))


if __name__ == "__main__":
    main()
