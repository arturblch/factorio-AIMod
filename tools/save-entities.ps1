<#
.SYNOPSIS
  Dumps every entity of the player's force in a save as JSON, without a window:
  name, type, position, direction, an assembling machine's or furnace's recipe,
  an underground belt's end, what a drill mines. For cutting a speedrun base
  into blueprints (tools/solver-blocks.js).

.DESCRIPTION
  A save's own control.lua isn't loaded and a won game doesn't tick, so the
  dump is a small mod made here: its script.on_init runs when the mod is added
  to an old save. The game runs with --benchmark for a few ticks, with a
  config, mods folder and data folder of its own in %TEMP%\aimod-save-entities
  (%APPDATA%\Factorio is never touched, the save is only read).

  powershell -ExecutionPolicy Bypass -File tools\save-entities.ps1 -Save "C:\...\DS 3_28.zip" -Out .claude\runs\entities.json
#>
param(
  [Parameter(Mandatory = $true)][string]$Save,
  [Parameter(Mandatory = $true)][string]$Out,
  [string]$Factorio = "C:\Program Files (x86)\Steam\steamapps\common\Factorio\bin\x64\factorio.exe"
)
$ErrorActionPreference = "Stop"
$work = Join-Path $env:TEMP "aimod-save-entities"
$mods = Join-Path $work "mods"
$data = Join-Path $work "data"
# (Remove-Item trips over the 8.3 name %TEMP% may have)
if (Test-Path -LiteralPath $work) { [System.IO.Directory]::Delete($work, $true) }
$mod = Join-Path $mods "save-entities"
New-Item -ItemType Directory -Force $mod, $data | Out-Null

@'
{"name": "save-entities", "version": "0.1.0", "title": "Save entities", "author": "AIMod", "factorio_version": "2.1",
 "dependencies": ["base"]}
'@ | Set-Content -Encoding Ascii (Join-Path $mod "info.json")

@'
script.on_init(function()
  local out = {}
  for _, e in pairs(game.surfaces.nauvis.find_entities_filtered{force = game.forces.player}) do
    if e.type ~= "character" then
      local item = {n = e.name, t = e.type, x = e.position.x, y = e.position.y, d = e.direction}
      if e.type == "assembling-machine" or e.type == "furnace" then
        local recipe = e.get_recipe()
        if not recipe and e.type == "furnace" and e.previous_recipe then recipe = e.previous_recipe.name end
        if recipe then item.r = type(recipe) == "string" and recipe or recipe.name or recipe end
        if type(item.r) ~= "string" then item.r = item.r and item.r.name end
      end
      if e.type == "underground-belt" then item.u = e.belt_to_ground_type end
      if e.type == "mining-drill" then item.m = e.mining_target and e.mining_target.name end
      out[#out + 1] = item
    end
  end
  helpers.write_file("entities.json", helpers.table_to_json(out))
  log("save-entities: " .. #out .. " entities")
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
$modList = @(@{ name = "base"; enabled = $true }, @{ name = "save-entities"; enabled = $true })
Get-ChildItem -LiteralPath $gameData -Directory |
  Where-Object { $_.Name -ne "base" -and $_.Name -ne "core" -and (Test-Path (Join-Path $_.FullName "info.json")) } |
  ForEach-Object { $modList += @{ name = $_.Name; enabled = $false } }
ConvertTo-Json -Depth 3 @{ mods = $modList } | Set-Content -Encoding Ascii (Join-Path $mods "mod-list.json")

$log = Join-Path $work "factorio.log"
$all = @("--config", "`"$cfg`"", "--mod-directory", "`"$mods`"", "--benchmark", "`"$Save`"", "--benchmark-ticks", "3",
  "--disable-audio")
$p = Start-Process -FilePath $Factorio -ArgumentList $all -NoNewWindow -Wait -PassThru -RedirectStandardOutput $log
$dump = Join-Path (Join-Path $data "script-output") "entities.json"
if (-not (Test-Path $dump)) {
  Get-Content $log | Select-String -Pattern "Error|error|save-entities" | Select-Object -Last 20 | ForEach-Object { $_.Line }
  throw "no dump written (exit $($p.ExitCode)); the log: $log"
}
New-Item -ItemType Directory -Force (Split-Path -Parent $Out) | Out-Null
Copy-Item $dump $Out -Force
Get-Content $log | Select-String -Pattern "save-entities:" | ForEach-Object { $_.Line }
Write-Output ("dump: " + (Resolve-Path $Out).Path + ", " + (Get-Item $Out).Length + " bytes")
