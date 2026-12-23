<#
.SYNOPSIS
  Runs docs/rocket-loop.md round after round, each in a new Claude session with an empty context.

.DESCRIPTION
  Stops after -Rounds rounds, when a round fails, or when a round leaves a question in .claude\rocket-stop
  (answer it in docs/rocket-state.md, delete the file, start again). Only on the branch rocket-loop.
  Shell commands run without asking (--allowedTools): commit everything first.
  The answer of each round is kept in .claude\runs\rocket-loop\.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\rocket-loop.ps1 -Rounds 1
#>
param([int]$Rounds = 10)

Set-Location (Join-Path $PSScriptRoot "..")
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8   # (the rounds' reports are in Russian)
$stop = ".claude\rocket-stop"
$branch = git branch --show-current
if ($branch -ne "rocket-loop") { Write-Host "On branch '$branch', not rocket-loop: nothing started."; exit 1 }
if (Test-Path $stop) { Write-Host "A question is waiting in ${stop}:"; Get-Content $stop -Encoding UTF8; exit 1 }

$logs = ".claude\runs\rocket-loop"
New-Item -ItemType Directory -Force $logs | Out-Null
$prompt = "Read docs/rocket-loop.md and do one iteration. Unlike what it says, wait for the game within this session " +
  "and go on to the judge: the session ends with your answer. If you have to stop and ask, write the question to " +
  ".claude/rocket-stop."

for ($i = 1; $i -le $Rounds; $i++) {
  $log = Join-Path $logs ("{0}.txt" -f (Get-Date -Format "yyyy-MM-dd-HHmmss"))
  Write-Host "Round $i of $Rounds, $(Get-Date -Format 'HH:mm'): $log"
  claude -p $prompt --permission-mode acceptEdits --allowedTools "Bash" "PowerShell" "Agent" | Tee-Object -FilePath $log
  if ($LASTEXITCODE -ne 0) { Write-Host "The round failed (exit code $LASTEXITCODE)."; exit 1 }
  if (Test-Path $stop) { Write-Host "Stopped with a question:"; Get-Content $stop -Encoding UTF8; exit 0 }
}
