# Running and testing

No build step: the mod is loaded from the repository through a junction `%APPDATA%\Factorio\mods\AIMod` → repo. All automated runs are headless via `tools/run-headless.ps1` (the Steam build won't start its GUI outside Steam, and a Steam launch with a custom `--config` risks Steam Cloud overwriting the user's `player-data.json`). It copies the mod to `%TEMP%\aimod-headless` (`-WorkDir`; a run deletes it first, so parallel runs need their own), appends a test entry point to the copy's `control.lua` and runs `factorio --test-scenario AIMod/AIPlay`, headless with a real player. Linux: PowerShell 7 with `-Factorio` or `FACTORIO`.

- Scenarios are in `tests/scenarios.lua`.
- `-Unit`: unit tests, a few seconds. Without it: a scenario run (default `automation`), `-Peaceful -Seed 4`.
- `-Belt` (`belt_run.lua`: a routed belt with an underground pair carries ore) and `-Smelter` (`smelter_run.lua`: the drill pair feeds its 24 furnaces, 7.58 plates/s), both a few seconds, with `-Peaceful`.
- `-Scenario <name>`, `-Plan <name>`, `-Off "rule,rule"`, `-After <minutes>` (play on after the goal), `-Orient S|W|N|E`, `-Mirror`, `-Record`.
- A run passes at the goal; fails on the time limit, a 20-minute stall, a blueprint given up on, a dead character or the storage audit. One line per seed with the minute of each milestone, then the `held` lines of `held.lua`: what held each leg (how to read them: root `CLAUDE.md`, "The method"). Sampling does not change the game. Besides the `held` lines of a leg: `belt heads with no line` (ends of ours no line reaches) and `plates <item> from <block>: makes X/s, takers want Y/s` (`SHORT` when the takers ask more at full work than the block makes or the belt carries; an upper bound, a gear machine asks 2 plates/s until its output is full), and `<item> (made on the way, N now)`: what the machines of each item that is not a pack were at.
- Runs are deterministic, but one change shifts the whole game: between two runs only the first difference has a clear cause.
- Scenarios past `logistic-science-pack` have not been run; their limits are guesses.
- Maps: runs use `--map-gen-seed` with default settings. A map exchange string carries settings across versions but not the generator, and `--test-scenario` takes none.
- `-Save <save.zip> -Minutes <n>`: carry on headless from a saved scenario run (`--test-save`), about 30 s for 10 game minutes from minute 60 (2026-12-10). Scenario, seed and rules left out are the save's. The run ends at the scenario's milestone; `-After <minutes>` plays on past it. Changed rules and tasks apply; what the save already holds does not change (blocks built, the plan of the base, belts planned).
- A change meant to leave behaviour as it was: run the same save before and after and compare the `[test]` lines of `run-save.log` with the wall-time prefix stripped. They must be the same, `held` lines too.
- Making saves: `tools\run-gui.ps1 -Saves "35,50,60,75"` (`-Scenario`, `-Seed`; default `oil-gathering`, 4), to `.claude/saves/`, not in git. Headless runs write none (`auto_save`, `server_save`, autosave: nothing, 2026-12-10), so the game runs in a window, through Steam, which asks the user to allow the arguments: ask the user first. Make them anew after a change of blueprints or of the plan of the base.
- Logs: `%TEMP%\aimod-headless\run-<seed>.log` / `unit.log` and `...\data\script-output\output.log`. Grep them; don't read them whole.
- CI (`.github/workflows/tests.yml`) runs the same script. On a Factorio version bump change `FACTORIO_VERSION` and `FACTORIO_SHA256` together.
- Watching the bot: `tools\run-gui.ps1` (through Steam; ask the user first).

## The test library

- `lib/testing.lua` (`describe`/`it`, `T.eq/same/near/truthy/falsy`; `describe` bodies run before `game` exists), `lib/fakes.lua` (a fake player; real prototypes and surfaces), `lib/lab.lua` (an empty surface), `lib/fixtures.lua`.
- A new test file goes into the `require` list of `unit_runner.lua`.
