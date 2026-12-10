# Run tool/interactive/cases/*.ps1 against a real ops.exe window.
# make test-interactive → this script. Not part of make test.
#
# Plain cases share one window over one throwaway repository. A verify case (cases/verify-*.ps1)
# gets its own window, repository and APPDATA, and a line in results/verify/<tag>/report-<n>.md
# (tracked by git) and results/verify/<tag>/result-<commit>-<n>.json; <n> is the run's number,
# <tag> the branch (or -Tag, $env:VERIFY_TAG), so two branches never write the same file.
#
# Usage:
#   pwsh -File tool/interactive/run.ps1
#   pwsh -File tool/interactive/run.ps1 -Case dirs-gi
#   pwsh -File tool/interactive/run.ps1 -Case verify-*
#   pwsh -File tool/interactive/run.ps1 -Exe path\to\ops.exe -CaseTimeoutSeconds 90

param(
  [string]$Exe = '',
  # A case name, or a wildcard.
  [string]$Case = '',
  # Per-case budget after the window is up (measured: dirs-gi ~10s, escape-alt-bracket ~3s).
  # A verify case that declares more gets what it declares.
  [int]$CaseTimeoutSeconds = 20,
  # Wait for ops.exe to show a window (startup only).
  [int]$StartupTimeoutSeconds = 45,
  # Another run holds the keyboard: wait this long for it (run_lock.ps1), then give up.
  [int]$LockWaitSeconds = 600,
  # The results folder under results/verify/: default $env:VERIFY_TAG, else the branch.
  [string]$Tag = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$ownBuild = -not $Exe
if ($ownBuild) {
  $Exe = Join-Path $root 'build\windows\x64\runner\Debug\ops.exe'
}
if (-not (Test-Path -LiteralPath $Exe)) {
  Write-Host "no $Exe - run make dev first, or pass exe="
  exit 2
}
$Exe = (Resolve-Path -LiteralPath $Exe).Path

. (Join-Path $PSScriptRoot 'harness.ps1')
. (Join-Path $PSScriptRoot 'verify.ps1')
. (Join-Path $PSScriptRoot 'run_lock.ps1')

# This checkout's build must be as new as its sources; a build named with -Exe is only reported.
$stale = Get-StaleReason $root $Exe
if ($stale -and $ownBuild) {
  Write-Host "stale build: $stale"
  Write-Host "run make dev first (to run this build anyway: make test-interactive exe=$Exe)"
  exit 2
}
Get-AutoHotkey | Out-Null

# Two runs would fight over the keyboard and the foreground window: one at a time.
if (-not (Enter-RunLock $root $LockWaitSeconds)) {
  Write-Host "the desktop stayed with $(Read-RunHolder) for $LockWaitSeconds s: not run"
  exit 2
}

$casesDir = Join-Path $PSScriptRoot 'cases'
$caseFiles = @(Get-ChildItem -LiteralPath $casesDir -Filter '*.ps1' | Sort-Object Name)
if ($Case) {
  $caseFiles = @($caseFiles | Where-Object { $_.BaseName -like $Case })
  if ($caseFiles.Count -eq 0) { throw "no case '$Case' in $casesDir" }
}
$plainCases = @($caseFiles | Where-Object { $_.BaseName -notlike 'verify-*' })
$verifyCases = @($caseFiles | Where-Object { $_.BaseName -like 'verify-*' })

# Column widths of the result lines: the longest case name, task and proposal of this run. Task and
# proposal are read from the files' CaseInfo text, before any case is loaded.
function Get-CaseField([System.IO.FileInfo]$file, [string]$key) {
  $m = Select-String -LiteralPath $file.FullName -Pattern "^\s*$key\s*=\s*'([^']*)'" | Select-Object -First 1
  if ($m) { return $m.Matches[0].Groups[1].Value } else { return '-' }
}
function Get-MaxLength([string[]]$values) { return (@($values + '-') | Measure-Object -Property Length -Maximum).Maximum }
$global:CaseWidths = @{
  name     = Get-MaxLength @($caseFiles | ForEach-Object { $_.BaseName })
  task     = Get-MaxLength @($caseFiles | ForEach-Object { Get-CaseField $_ 'task' })
  proposal = Get-MaxLength @($caseFiles | ForEach-Object { Get-CaseField $_ 'proposal' })
}

$work = Join-Path $env:TEMP ('nvimos-interactive-' + [guid]::NewGuid().ToString('n').Substring(0, 8))
New-Item -ItemType Directory -Force -Path $work | Out-Null

# The app and the fixtures see none of the user's settings: APPDATA per window, git's global
# configuration an own file, and no variable that points git or the app somewhere else.
$changedEnv = 'APPDATA', 'OPS_INTERACTIVE', 'OPS_INTERACTIVE_STATUS', 'OPS_INTERACTIVE_COMMAND',
'GIT_CONFIG_GLOBAL', 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'NVIMOS_ADDR'
$savedEnv = @{}
foreach ($name in $changedEnv) { $savedEnv[$name] = [Environment]::GetEnvironmentVariable($name) }

# Sets or removes a variable. Not [Environment]::SetEnvironmentVariable($name, $null): PowerShell
# passes that $null as '', and pwsh 7.6 keeps an empty variable, so GIT_DIR='' made every git
# command fail ("The empty string is not a valid path").
function Set-EnvValue([string]$name, $value) {
  if ($null -eq $value) { Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue }
  else { Set-Item -LiteralPath "Env:$name" -Value $value }
}

function Set-RunEnvironment {
  foreach ($name in 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'NVIMOS_ADDR') { Set-EnvValue $name $null }
  $gitConfig = Join-Path $work 'gitconfig'
  Set-Content -LiteralPath $gitConfig -Value "[core]`n`tfsmonitor = false`n`tautocrlf = false"
  $env:GIT_CONFIG_GLOBAL = $gitConfig
  $env:OPS_INTERACTIVE = '1'
}

# Start the app on $repo with its own APPDATA, status and command files under $dir.
function Start-CaseApp([string]$dir, [string]$repo) {
  $appData = Join-Path $dir 'appdata'
  New-Item -ItemType Directory -Force -Path $appData | Out-Null
  $env:APPDATA = $appData
  $env:OPS_INTERACTIVE_STATUS = Join-Path $dir 'status.json'
  $env:OPS_INTERACTIVE_COMMAND = Join-Path $dir 'command.json'
  $global:InteractiveStatusPath = $env:OPS_INTERACTIVE_STATUS
  $global:InteractiveCommandPath = $env:OPS_INTERACTIVE_COMMAND
  $global:InteractiveCommandId = 0
  $app = Start-Process -FilePath $Exe -ArgumentList @($repo) -WorkingDirectory (Split-Path -Parent $Exe) -PassThru
  $deadline = (Get-Date).AddSeconds($StartupTimeoutSeconds)
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 250
    $app.Refresh()
    if ($app.HasExited) { throw "ops.exe exited (code $($app.ExitCode)) before a window" }
    if ($app.MainWindowHandle -ne [IntPtr]::Zero) { break }
  }
  if ($app.MainWindowHandle -eq [IntPtr]::Zero) {
    Stop-CaseApp $app
    throw "no window after ${StartupTimeoutSeconds}s"
  }
  Set-CaseWindowCorner $app
  return $app
}

function Stop-CaseApp($app) {
  if ($null -eq $app -or $app.HasExited) { return }
  [void][OpsInteractive]::PostMessage($app.MainWindowHandle, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
  if (-not $app.WaitForExit(5000)) {
    $app.Kill($true)
    [void]$app.WaitForExit(5000)
  }
}

# Returns the number of cases that failed.
function Invoke-PlainCases([object[]]$files) {
  $dir = Join-Path $work 'plain'
  $repo = Join-Path $dir 'repo'
  $failures = 0
  $app = $null
  try {
    New-FixtureRepo $repo
    New-Item -ItemType Directory -Force -Path (Join-Path $repo 'alpha'), (Join-Path $repo 'beta') | Out-Null
    Set-FixtureFile $repo 'README.md' 'interactive'
    Invoke-Git $repo add README.md | Out-Null
    Invoke-Git $repo commit -q -m 'start' | Out-Null
    Invoke-Git $repo branch -q other | Out-Null
    $app = Start-CaseApp $dir $repo
    Activate-App $app | Out-Null
    Wait-Idle 800

    foreach ($file in $files) {
      $name = $file.BaseName
      $sw = [Diagnostics.Stopwatch]::StartNew()
      try {
        # Every case starts from the same place; the reset has its own wait, outside the case's budget.
        # A minimized window draws no frames and could never answer: bring it up first.
        Activate-App $app | Out-Null
        Invoke-InteractiveReset
        $global:InteractiveCaseTimeoutSeconds = $CaseTimeoutSeconds
        $global:InteractiveCaseDeadline = (Get-Date).AddSeconds($CaseTimeoutSeconds)
        $sw.Restart()
        Activate-App $app | Out-Null
        $hwnd = $app.MainWindowHandle
        $uiaRoot = Get-UiaRoot $hwnd
        Remove-Item Function:Run-Case -ErrorAction SilentlyContinue
        . $file.FullName
        Run-Case -App $app -Hwnd $hwnd -Root $uiaRoot | Out-Host
        Assert-CaseTimeLeft
        Write-CaseResult $name $true $sw.ElapsedMilliseconds
      } catch {
        $failures++
        Write-CaseResult $name $false $sw.ElapsedMilliseconds ($_.Exception.Message + (Get-UnlockedRunNote))
      } finally {
        $global:InteractiveCaseDeadline = $null
      }
    }
  } catch {
    # No window for them: every plain case counts, and the verify cases still run.
    $failures = $files.Count
    $why = $_.Exception.Message + (Get-UnlockedRunNote)
    foreach ($file in $files) { Write-CaseResult $file.BaseName $false -1 $why }
  } finally {
    try { Stop-CaseApp $app } catch { Write-Host "  closing the app: $($_.Exception.Message)" }
  }
  return $failures
}

function Invoke-VerifyCase([System.IO.FileInfo]$file) {
  $name = $file.BaseName
  $CaseInfo = $null
  $app = $null
  $problem = ''
  $sw = [Diagnostics.Stopwatch]::StartNew()
  Reset-Checks
  $global:VerifyShots.Clear()
  $global:VerifyShotPrefix = $name
  try {
    Remove-Item Function:Run-Case, Function:Setup-Case -ErrorAction SilentlyContinue
    . $file.FullName
    $dir = Join-Path $work $name
    $repo = Join-Path $dir 'repo'
    Setup-Case -Repo $repo | Out-Host
    $app = Start-CaseApp $dir $repo
    Activate-App $app | Out-Null
    # An older build answers the reset too, but without the fields: say that, not "timed out".
    Invoke-InteractiveReset 30000
    $probe = (Read-InteractiveStatus).probe
    if ($probe -ne $global:InteractiveProbeVersion) {
      throw "this ops.exe writes status version '$probe', the harness needs $($global:InteractiveProbeVersion): run make dev"
    }
    $budget = [Math]::Max($CaseTimeoutSeconds, [int]$CaseInfo.timeout)
    $global:InteractiveCaseTimeoutSeconds = $budget
    $global:InteractiveCaseDeadline = (Get-Date).AddSeconds($budget)
    $sw.Restart()
    Activate-App $app | Out-Null
    Run-Case -App $app -Repo $repo | Out-Host
  } catch {
    $problem = $_.Exception.Message + (Get-UnlockedRunNote)
    $global:InteractiveCaseDeadline = $null
    if ($app -and -not $app.HasExited) { Save-Shot $app 'stopped' }
  } finally {
    $global:InteractiveCaseDeadline = $null
    # the Log's lines (newest first in the status file), read before the window closes
    $log = @()
    if ($app -and -not $app.HasExited) {
      # a torn read gives a status without log: then none, not one empty line
      try { $log = @((Read-InteractiveStatus).log | Where-Object { $null -ne $_ }); [array]::Reverse($log) } catch {}
    }
    try { Stop-CaseApp $app } catch { Write-Host "  closing the app: $($_.Exception.Message)" }
  }
  if ($null -eq $CaseInfo) {
    $CaseInfo = @{ task = '?'; box = $name; checks = @(); did = '-'; expected = '-'; notCovered = '-'; keep = '-' }
  }
  return New-CaseResult $name $CaseInfo $global:VerifyRecords.ToArray() $problem $sw.ElapsedMilliseconds $global:VerifyShots.ToArray() $log
}

# The report is written after every case, so a run stopped halfway still says what it did.
# Returns the number of checks that are not verified.
function Invoke-VerifyCases([object[]]$files) {
  # results/ is tracked by git (out/ is not): a verify run's report, screenshots and JSON are kept,
  # in a folder per branch or agent (Get-RunTag), so runs on two branches never touch one file.
  $out = Join-Path (Join-Path $root 'results\verify') (Get-RunTag $root $Tag)
  New-Item -ItemType Directory -Force -Path $out | Out-Null
  # Nothing is overwritten (the user, 2026-12-09, for now, to gather evidence of how the checks
  # prove things): a run's files end in its number, report-<n>.md, result-<commit>-<n>.json and
  # <case>-<label>-<n>.png, n one above the highest run number in the folder. How to keep results
  # without piling them up is for later.
  $n = Get-NextRunNumber $out
  $global:VerifyRunNumber = $n
  $global:VerifyShotDir = $out
  $report = Join-Path $out "report-$n.md"
  $head = & git -C $root log -1 '--format=%h %s' 2>$null
  $header = @(
    "run: $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
    "exe: $Exe"
    "checkout: $head"
    'repositories, APPDATA and git global config: throwaway, under %TEMP%'
  )
  if ($stale) { $header += "WARNING, stale build: $stale" }

  # results/verify/result-<commit>[-dirty]-<n>.json: the same results for a program.
  $commit = & git -C $root rev-parse --short HEAD 2>$null
  # results/ is left out: this run's own files are not changes to the checkout.
  if (& git -C $root status --porcelain --untracked-files=no -- . ':(exclude)results' 2>$null) { $commit += '-dirty' }
  $json = Join-Path $out "result-$commit-$n.json"
  $run = [ordered]@{
    started = (Get-Date).ToString('s'); commit = $commit; checkout = "$head"; exe = $Exe; stale = "$stale"
  }

  $results = [System.Collections.Generic.List[object]]::new()
  Set-Content -LiteralPath $report -Value (Format-Report @() $header $files.Count) -NoNewline
  foreach ($file in $files) {
    $r = Invoke-VerifyCase $file
    $results.Add($r)
    Set-Content -LiteralPath $report -Value (Format-Report $results.ToArray() $header $files.Count) -NoNewline
    Set-Content -LiteralPath $json -Value (Format-ResultJson $results.ToArray() $run $files.Count) -NoNewline
    Write-Host (Format-CaseLine $r.verdict $r.ms $r.info.task $r.info.proposal $r.name $r.problem)
  }
  Write-Host (Format-CaseLine 'report' -1 '' '' '-' $report)
  Write-Host (Format-CaseLine 'result' -1 '' '' '-' $json)
  return @($results | Where-Object { $_.verdict -ne 'verified' }).Count
}

$bad = 0
try {
  Set-RunEnvironment
  if ($plainCases.Count) { $bad += Invoke-PlainCases $plainCases }
  if ($verifyCases.Count) { $bad += Invoke-VerifyCases $verifyCases }
} finally {
  foreach ($name in $changedEnv) { Set-EnvValue $name $savedEnv[$name] }
  # The app or git may hold a file for a moment after closing.
  for ($try = 1; $try -le 5 -and (Test-Path -LiteralPath $work); $try++) {
    try { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction Stop } catch { Start-Sleep -Seconds 1 }
  }
  if (Test-Path -LiteralPath $work) { Write-Host "left behind, delete by hand: $work" }
  Exit-RunLock
}

if ($bad -gt 0) {
  Write-Host ("{0} case(s) not passed" -f $bad)
  exit 1
}
Write-Host 'all interactive cases passed'
exit 0
