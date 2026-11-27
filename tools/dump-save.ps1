<#
.SYNOPSIS
  Dumps the statistics a save keeps of its whole game into JSON, without a
  window: what was built and mined, items and fluids made and used, every
  2 minutes (the 10-hour precision: 300 samples of 2 minutes), plus the
  base standing at the end (entities by name, assemblers by recipe) and
  the technologies researched.

.DESCRIPTION
  A save's own control.lua isn't loaded and a won game doesn't tick, so the
  dump is a small mod made here: its script.on_init runs when the mod is
  added to an old save, with `game` there. The game runs with --benchmark
  for a few ticks, with a config, mods folder and data folder of its own in
  %TEMP%\aimod-dump (%APPDATA%\Factorio is never touched). Used for the
  speedrun saves of PLAN-archive.md ("Разбор сохранений спидрана 2.0.77"),
  which the 2.1 game still loads.

  powershell -ExecutionPolicy Bypass -File tools\dump-save.ps1 -Save "C:\...\DS 3_28.zip" -Out tools\chain\speedruns\derek-3-28.json

  The series in the JSON are oldest first: series[0] is the empty sample
  before the game started, series[k] is minutes 2k-2..2k (compare.js upTo;
  checked against the replays tick by tick, tools/replay-log.lua), and the
  sample under way at the save is left out.
#>
param(
  [Parameter(Mandatory = $true)][string]$Save,
  [Parameter(Mandatory = $true)][string]$Out,
  [string]$Factorio = "C:\Program Files (x86)\Steam\steamapps\common\Factorio\bin\x64\factorio.exe"
)
$ErrorActionPreference = "Stop"
$work = Join-Path $env:TEMP "aimod-dump"
$mods = Join-Path $work "mods"
$data = Join-Path $work "data"
# (Remove-Item trips over the 8.3 name %TEMP% may have)
if (Test-Path -LiteralPath $work) { [System.IO.Directory]::Delete($work, $true) }
$mod = Join-Path $mods "save-dump"
New-Item -ItemType Directory -Force $mod, $data | Out-Null

@'
{"name": "save-dump", "version": "0.1.0", "title": "Save dump", "author": "AIMod", "factorio_version": "2.1",
 "dependencies": ["base"]}
'@ | Set-Content -Encoding Ascii (Join-Path $mod "info.json")

@'
local P = defines.flow_precision_index.ten_hours
local SAMPLE_TICKS = 2 * 60 * 60

-- every name of `stats` in `category` with a nonzero sample: its counts, oldest first
local function series(stats, category, samples)
  local out = {}
  local names = category == "input" and stats.input_counts or stats.output_counts
  for name in pairs(names) do
    local s, any = {}, false
    for k = 1, samples do
      -- sample_index 1 is the newest
      local v = stats.get_flow_count{name = name, category = category, precision_index = P,
        sample_index = samples - k + 1, count = true}
      s[k] = v
      if v ~= 0 then any = true end
    end
    if any then out[name] = s end
  end
  return out
end

script.on_init(function()
  local force = game.forces.player
  local surface = game.surfaces.nauvis
  local samples = math.min(300, math.ceil(game.tick / SAMPLE_TICKS))
  local build = force.get_entity_build_count_statistics(surface)
  local items = force.get_item_production_statistics(surface)
  local fluids = force.get_fluid_production_statistics(surface)
  local out = {tick = game.tick, sample_minutes = 2, samples = samples,
    built = series(build, "input", samples), mined = series(build, "output", samples),
    made = series(items, "input", samples), used = series(items, "output", samples),
    fluids_made = series(fluids, "input", samples), fluids_used = series(fluids, "output", samples),
    final = {}, recipes = {}, researched = {}}
  for _, e in pairs(surface.find_entities_filtered{force = force}) do
    out.final[e.name] = (out.final[e.name] or 0) + 1
    if e.type == "assembling-machine" or e.type == "furnace" then
      local r = e.get_recipe()
      if r then
        local key = e.name .. ":" .. r.name
        out.recipes[key] = (out.recipes[key] or 0) + 1
      end
    end
  end
  for name, t in pairs(force.technologies) do
    if t.researched and t.enabled then out.researched[#out.researched + 1] = name end
  end

  -- the map within MAP_RADIUS tiles of the spawn, chunk by chunk (32 x 32):
  -- what is left of each resource (tiles, amount), water tiles, trees,
  -- rocks; where the offshore pumps stand and what each mining drill mines
  local MAP_RADIUS = 640
  local spawn = force.get_spawn_position(surface)
  local water, rocks = {}, {}
  for name in pairs(prototypes.tile) do if name:find("water") then water[#water + 1] = name end end
  for name, p in pairs(prototypes.entity) do
    if p.type == "simple-entity" and name:find("rock") then rocks[#rocks + 1] = name end
  end
  local map = {spawn = spawn, radius = MAP_RADIUS, chunks = {}, pumps = {}, drills = {}}
  for chunk in surface.get_chunks() do
    local area = chunk.area
    local cx, cy = (area.left_top.x + area.right_bottom.x) / 2, (area.left_top.y + area.right_bottom.y) / 2
    if math.abs(cx - spawn.x) <= MAP_RADIUS and math.abs(cy - spawn.y) <= MAP_RADIUS then
      local c = {x = chunk.x, y = chunk.y, res = {}}
      for _, e in pairs(surface.find_entities_filtered{area = area, type = "resource"}) do
        local r = c.res[e.name] or {tiles = 0, amount = 0}
        r.tiles = r.tiles + 1
        r.amount = r.amount + e.amount
        c.res[e.name] = r
      end
      c.water = surface.count_tiles_filtered{area = area, name = water}
      c.trees = surface.count_entities_filtered{area = area, type = "tree"}
      c.rocks = surface.count_entities_filtered{area = area, name = rocks}
      if next(c.res) or c.water > 0 or c.trees > 0 or c.rocks > 0 then map.chunks[#map.chunks + 1] = c end
    end
  end
  for _, e in pairs(surface.find_entities_filtered{force = force, name = "offshore-pump"}) do
    map.pumps[#map.pumps + 1] = {x = e.position.x, y = e.position.y}
  end
  for _, e in pairs(surface.find_entities_filtered{force = force, type = "mining-drill"}) do
    local t = e.mining_target
    map.drills[#map.drills + 1] = {x = e.position.x, y = e.position.y, name = e.name, target = t and t.name or nil}
  end
  out.map = map
  helpers.write_file("save-dump.json", helpers.table_to_json(out))
  log("save-dump: written, tick " .. game.tick .. ", " .. samples .. " samples")
end)
'@ | Set-Content -Encoding Ascii (Join-Path $mod "control.lua")

$cfg = Join-Path $work "config.ini"
@"
[path]
read-data=__PATH__executable__/../../data
write-data=$($data -replace '\\', '/')
"@ | Set-Content -Encoding Ascii $cfg
# only base and the dump (the expansion mods off)
$gameData = Join-Path (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $Factorio))) "data"
$modList = @(@{ name = "base"; enabled = $true }, @{ name = "save-dump"; enabled = $true })
Get-ChildItem -LiteralPath $gameData -Directory |
  Where-Object { $_.Name -ne "base" -and $_.Name -ne "core" -and (Test-Path (Join-Path $_.FullName "info.json")) } |
  ForEach-Object { $modList += @{ name = $_.Name; enabled = $false } }
ConvertTo-Json -Depth 3 @{ mods = $modList } | Set-Content -Encoding Ascii (Join-Path $mods "mod-list.json")

$log = Join-Path $work "factorio.log"
$args = @("--config", "`"$cfg`"", "--mod-directory", "`"$mods`"", "--benchmark", "`"$Save`"", "--benchmark-ticks", "3",
  "--disable-audio")
$p = Start-Process -FilePath $Factorio -ArgumentList $args -NoNewWindow -Wait -PassThru -RedirectStandardOutput $log
$dump = Join-Path (Join-Path $data "script-output") "save-dump.json"
if (-not (Test-Path $dump)) {
  Get-Content $log | Select-String -Pattern "Error|error|save-dump" | Select-Object -Last 20 | ForEach-Object { $_.Line }
  throw "no dump written (exit $($p.ExitCode)); the log: $log"
}
New-Item -ItemType Directory -Force (Split-Path -Parent $Out) | Out-Null
Copy-Item $dump $Out -Force
Get-Content $log | Select-String -Pattern "save-dump:" | ForEach-Object { $_.Line }
Write-Output ("dump: " + (Resolve-Path $Out).Path + ", " + (Get-Item $Out).Length + " bytes")
