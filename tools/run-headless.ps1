<#
.SYNOPSIS
  Runs AIMod's tests headlessly: the unit tests (-Unit) or a scenario with a
  real player (default).

.DESCRIPTION
  The Steam build of Factorio refuses to start its GUI outside of Steam, but
  headless modes work. The script copies the mod into a temp work folder
  (your %APPDATA%\Factorio saves, settings and mod list are never touched),
  appends a test entry point to the copy's control.lua and starts
  `factorio --test-scenario AIMod/AIPlay` (headless, with a player).

  -Unit: tests/unit_runner.lua runs tests/unit/*_test.lua on the first tick,
    with the bot switched off. Takes a few seconds; only failures and the
    summary are printed, the rest is in <WorkDir>\unit.log.
  default: tests/scenario_test.lua plays one scenario (tests/scenarios.lua),
    once per map seed: the bot follows its build order until the scenario's
    goal is reached (pass), its time limit is up or the bot stalls (fail). One
    line per seed: the result and the milestones, each with the minute it was
    reached or "-". The rest is in <WorkDir>\run-<seed>.log.

  Exit code is 0 when everything passed, 1 otherwise.

  Runs on Windows PowerShell 5.1 (Steam build, the default -Factorio) and on
  PowerShell 7 elsewhere, e.g. Linux with the headless server build from
  factorio.com (pass -Factorio or set FACTORIO); CI does the latter, see
  .github/workflows/tests.yml.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Unit
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Scenario electric-mining-drill -Seed 4
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\run-headless.ps1 -Scenario rocket -Seed 4 -Peaceful -SaveAt "60,125" -SaveOnly
.EXAMPLE
  pwsh tools/run-headless.ps1 -Factorio ~/factorio/bin/x64/factorio -Unit
#>
param(
  # run the unit tests instead of playing a scenario
  [switch]$Unit,
  # run tests/belt_run.lua: a belt line laid and carrying ore in a real game
  [switch]$Belt,
  # run tests/smelter_run.lua: the drill pair's merged belt feeding its furnace line in a real game
  [switch]$Smelter,
  # run tests/steel_run.lua: the steel smelter on free ground (with -Save: of that save's base), ore and coal put on
  # its heads, steel counted in its chest at the end
  [switch]$Steel,
  # run tests/science_run.lua: the red and green science blueprints and their way to the labs in a real game,
  # by the stages of the build order (prints a report; a few minutes of game time, seconds of wall time)
  [switch]$Science,
  # with -Science: only this phase of it (red, green, blue, purple)
  [string]$Phase,
  # the scenario of tests/scenarios.lua to play: its goal and time limit
  [string]$Scenario,
  # minutes of game time to play on after the scenario's goal is reached, to
  # see the stages that follow it being built
  [int]$After,
  # the speedrun plan whose build order (blueprints/orders.lua) the bot follows
  [string]$Plan,
  # comma separated, one run per seed (start with one: to see that the
  # scenario doesn't hang); same seed = same map, so runs are comparable (a
  # string because `powershell -File` can't pass arrays)
  [string]$Seed = "1234567",
  # the game's bin/x64/factorio(.exe); default: $env:FACTORIO, else the Steam
  # install on Windows
  [string]$Factorio = $env:FACTORIO,
  [string]$WorkDir = (Join-Path ([System.IO.Path]::GetTempPath()) "aimod-headless"),
  # peaceful mode: biters attack only when attacked (long runs draw attacks
  # with their pollution after ~15 minutes)
  [switch]$Peaceful,
  # the way the lines of the base run: S (the library's own, default), W, N or E; every blueprint is turned
  # that way (util/orientation.lua), and -Mirror flips every blueprint left-right as well
  [string]$Orient,
  [switch]$Mirror,
  # comma separated rules (controllers/rules.lua) to leave out of the run
  [string]$Off,
  # record the run as tests/recorder.lua has it, to record-<seed>.jsonl in the work folder
  [switch]$Record,
  # carry on from a saved scenario run (.zip) instead of playing from the start, for -Minutes of game time.
  # Scenario, seed, plan and the rules left out are those of the save: the switches for them do nothing.
  [string]$Save,
  [int]$Minutes = 10,
  # save the run at these minutes of game time, comma separated: the scenario is then played on a local server, by a
  # character with no player (tests/saver.lua), as a test run can't save. To carry on from one: -Save. With -Save too
  # (a save of -SaveAt itself): played on from it, to the last of these minutes; -Minutes does nothing then
  [string]$SaveAt,
  # with -SaveAt: end after the last save instead of at the scenario's goal
  [switch]$SaveOnly,
  # with -SaveAt: where the saves go (seed-<seed>-min<minute>.zip, and made.txt: from what code)
  [string]$SaveTo
)
$ErrorActionPreference = "Stop"
$saveMinutes = @($SaveAt -split ',' | Where-Object { $_.Trim() } | ForEach-Object { [int]$_.Trim() } | Sort-Object)
if ($saveMinutes.Count -gt 0 -and ($Unit -or $Belt -or $Smelter -or $Steel -or $Science)) { throw "-SaveAt goes with a scenario" }
$repo = Split-Path -Parent $PSScriptRoot
$onWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
if (-not $Factorio) {
  if (-not $onWindows) { throw "Pass -Factorio <path to bin/x64/factorio> or set FACTORIO" }
  $Factorio = "C:\Program Files (x86)\Steam\steamapps\common\Factorio\bin\x64\factorio.exe"
}
if (-not (Test-Path -LiteralPath $Factorio -PathType Leaf)) { throw "Factorio executable not found: $Factorio" }
$Factorio = (Resolve-Path -LiteralPath $Factorio).Path
# config.ini below points read-data at bin/x64/../../data, as in every build
$gameData = Join-Path (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $Factorio))) "data"

# --- fresh work folder (plain copies only, so deleting it is safe) ----------
if (Test-Path $WorkDir) {
  $links = Get-ChildItem $WorkDir -Recurse -Force -Attributes ReparsePoint -ErrorAction SilentlyContinue
  if ($links) { throw "$WorkDir contains junctions/symlinks, refusing to delete it: $($links[0].FullName)" }
  # .NET instead of Remove-Item: PowerShell 5.1 chokes on 8.3 short paths
  # such as C:\Users\ANNAPC~1 that %TEMP% often contains
  [System.IO.Directory]::Delete($WorkDir, $true)
}
$mods = Join-Path $WorkDir "mods"
$data = Join-Path $WorkDir "data"
$modCopy = Join-Path $mods "AIMod"
if ($Save -and $saveMinutes.Count -gt 0) { $SaveOnly = $true; $Save = (Resolve-Path -LiteralPath $Save).Path }
New-Item -ItemType Directory -Force $modCopy, $data | Out-Null

# top-level entries that aren't part of the mod (.claude holds other worktrees)
$notMod = @(".git", ".github", ".claude", ".vscode", "tools")
Get-ChildItem -LiteralPath $repo -Force |
  Where-Object { $notMod -notcontains $_.Name -and $_.Extension -ne ".zip" } |
  ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $modCopy -Recurse -Force }
$entryPoint = if ($Unit) { "tests/unit_runner" } elseif ($Belt) { "tests/belt_run" } elseif ($Smelter) { "tests/smelter_run" } elseif ($Steel) { "tests/steel_run" } elseif ($Science) { "tests/science_run" } else { "tests/scenario_test" }
$flags = @()
if ($Scenario) { $flags += "scenario:$Scenario" }
if ($Plan) { $flags += "plan:$Plan" }
if ($After) { $flags += "after:$After" }
if ($Peaceful) { $flags += "peaceful" }
if ($Orient) { $flags += "orient:$Orient" }
if ($Mirror) { $flags += "mirror" }
if ($Record) { $flags += "record" }
if ($Off) { $flags += "off:" + (($Off -split ',' | ForEach-Object { $_.Trim() }) -join '+') }
$only = if ($Phase) { "AIMOD_SCIENCE_PHASE = '$Phase'`r`n" } else { "" }
if ($saveMinutes.Count -gt 0) {
  # (a server takes no --test-arg)
  $only += "AIMOD_TEST_ARG = '$($flags -join ",")'`r`nAIMOD_SAVE_AT = {$($saveMinutes -join ", ")}`r`nAIMOD_SAVE_ONLY = $(([string][bool]$SaveOnly).ToLower())`r`n"
  if (-not $SaveTo) { $SaveTo = Join-Path $repo (".claude\saves\" + (Get-Date -Format "yyyy-MM-dd-HHmm")) }
  # (the game does not make the folder of its saves itself)
  New-Item -ItemType Directory -Force $SaveTo, (Join-Path $data "saves") | Out-Null
  @{ name = "aimod"; description = ""; visibility = @{ public = $false; lan = $false }; require_user_verification = $false
    max_players = 1; auto_pause = $false; autosave_interval = 0; non_blocking_saving = $false } |
    ConvertTo-Json | Set-Content -Encoding Ascii (Join-Path $WorkDir "server-settings.json")
  $made = @("made $(Get-Date -Format s) with: $($flags -join ' '), seeds $Seed$(if ($Save) { ", from $Save" })", "commit $(git -C $repo rev-parse --short HEAD), changed since:")
  $made + @(git -C $repo status --short) | Out-File (Join-Path $SaveTo "made.txt") -Encoding utf8
}
Add-Content -Path (Join-Path $modCopy "control.lua") -Value "`r`n${only}require '$entryPoint'" -Encoding Ascii

$cfg = Join-Path $WorkDir "config.ini"
@"
[path]
read-data=__PATH__executable__/../../data
write-data=$($data -replace '\\', '/')
"@ | Set-Content -Encoding Ascii $cfg
# Only base and AIMod. The headless server build also ships the expansion mods
# (space-age, quality, ...) and would enable them unless they are listed as off.
$modList = @(@{ name = "base"; enabled = $true }, @{ name = "AIMod"; enabled = $true })
Get-ChildItem -LiteralPath $gameData -Directory |
  Where-Object { $_.Name -ne "base" -and $_.Name -ne "core" -and (Test-Path (Join-Path $_.FullName "info.json")) } |
  ForEach-Object { $modList += @{ name = $_.Name; enabled = $false } }
ConvertTo-Json -Depth 3 @{ mods = $modList } | Set-Content -Encoding Ascii (Join-Path $mods "mod-list.json")

$testPrefix = '^\s*[\d.]+ Script @__AIMod__/tests/(scenario_test|belt_run|mall_run|smelter_run|science_run|steel_run)\.lua:\d+: \[test\] '
$errorPattern = '^\s*[\d.]+ Error|non-recoverable|Error while running'
$botLogPath = Join-Path (Join-Path $data "script-output") "output.log"
$recordPath = Join-Path (Join-Path $data "script-output") "aimod-record.jsonl"
$failed = 0

# On GitHub Actions: failures become annotations, results go to the job summary.
$inActions = $env:GITHUB_ACTIONS -eq "true"
function Write-Annotation([string]$title, [string]$message) {
  if (-not $inActions) { return }
  $t = $title -replace '%', '%25' -replace ',', '%2C' -replace ':', '%3A'
  $m = $message -replace '%', '%25' -replace "`r", '%0D' -replace "`n", '%0A'
  Write-Host "::error title=${t}::$m"
}
function Write-JobSummary([string[]]$lines) {
  if ($env:GITHUB_STEP_SUMMARY) { Add-Content -Path $env:GITHUB_STEP_SUMMARY -Value $lines -Encoding UTF8 }
}

# --- unit tests ----------------------------------------------------------------
if ($Unit) {
  $runLog = Join-Path $WorkDir "unit.log"
  $all = @("--config", "`"$cfg`"", "--mod-directory", "`"$mods`"",
    "--test-scenario", "AIMod/AIPlay", "--test-ticks", "600")
  $p = Start-Process -FilePath $Factorio -ArgumentList $all -NoNewWindow -Wait -PassThru -RedirectStandardOutput $runLog
  $lines = @(Get-Content $runLog -Encoding UTF8)

  # "[unit] ..." lines; a failure's traceback follows on lines without a timestamp
  $unitPrefix = '^\s*[\d.]+ Script @__AIMod__/[^:]+:\d+: \[unit\] '
  $results = New-Object System.Collections.Generic.List[string]
  $inEntry = $false
  foreach ($line in $lines) {
    if ($line -match $unitPrefix) { $results.Add(($line -replace $unitPrefix, '')); $inEntry = $true }
    elseif ($inEntry -and $line -notmatch '^\s*[\d.]+ ') { $results[$results.Count - 1] += "`n" + $line }
    else { $inEntry = $false }
  }
  foreach ($entry in $results) {
    if ($entry -match '^FAIL') { Write-Host $entry -ForegroundColor Red }
  }

  $summary = $results | Where-Object { $_ -match '^SUMMARY' } | Select-Object -First 1
  $errors = @($lines | Where-Object { $_ -match $errorPattern })
  if ($p.ExitCode -ne 0 -or $errors.Count -gt 0 -or -not $summary) {
    if ($summary) { Write-Host $summary -ForegroundColor Red }
    else {
      Write-Host "Unit tests did not run to the end (exit $($p.ExitCode))" -ForegroundColor Red
      if ($errors.Count -gt 0) { $errors | Select-Object -First 10 } else { $lines | Select-Object -Last 20 }
    }
    foreach ($entry in $results) { if ($entry -match '^FAIL') { Write-Annotation "unit test" $entry } }
    if (-not $summary) { Write-Annotation "unit tests" "did not run to the end (exit $($p.ExitCode))" }
    Write-JobSummary @("### Unit tests", "", "FAILED: $(if ($summary) { $summary } else { "did not run to the end" })", "")
    exit 1
  }
  Write-Host $summary -ForegroundColor Green
  Write-JobSummary @("### Unit tests", "", $summary, "")
  exit 0
}

$runs = New-Object System.Collections.Generic.List[object]
$runList = if ($Save -and $saveMinutes.Count -eq 0) { @("save") } else { @($Seed -split ',' | ForEach-Object { [uint32]$_.Trim() }) }
foreach ($s in $runList) {
  $runLog = Join-Path $WorkDir "run-$s.log"
  if (Test-Path $botLogPath) { [System.IO.File]::Delete($botLogPath) } # see the 8.3 note above
  if ([System.IO.File]::Exists($recordPath)) { [System.IO.File]::Delete($recordPath) }

  # The scenario ends the run itself, at its time limit at the latest; the
  # game's tick limit is only a backstop (a day of game time).
  $all = @("--config", "`"$cfg`"", "--mod-directory", "`"$mods`"",
    "--test-scenario", "AIMod/AIPlay", "--test-ticks", "5184000", "--map-gen-seed", "$s")
  $all += @("--test-arg", ($flags -join ","))
  if ($Save) {
    $all = @("--config", "`"$cfg`"", "--mod-directory", "`"$mods`"",
      "--test-save", "`"$((Resolve-Path -LiteralPath $Save).Path)`"", "--test-ticks", "$($Minutes * 3600)")
    # play on past the milestone of the save's scenario, which would otherwise end the run
    $saveFlags = @($flags | Where-Object { $_ -match '^(after:|record$)' })
    if ($saveFlags.Count -gt 0) { $all += @("--test-arg", ($saveFlags -join ",")) }
  }
  if ($saveMinutes.Count -gt 0) {
    $ended = Join-Path (Join-Path $data "script-output") "ended.txt"
    if ([System.IO.File]::Exists($ended)) { [System.IO.File]::Delete($ended) }
    $from = @("--start-server-load-scenario", "AIMod/AIPlay", "--map-gen-seed", "$s")
    if ($Save) {
      # (a copy: the server may write to the file it was started from)
      $copy = Join-Path (Join-Path $data "saves") "from.zip"
      [System.IO.File]::Copy($Save, $copy, $true)
      $from = @("--start-server", "`"$copy`"")
    }
    $all = @("--config", "`"$cfg`"", "--mod-directory", "`"$mods`"") + $from + @("--server-settings", "`"$(Join-Path $WorkDir "server-settings.json")`"",
      "--bind", "127.0.0.1", "--port", "$(Get-Random -Minimum 40000 -Maximum 60000)")
    $server = Start-Process -FilePath $Factorio -ArgumentList $all -NoNewWindow -PassThru -RedirectStandardOutput $runLog
    $null = $server.Handle # (or its exit code is lost)
    # the run pauses the game at its end and writes this file; an error in a script ends the server by itself
    while (-not $server.HasExited -and -not [System.IO.File]::Exists($ended)) { Start-Sleep -Milliseconds 500 }
    Start-Sleep -Seconds 1
    if (-not $server.HasExited) { $server.Kill(); $server.WaitForExit() }
    $passed = [System.IO.File]::Exists($ended) -and [System.IO.File]::ReadAllText($ended) -eq "passed"
    $p = [pscustomobject]@{ ExitCode = [int](-not $passed) }
    foreach ($minute in $saveMinutes) {
      $file = Join-Path (Join-Path $data "saves") "min$minute.zip"
      if (-not [System.IO.File]::Exists($file)) { Write-Host "  no save at minute $minute" -ForegroundColor Yellow; continue }
      $to = Join-Path $SaveTo "seed-$s-min$minute.zip"
      [System.IO.File]::Copy($file, $to, $true)
      [System.IO.File]::Delete($file) # (the next seed's go by the same names)
      Write-Host "  saved $to"
    }
  } else {
    $p = Start-Process -FilePath $Factorio -ArgumentList $all -NoNewWindow -Wait -PassThru -RedirectStandardOutput $runLog
  }
  if ($Record -and [System.IO.File]::Exists($recordPath)) { [System.IO.File]::Copy($recordPath, (Join-Path $WorkDir "record-$s.jsonl"), $true) }
  $lines = @(Get-Content $runLog -Encoding UTF8)
  $test = @($lines | Where-Object { $_ -match $testPrefix } | ForEach-Object { $_ -replace $testPrefix, '' })
  $errors = @($lines | Where-Object { $_ -match $errorPattern })
  $completed = $test | Where-Object { $_ -match '^COMPLETED' } | Select-Object -First 1
  # the milestones at the end of the run
  $milestones = $test | Where-Object { $_ -match '^milestones: ' } | Select-Object -Last 1
  # a run from a save is cut off after its minutes: no end of the scenario, the last snapshot tells where it got
  if ($Save -and -not $completed -and $p.ExitCode -eq 0 -and $errors.Count -eq 0) {
    $completed = if ($saveMinutes.Count -gt 0) { "ran to minute $($saveMinutes[-1]) from $(Split-Path -Leaf $Save)" } else { "ran $Minutes minutes from $(Split-Path -Leaf $Save)" }
    $milestones = $test | Where-Object { $_ -match '^\s*milestones: ' } | Select-Object -Last 1
    if ($milestones) { $milestones = $milestones.Trim() }
  }
  # what held each milestone (tests/held.lua)
  $held = @($test | Where-Object { $_ -match '^held ' } | ForEach-Object { "  $_" })
  # -Science: the whole report of tests/science_run.lua
  if ($Science -or $Steel) { $held = @($test | Where-Object { $_ -notmatch '^COMPLETED' } | ForEach-Object { "  $_" }) }
  # the line that ended a failed run
  $explained = @($test | Where-Object { $_ -match 'STORAGE PROBLEM|^SCIENCE FAIL|^GAVE UP|^DIED|^NO SCENARIO|^NO PLAN|^STALLED|^TIME LIMIT|^NO RULE' })

  if ($p.ExitCode -ne 0 -or $errors.Count -gt 0 -or -not $completed) {
    $failed++
    $why = @($explained + $errors + "exit code $($p.ExitCode)")[0]
    Write-Host "seed ${s}: FAILED: $why" -ForegroundColor Red
    if ($milestones) { Write-Host "  $milestones" }
    $held | ForEach-Object { Write-Host $_ }
    if ($errors.Count -gt 0) { $errors | Select-Object -First 10 }
    elseif ($explained.Count -eq 0) { $lines | Select-Object -Last 15 }
    $runs.Add([pscustomobject]@{ Seed = $s; Result = "FAILED: $why"; Milestones = $milestones })
  } else {
    Write-Host ((@("seed ${s}: OK, $completed", $milestones) | Where-Object { $_ }) -join "; ") -ForegroundColor Green
    $held | ForEach-Object { Write-Host $_ }
    $runs.Add([pscustomobject]@{ Seed = $s; Result = "OK"; Milestones = $milestones })
  }
}

$mode = "scenario " + $(if ($Scenario) { $Scenario } else { "(default)" })
if ($Plan) { $mode += " -Plan $Plan" }
if ($After) { $mode += " -After $After" }
if ($Peaceful) { $mode += " -Peaceful" }
if ($Orient) { $mode += " -Orient $Orient" }
if ($Mirror) { $mode += " -Mirror" }
if ($Off) { $mode += " -Off $Off" }
$ok = @($runs | Where-Object { $_.Result -eq "OK" })
$tally = "$($ok.Count) of $($runs.Count) seeds passed"
if ($runs.Count -gt 1) { Write-Host $tally -ForegroundColor $(if ($failed -gt 0) { "Red" } else { "Green" }) }
foreach ($r in $runs) { if ($r.Result -ne "OK") { Write-Annotation "$mode seed $($r.Seed)" $r.Result } }
Write-JobSummary (@("### $mode", "", $tally, "", "| seed | result | milestones |", "|---:|---|---|") +
  @($runs | ForEach-Object { "| $($_.Seed) | $($_.Result -replace '\|', '/') | $($_.Milestones) |" }) + "")

if ($failed -gt 0) { exit 1 }
