"""Writes STAGES.md: the stages of Zaspar's 1:59 speedrun as its replay shows them
(the waves of the Gantt chart factorio_solver/replay_gantt.py draws from the
action log), numbered R01.. in order of start time - one table line each, for the
user and later work to refer to by number. The milestones' technologies come
from blueprints/milestones.lua; their time is the replay's.

The replay's data (tools/chain) is in the backup of 2026-11-30 (--replay), the
solver's code in ..\factorio_solver. Run from the mod's folder with the solver's
Python:
  ..\factorio_solver\.venv\Scripts\python.exe tools\replay-stages.py
"""
import argparse
import re
import sys
from pathlib import Path

MOD = Path(__file__).resolve().parent.parent
SOLVER = MOD.parent / "factorio_solver"
sys.path.insert(0, str(SOLVER))
import replay_gantt  # noqa: E402
from calibrate import Replay  # noqa: E402

GAP_S = 90          # the Gantt chart's default: builds closer than this are one wave
LINKS = "belts, inserters, poles, pipes, chests"


def row_title(entity):
    """The row of the chart for an entity, in English; None = not shown."""
    name, recipe, ore = entity["name"], entity["recipe"], entity["ore"]
    if name in replay_gantt.IGNORED:
        return None
    if name in replay_gantt.LINK:
        return LINKS
    label = name.replace("-", " ")
    if name.endswith("mining-drill") or name.endswith("furnace"):
        return "%s: %s" % (label, (ore if name.endswith("drill") else recipe) or "not set")
    if name.startswith("assembling-machine") or name == "chemical-plant":
        return "%s: %s" % (label, recipe or "not set")
    return label


def clock(seconds):
    seconds = int(seconds)
    return "%d:%02d" % (seconds // 60, seconds % 60)


def milestone_techs():
    text = (MOD / "blueprints" / "milestones.lua").read_text(encoding="utf-8")
    out = []
    for m in re.finditer(r'tech="([^"]+)".*?research=\{([^}]*)\}', text, re.S):
        out.append((m.group(1), re.findall(r'"([^"]+)"', m.group(2))))
    return out


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--replay", type=Path, default=MOD.parent / "factorio-AIMod-backup-2026-11-30")
    parser.add_argument("--run", default="zaspar-1-59")
    args = parser.parse_args()
    replay_gantt.row_title = row_title
    replay = Replay(args.replay, args.run)

    events = []  # (start seconds, order, line fields)
    rows = replay_gantt.collect(replay, None)
    for title, stage in rows.items():
        for w in replay_gantt.waves(stage, GAP_S * 60):
            if title == LINKS or not max(x["after"] for x in replay_gantt.waves(stage, GAP_S * 60)):
                continue  # links join the machines of the waves, they are no stage of their own
            start, end = w["start"] / 60, w["end"] / 60
            span = clock(start) if int(start) == int(end) else "%s–%s" % (clock(start), clock(end))
            events.append((start, 1, span, "build", "%s ×%d (now %d)" % (title, w["built"], w["after"]), ""))

    techs = {name: (start, end, packs) for name, start, end, packs in replay_gantt.research_rows(replay, None)}
    for tech, names in milestone_techs():
        names = [n for n in names if n in techs]
        if not names:
            continue
        by_packs = [n for n in names if techs[n][2] != "открыто действием"]
        start = min(techs[n][0] for n in (by_packs or names))
        end = techs[tech][1]
        packs = [techs[n][2] for n in names if techs[n][2] != "открыто действием"]
        total = {}
        for p in packs:
            for part in p.split(", "):
                k, v = part.split(" x")
                total[k] = total.get(k, 0) + int(v)
        detail = "packs: " + ", ".join("%d %s" % (v, k) for k, v in total.items()) if total else ""
        events.append((start, 2, clock(start), "research", ", ".join("`%s`" % n for n in names),
                       "%s; until %s" % (detail, clock(end)) if detail else "until %s" % clock(end)))
        events.append((end, 0, "**%s**" % clock(end), "**milestone**", "**`%s`**" % tech,
                       "**minute %.1f**" % (end / 60.0)))
    launch = replay.launch_s
    events.append((launch, 0, "**%s**" % clock(launch), "**done**", "**rocket launch**",
                   "**minute %.1f**" % (launch / 60.0)))
    events.sort(key=lambda e: (e[0], e[1], e[4]))

    lines = [
        "# Stages of the speedrun", "",
        "Written by `tools/replay-stages.py` from the replay `%s` as `factorio_solver/replay_gantt.py` draws it"
        % args.run, "(`results/replay-%s.gantt.html`); don't edit by hand. It is the player's real run, from the"
        % args.run, "landing to the launch, not a model: what the replay's action log says was built and when.", "",
        "## Entities", "",
        "- **Stage** (`R01`..): a step of the speedrun route, an object of its own that the table",
        "  below shows one to a line, in order of start time. Its parts: what stands before it,",
        "  the action (its kind) and what stands after it. The numbers stay as long as the replay",
        "  isn't read again. A `build` stage is a wave of the chart: the builds of one row (a machine,",
        "  its recipe or ore) with gaps of at most %d s; `(now N)` is how many of the row stand after" % GAP_S,
        "  it, taken-down machines subtracted. A `research` stage is the researches leading to a",
        "  milestone, from the end of the one before. In the mod a stage is a task of the goal",
        "  machine (`StageTask`) for the stages the mod has blueprints for (blueprints/orders.lua).",
        "  - Kinds: `build` (a wave of builds), `research` (the researches of one milestone), and",
        "    the bold `milestone` and `done` (below).",
        "- **Milestone**: the research that closes the stages above it; the table marks it with a",
        "  bold stage of kind `milestone`. In the mod it is no task but a check: only reached",
        "  or not, with how far it is until it is (`controllers/milestone.lua`). The tick it was",
        "  reached is only shown (`controllers/splits_gui.lua`): nothing decides by it.",
        "- Time is minutes:seconds of game time in the replay. Hand work (rocks, hand-crafting) is not",
        "  in the log, so it has no stage; nor have the links (belts, inserters, poles, pipes, chests)",
        "  that the chart draws as one row.", "",
        "| Stage | Time | Kind | What | Details |", "|---|---|---|---|---|"]
    for i, (_, _, span, kind, what, detail) in enumerate(events, 1):
        lines.append("| R%02d | %s | %s | %s | %s |" % (i, span, kind, what, detail))
    (MOD / "STAGES.md").write_bytes(("\n".join(lines) + "\n").encode("utf-8"))
    print("%d stages" % len(events))


if __name__ == "__main__":
    main()
