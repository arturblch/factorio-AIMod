<#
.SYNOPSIS
  A picture of the base at one minute, as data: plays on from a save to that minute and dumps the base with its flows.

.DESCRIPTION
  For the loop's comparison of a change (docs/rocket-loop.md, "The snapshot"): the same minute with the change and without it.
  Plays on from -Save (one made by run-headless.ps1 -SaveAt) to minute -At with the code of the folder, or of -Commit (a copy of
  it in %TEMP%; the folder is not touched), then dump-layout.ps1 -Flow 18000. About 1 min of wall time per 20 game minutes.
  Writes to -Out: <Name>.zip (the save), <Name>.jsonl, <Name>-bot.log, <Name>.txt (the record, the bot's log, the output), and
  .claude\runs\layouts\<Name>.json for read-base.js --base <Name>.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\snapshot.ps1 -Save .claude\saves\2026-12-24-seed4\seed-4-min150.zip -At 165 -Name seed4-before-min165 -Commit 673509e -Out .claude\runs\<round>
#>
param(
  [Parameter(Mandatory = $true)][string]$Save,
  [Parameter(Mandatory = $true)][int]$At,
  [Parameter(Mandatory = $true)][string]$Name,
  [Parameter(Mandatory = $true)][string]$Out,
  [string]$Commit
)
$ErrorActionPreference = "Stop"
$repo = Split-Path -Parent $PSScriptRoot
$Save = (Resolve-Path -LiteralPath $Save).Path
New-Item -ItemType Directory -Force $Out | Out-Null
$Out = (Resolve-Path -LiteralPath $Out).Path
$temp = [System.IO.Path]::GetTempPath()
$work = Join-Path $temp "aimod-snapshot-$Name"
$code = $repo
if ($Commit) {
  $code = Join-Path $temp ("aimod-code-" + $Name + "-" + (Get-Date -Format "yyyyMMddHHmmss"))
  New-Item -ItemType Directory $code | Out-Null
  git -C $repo archive --format=zip -o "$code.zip" $Commit
  if ($LASTEXITCODE -ne 0) { throw "no commit $Commit" }
  Expand-Archive -LiteralPath "$code.zip" -DestinationPath $code
  # (an older commit's runner can't save a run from a save)
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot "run-headless.ps1") -Destination (Join-Path $code "tools") -Force
}
$saves = Join-Path $temp "aimod-snapshot-$Name-save"
# (a save left by an earlier call of this name would pass for this one's)
Get-ChildItem -Path $saves -Filter "*-min$At.zip" -ErrorAction SilentlyContinue | ForEach-Object { [System.IO.File]::Delete($_.FullName) }
# (5.1 takes a word on a program's stderr for an error of ours once it is redirected: git's, that the copy is no repository)
$ErrorActionPreference = "Continue"
& powershell -ExecutionPolicy Bypass -File (Join-Path $code "tools\run-headless.ps1") -Record -Save $Save -SaveAt $At -SaveTo $saves -WorkDir $work *>&1 |
  Out-File (Join-Path $Out "$Name.txt") -Encoding utf8
$ErrorActionPreference = "Stop"
foreach ($pair in @(@((Join-Path $work "data\script-output\aimod-record.jsonl"), "$Name.jsonl"), @((Join-Path $work "data\script-output\output.log"), "$Name-bot.log"))) {
  if (Test-Path -LiteralPath $pair[0]) { Copy-Item -LiteralPath $pair[0] -Destination (Join-Path $Out $pair[1]) -Force }
}
$made = @(Get-ChildItem -Path $saves -Filter "*-min$At.zip" -ErrorAction SilentlyContinue)[0]
if (-not $made) { throw "the run ended before minute ${At}: $Name.txt says why; take the last minute before its end" }
Copy-Item -LiteralPath $made.FullName -Destination (Join-Path $Out "$Name.zip") -Force
& powershell -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "dump-layout.ps1") -Save $made.FullName -Out (Join-Path $repo ".claude\runs\layouts\$Name.json") -Flow 18000 | Select-Object -Last 1
