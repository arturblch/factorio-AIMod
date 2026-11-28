<#
.SYNOPSIS
  Plays a speedrun's replay headless and logs what the player did, tick by
  tick, into JSON lines (tools/replay-log.lua).

.DESCRIPTION
  A save with a replay plays it again with `factorio --run-replay`, without
  a window, in the game version it was recorded in (the 2.0.77 speedrun
  saves: switch Steam's Factorio to 2.0.77 first, and back to 2.1 for the
  mod and its tests). The replay runs the save's own scenario script, so the
  logger is added to it: the save is unpacked into %TEMP%\aimod-replay-log,
  its control.lua requires tools/replay-log.lua next to freeplay, and it is
  zipped again. The logger only reads the game (a local buffer, no
  storage), so the replay doesn't desync: Zaspar's 1:59 launches on tick
  426719 as in the save. The game runs with a config and mods folder of its
  own (base only); %APPDATA%\Factorio is never touched. Zaspar's 1:59 takes
  about 3.5 minutes, DerekMacIntyre's 3:28 about 5.5.

  powershell -ExecutionPolicy Bypass -File tools\replay-log.ps1 -Save "C:\...\DS 3_28.zip" -Out tools\chain\speedruns\derek-3-28-actions.jsonl

  The lines: {t: tick, k: kind, ...} - build, robot, pick (mined an
  entity), got (items mined by hand), craft (queued: recipe, count),
  uncraft, research, researched, put / take (ctrl-click into or out of an
  entity), launch; every 300 ticks `at` (position, craft queue, some items in
  hand, research and its progress); every minute `assemblers` (by recipe),
  the labs, `drills` (by resource) and `furnaces` (by recipe). Builds (build,
  robot) carry `o`, the resource under a drill, `r`, a crafting machine's
  recipe, and `g`, the entity of a ghost; `recipe` is a recipe set by hand
  (the machine's window closed) or pasted, or (`first`) a machine's first
  recipe the minute snapshot found (a furnace's from its first ore).
#>
param(
  [Parameter(Mandatory = $true)][string]$Save,
  [Parameter(Mandatory = $true)][string]$Out,
  [string]$Factorio = "C:\Program Files (x86)\Steam\steamapps\common\Factorio\bin\x64\factorio.exe",
  # a folder of its own for each replay, so that two can run at once
  [string]$WorkDir = (Join-Path $env:TEMP "aimod-replay-log")
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$work = $WorkDir
# (Remove-Item trips over the 8.3 name %TEMP% may have)
if ([System.IO.Directory]::Exists($work)) { [System.IO.Directory]::Delete($work, $true) }
$unpacked = Join-Path $work "save"
$mods = Join-Path $work "mods"
$data = Join-Path $work "data"
New-Item -ItemType Directory -Force $unpacked, $mods, $data | Out-Null

[System.IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path $Save).Path, $unpacked)
$root = Get-ChildItem -LiteralPath $unpacked -Directory | Select-Object -First 1
if (-not $root -or -not (Test-Path (Join-Path $root.FullName "replay.dat"))) { throw "no replay.dat in $Save" }
Copy-Item (Join-Path $PSScriptRoot "replay-log.lua") (Join-Path $root.FullName "replay-log.lua")
"require('__base__/script/freeplay/control.lua')`nrequire('event_handler').add_lib(require('replay-log'))" |
  Set-Content -Encoding Ascii (Join-Path $root.FullName "control.lua")

# zipped again with forward slashes in the entry names (PowerShell 5.1's own tools write backslashes)
$zip = Join-Path $work "replay.zip"
$fs = [System.IO.File]::Open($zip, 'Create')
$z = New-Object System.IO.Compression.ZipArchive($fs, 'Create')
$base = $root.FullName
Get-ChildItem -LiteralPath $base -Recurse -File | ForEach-Object {
  $rel = $root.Name + '/' + $_.FullName.Substring($base.Length + 1).Replace('\', '/')
  [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $_.FullName, $rel, 'Optimal') | Out-Null
}
$z.Dispose(); $fs.Dispose()

$cfg = Join-Path $work "config.ini"
@"
[path]
read-data=__PATH__executable__/../../data
write-data=$($data -replace '\\', '/')
"@ | Set-Content -Encoding Ascii $cfg
# only base (the expansion mods off, where the game has them)
$gameData = Join-Path (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $Factorio))) "data"
$modList = @(@{ name = "base"; enabled = $true })
Get-ChildItem -LiteralPath $gameData -Directory |
  Where-Object { $_.Name -ne "base" -and $_.Name -ne "core" -and (Test-Path (Join-Path $_.FullName "info.json")) } |
  ForEach-Object { $modList += @{ name = $_.Name; enabled = $false } }
ConvertTo-Json -Depth 3 @{ mods = $modList } | Set-Content -Encoding Ascii (Join-Path $mods "mod-list.json")

$log = Join-Path $work "factorio.log"
$args = @("--config", "`"$cfg`"", "--mod-directory", "`"$mods`"", "--run-replay", "`"$zip`"", "--disable-audio")
$p = Start-Process -FilePath $Factorio -ArgumentList $args -NoNewWindow -Wait -PassThru -RedirectStandardOutput $log
$lines = Join-Path (Join-Path $data "script-output") "replay-log.jsonl"
if (-not (Test-Path $lines)) {
  Get-Content $log | Select-String -Pattern "Error|error" | Select-Object -Last 20 | ForEach-Object { $_.Line }
  throw "no log written (exit $($p.ExitCode)); the game's log: $log"
}
New-Item -ItemType Directory -Force (Split-Path -Parent $Out) | Out-Null
Copy-Item $lines $Out -Force
$launch = Select-String -Path $Out -Pattern '"k":"launch"' | Select-Object -First 1
Write-Output ("replay log: " + (Resolve-Path $Out).Path + ", " + (Get-Content $Out | Measure-Object -Line).Lines + " lines" +
  $(if ($launch) { ", " + $launch.Line } else { ", no launch" }))
