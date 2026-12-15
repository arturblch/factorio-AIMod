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

  With -Saves it makes saves to carry on headless from (run-headless.ps1 -Save)
  instead of showing the bot: the scenario of -Scenario on the map of -Seed,
  peaceful, at speed 100. It waits for the game (confirm the arguments in
  Steam's dialog), saves at the given minutes, closes the game after the last
  one and copies the saves to -Out. Press nothing in the game window.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\run-gui.ps1 -Peaceful -Speed 5
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\run-gui.ps1 -Saves "35,50,60,75"
#>
param(
  [string]$Steam = "C:\Program Files (x86)\Steam\steam.exe",
  # peaceful mode: biters attack only when attacked
  [switch]$Peaceful,
  # game speed from the start (1 = normal; above ~8 the CPU is the limit);
  # in game: /c game.speed = 1
  [double]$Speed = 1,
  # minutes of game time to save a scenario run at, comma separated
  [string]$Saves,
  [string]$Scenario = "oil-gathering",
  [uint32]$Seed = 4,
  [string]$Out,
  # prepare the game's folder and stop there (to check it without a window)
  [switch]$NoLaunch
)
$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path -LiteralPath $Steam)) { throw "Steam not found: $Steam" }
if (-not $NoLaunch -and (Get-Process factorio -ErrorAction SilentlyContinue)) { throw "Factorio is already running, close it first" }
$minutes = @($Saves -split ',' | Where-Object { $_.Trim() } | ForEach-Object { [int]$_.Trim() } | Sort-Object)
if (-not $Out) { $Out = Join-Path $repo ".claude\saves" }

$work = Join-Path ([System.IO.Path]::GetTempPath()) ("aimod-gui-" + (Get-Date -Format "yyyyMMdd-HHmmss"))
$mods = Join-Path $work "mods"
$data = Join-Path $work "data"
$modCopy = Join-Path $mods "AIMod"
New-Item -ItemType Directory -Force $modCopy, $data | Out-Null
$notMod = @(".git", ".github", ".claude", ".vscode", "tools")
if ($minutes.Count -eq 0) { $notMod += "tests" }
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

if ($minutes.Count -gt 0) {
  # the scenario test plays the run; a window has no --test-arg, so its flags are written into the copy
  $test = Join-Path $modCopy "tests\scenario_test.lua"
  $flags = "scenario:$Scenario,peaceful"
  [System.IO.File]::WriteAllText($test, [System.IO.File]::ReadAllText($test).Replace('script.test_arg or ""', "`"$flags`""))
  Add-Content -Encoding Ascii -LiteralPath (Join-Path $modCopy "control.lua") (@(
    "",
    "require 'tests/scenario_test'",
    "local CHECKPOINTS = {$($minutes -join ', ')};",
    "script.on_nth_tick(600, function()",
    "  storage.saved = storage.saved or {};",
    "  if(game.tick == 0) then",
    "    log('[save] seed ' .. game.surfaces[1].map_gen_settings.seed);",
    "    game.speed = 100;",
    "  end",
    "  for _, minute in ipairs(CHECKPOINTS) do",
    "    if(game.tick >= minute * 3600 and not storage.saved[minute]) then",
    "      storage.saved[minute] = true;",
    "      game.auto_save('min' .. minute);",
    "      log('[save] min' .. minute .. ' at t=' .. game.tick);",
    "    end",
    "  end",
    "end);"))
}

$cfg = Join-Path $work "config.ini"
@"
[path]
read-data=__PATH__executable__/../../data
write-data=$($data -replace '\\', '/')

[graphics]
full-screen=false

[other]
check-updates=false
autosave-interval=0
"@ | Set-Content -Encoding Ascii $cfg
ConvertTo-Json -Depth 3 @{ mods = @(@{ name = "base"; enabled = $true }, @{ name = "AIMod"; enabled = $true }) } |
  Set-Content -Encoding Ascii (Join-Path $mods "mod-list.json")

$playerData = Join-Path $env:APPDATA "Factorio\player-data.json"
if (Test-Path -LiteralPath $playerData) { Copy-Item -LiteralPath $playerData -Destination (Join-Path $work "player-data.backup.json") }

$start = @("-applaunch", "427520", "--config", "`"$cfg`"", "--mod-directory", "`"$mods`"",
  "--load-scenario", "AIMod/AIPlay", "--disable-audio")
if ($minutes.Count -gt 0) { $start += @("--map-gen-seed", "$Seed") }
if ($NoLaunch) { Write-Host "Prepared, not started. Folder: $work"; return }
Start-Process -FilePath $Steam -ArgumentList $start
Write-Host "Starting Factorio. Folder: $work"
if ($minutes.Count -eq 0) { return }

Write-Host "Confirm the arguments in Steam's dialog."
$log = Join-Path $data "factorio-current.log"
$last = Join-Path $data "saves\_autosave-min$($minutes[-1]).zip"
function Find-Game { Get-CimInstance Win32_Process -Filter "Name='factorio.exe'" | Where-Object { $_.CommandLine -like "*$(Split-Path -Leaf $work)*" } }
$until = (Get-Date).AddMinutes(30)
while (-not (Find-Game) -and (Get-Date) -lt $until) { Start-Sleep -Seconds 5 }
if (-not (Find-Game)) { throw "The game was not started within 30 minutes" }
$until = (Get-Date).AddMinutes(60)
$why = "time limit"
while ((Get-Date) -lt $until) {
  Start-Sleep -Seconds 5
  if (-not (Find-Game)) { $why = "the game was closed"; break }
  if (Test-Path -LiteralPath $log) {
    $map = Select-String -LiteralPath $log -Pattern '\[save\] seed (\d+)' | Select-Object -First 1
    if ($map -and $map.Matches[0].Groups[1].Value -ne "$Seed") { $why = "wrong map: seed " + $map.Matches[0].Groups[1].Value; break }
    if (Select-String -LiteralPath $log -Pattern 'non-recoverable|Error while running' -Quiet) { $why = "script error, see $log"; break }
  }
  if (Test-Path -LiteralPath $last) { Start-Sleep -Seconds 20; $why = "all saved"; break }
}
Find-Game | ForEach-Object { Stop-Process -Id $_.ProcessId -Confirm:$false }
New-Item -ItemType Directory -Force $Out | Out-Null
$made = @(Get-ChildItem -Path (Join-Path $data "saves\_autosave-min*.zip") -ErrorAction SilentlyContinue)
$made | Copy-Item -Destination $Out -Force
Write-Host "Stopped: $why. $($made.Count) of $($minutes.Count) saves in $Out"
if ($why -ne "all saved") { exit 1 }
