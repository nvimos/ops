# Run all tool/interactive/cases/*.ps1 against a real ops.exe window.
# make test-interactive → this script. Not part of make test.
#
# Usage:
#   pwsh -File tool/interactive/run.ps1
#   pwsh -File tool/interactive/run.ps1 -Exe path\to\ops.exe -Case dirs-gi
#   pwsh -File tool/interactive/run.ps1 -CaseTimeoutSeconds 20

param(
  [string]$Exe = '',
  [string]$Case = '',
  # Per-case budget after the window is up (measured: dirs-gi ~10s, escape-alt-bracket ~3s).
  [int]$CaseTimeoutSeconds = 20,
  # Wait for ops.exe to show a window (startup only).
  [int]$StartupTimeoutSeconds = 45
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
if (-not $Exe) {
  $Exe = Join-Path $root 'build\windows\x64\runner\Debug\ops.exe'
}
if (-not (Test-Path -LiteralPath $Exe)) {
  throw "no $Exe — run make dev first, or pass -Exe"
}
$Exe = (Resolve-Path -LiteralPath $Exe).Path

. (Join-Path $PSScriptRoot 'harness.ps1')
$global:InteractiveCaseTimeoutSeconds = $CaseTimeoutSeconds

$casesDir = Join-Path $PSScriptRoot 'cases'
$caseFiles = @(Get-ChildItem -LiteralPath $casesDir -Filter '*.ps1' | Sort-Object Name)
if ($Case) {
  $caseFiles = @($caseFiles | Where-Object { $_.BaseName -eq $Case })
  if ($caseFiles.Count -eq 0) { throw "no case '$Case' in $casesDir" }
}

$work = Join-Path $env:TEMP ('nvimos-interactive-' + [guid]::NewGuid().ToString('n').Substring(0, 8))
$appData = Join-Path $work 'appdata'
$repo = Join-Path $work 'repo'
New-Item -ItemType Directory -Force -Path $appData, (Join-Path $repo 'alpha'), (Join-Path $repo 'beta') | Out-Null
Push-Location $repo
try {
  git -c core.fsmonitor=false init -q -b main
  git -c core.fsmonitor=false config user.name 'Interactive Test'
  git -c core.fsmonitor=false config user.email 'interactive@test.local'
  git -c core.fsmonitor=false config core.autocrlf false
  Set-Content -Path (Join-Path $repo 'README.md') -Value "interactive`n" -NoNewline
  git -c core.fsmonitor=false add README.md
  $env:GIT_AUTHOR_DATE = '2026-12-01T12:00:00 +0100'
  $env:GIT_COMMITTER_DATE = $env:GIT_AUTHOR_DATE
  git -c core.fsmonitor=false commit -q -m 'start'
  git -c core.fsmonitor=false branch -q other
} finally {
  Pop-Location
  Remove-Item Env:GIT_AUTHOR_DATE -ErrorAction SilentlyContinue
  Remove-Item Env:GIT_COMMITTER_DATE -ErrorAction SilentlyContinue
}

$prevAppData = $env:APPDATA
$env:APPDATA = $appData
$statusPath = Join-Path $work 'status.json'
$env:OPS_INTERACTIVE = '1'
$env:OPS_INTERACTIVE_STATUS = $statusPath
$global:InteractiveStatusPath = $statusPath
$env:OPS_INTERACTIVE_COMMAND = Join-Path $work 'command.json'
$global:InteractiveCommandPath = $env:OPS_INTERACTIVE_COMMAND
$global:InteractiveCommandId = 0
Remove-Item -LiteralPath $statusPath -ErrorAction SilentlyContinue

$failed = 0
$app = $null
try {
  $app = Start-Process -FilePath $Exe -ArgumentList @($repo) -WorkingDirectory (Split-Path -Parent $Exe) -PassThru
  $startupDeadline = (Get-Date).AddSeconds($StartupTimeoutSeconds)
  while ((Get-Date) -lt $startupDeadline) {
    Start-Sleep -Milliseconds 250
    $app.Refresh()
    if ($app.HasExited) { throw "ops.exe exited (code $($app.ExitCode)) before a window" }
    if ($app.MainWindowHandle -ne [IntPtr]::Zero) { break }
  }
  if ($app.MainWindowHandle -eq [IntPtr]::Zero) {
    throw "no window after ${StartupTimeoutSeconds}s"
  }

  $hwnd = Activate-App $app
  Wait-Idle 800

  foreach ($file in $caseFiles) {
    $name = $file.BaseName
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
      # Every case starts from the same place; the reset has its own wait, outside the case's budget.
      # A minimized window draws no frames and could never answer: bring it up first.
      Activate-App $app | Out-Null
      Invoke-InteractiveReset
      $global:InteractiveCaseDeadline = (Get-Date).AddSeconds($CaseTimeoutSeconds)
      $sw.Restart()
      Activate-App $app | Out-Null
      $hwnd = $app.MainWindowHandle
      $uiaRoot = Get-UiaRoot $hwnd
      Remove-Item Function:Run-Case -ErrorAction SilentlyContinue
      . $file.FullName
      Run-Case -App $app -Hwnd $hwnd -Root $uiaRoot
      Assert-CaseTimeLeft
      Write-CaseResult $name $true $sw.ElapsedMilliseconds
    } catch {
      $failed++
      Write-CaseResult $name $false $sw.ElapsedMilliseconds $_.Exception.Message
    } finally {
      $global:InteractiveCaseDeadline = $null
    }
  }
} finally {
  if ($null -ne $app -and -not $app.HasExited) {
    [void][OpsInteractive]::PostMessage($app.MainWindowHandle, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
    if (-not $app.WaitForExit(5000)) { $app.Kill() }
  }
  $env:APPDATA = $prevAppData
  try { Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue } catch {}
}

if ($failed -gt 0) {
  Write-Host ("{0} case(s) failed" -f $failed)
  exit 1
}
Write-Host 'all interactive cases passed'
exit 0
