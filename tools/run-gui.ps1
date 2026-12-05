<#
.SYNOPSIS
  Starts the AIPlay scenario in a game window, to watch the bot play.

.DESCRIPTION
  The Steam build only opens its window when Steam starts it. The game gets a
  profile of its own in a new %TEMP%\aimod-gui-<time> folder (a copy of the
  mod, only base and AIMod enabled, windowed, no sound), so your saves, mod
  list and settings are not touched.
  Your player-data.json is copied into that folder first, in case Steam Cloud
  writes over it. Steam shows you as in game. The map differs from the
  headless runs': the game takes no seed here.
  The bot's log: <folder>\data\script-output\output.log.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\run-gui.ps1 -Peaceful -Speed 5
#>
param(
  [string]$Steam = "C:\Program Files (x86)\Steam\steam.exe",
  # peaceful mode: biters attack only when attacked
  [switch]$Peaceful,
  # game speed from the start (1 = normal; above ~8 the CPU is the limit);
  # in game: /c game.speed = 1
  [double]$Speed = 1
)
$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path -LiteralPath $Steam)) { throw "Steam not found: $Steam" }
if (Get-Process factorio -ErrorAction SilentlyContinue) { throw "Factorio is already running, close it first" }

$work = Join-Path ([System.IO.Path]::GetTempPath()) ("aimod-gui-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
$mods = Join-Path $work "mods"
$data = Join-Path $work "data"
$modCopy = Join-Path $mods "AIMod"
New-Item -ItemType Directory -Force $modCopy, $data | Out-Null
$notMod = @(".git", ".github", ".claude", ".vscode", "tools", "tests")
Get-ChildItem -LiteralPath $repo -Force |
  Where-Object { $notMod -notcontains $_.Name -and $_.Extension -ne ".zip" } |
  ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $modCopy -Recurse -Force }
# set on the map's start, in the copy's scenario
$init = @()
# as run-headless.ps1 -Peaceful: biters attack only when attacked
if ($Peaceful) { $init += "    for _, surface in pairs(game.surfaces) do surface.peaceful_mode = true end" }
if ($Speed -ne 1) { $init += "    game.speed = " + $Speed.ToString([System.Globalization.CultureInfo]::InvariantCulture) }
if ($init.Count -gt 0) {
  Add-Content -Encoding Ascii -LiteralPath (Join-Path $modCopy "scenarios\AIPlay\control.lua") (
    @("", "handler.add_lib({", "  on_init = function()") + $init + @("  end", "})"))
}

$cfg = Join-Path $work "config.ini"
@"
[path]
read-data=__PATH__executable__/../../data
write-data=$($data -replace '\\', '/')

[graphics]
full-screen=false
"@ | Set-Content -Encoding Ascii $cfg
ConvertTo-Json -Depth 3 @{ mods = @(@{ name = "base"; enabled = $true }, @{ name = "AIMod"; enabled = $true }) } |
  Set-Content -Encoding Ascii (Join-Path $mods "mod-list.json")

$playerData = Join-Path $env:APPDATA "Factorio\player-data.json"
if (Test-Path -LiteralPath $playerData) { Copy-Item -LiteralPath $playerData -Destination (Join-Path $work "player-data.backup.json") }

Start-Process -FilePath $Steam -ArgumentList @("-applaunch", "427520", "--config", "`"$cfg`"", "--mod-directory", "`"$mods`"",
  "--load-scenario", "AIMod/AIPlay", "--disable-audio")
Write-Host "Starting Factorio. Folder: $work"
