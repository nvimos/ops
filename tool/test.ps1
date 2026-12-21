# Run flutter test and print suite names as basename without .dart
# (status_store_test instead of C:/…/test/status_store_test.dart), and record every run's times
# (tool/test_times.dart; ask with `make test-times`). Recording never changes the exit code.
# Usage: pwsh -File tool/test.ps1 -Flutter <flutter.bat|flutter> [-- test args…]
# No positional binding: a bare file argument is a test file for flutter, never the value of
# -TestTemp (it silently became the run's TEMP folder once).
[CmdletBinding(PositionalBinding = $false)]
param(
  [Parameter(Mandatory)][string]$Flutter,
  [string]$Reporter = 'compact',
  [string]$TestTemp = '',
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$TestArgs
)
$ErrorActionPreference = 'Continue'

function Shorten-TestPaths([string]$s) {
  if ([string]::IsNullOrEmpty($s)) { return $s }
  # Only *_test.dart suite paths (absolute or relative): keep lib/ and support/ stack traces.
  # Consume the whole path so `test/foo_test.dart` becomes `foo_test`, not `testfoo_test`.
  return [regex]::Replace(
    $s,
    '(?:file:///)?(?:[A-Za-z]:)?[/\\]?(?:[^/\\:\s\r\n\x1b]+[/\\])*([^/\\:\s\r\n\x1b]+_test)\.dart\b',
    '${1}'
  )
}

# On Windows the `git` of the PATH is usually cmd\git.exe, a wrapper that starts the real one: two
# processes per call, and the tests make thousands. Put the real git's folder first for this run
# (git names it itself, so any install and architecture works); elsewhere there is no wrapper.
function Get-RealGitFolder {
  if (-not $IsWindows -or -not (Get-Command git -ErrorAction SilentlyContinue)) { return }
  $execPath = git --exec-path # <root>/mingw64/libexec/git-core
  if (-not $execPath) { return }
  $bin = [IO.Path]::GetFullPath((Join-Path $execPath '../../bin'))
  if (Test-Path (Join-Path $bin 'git.exe')) { $bin }
}

# Test files side by side: one per physical core (not per thread), unless the caller says a number.
function Get-CoreCount {
  $count = if ($IsWindows) {
    (Get-CimInstance Win32_Processor | Measure-Object NumberOfCores -Sum).Sum
  } elseif ($IsMacOS) {
    sysctl -n hw.physicalcpu
  } else {
    @(lscpu '-p=core,socket' | Where-Object { $_ -notmatch '^#' } | Sort-Object -Unique).Count
  }
  [Math]::Max(1, [int]$count - 1)
}

# {{{ test times (tool/test_times.dart)

# The same folder as storeFolder() in tool/test_times.dart. CI and other systems have no APPDATA.
function Get-TimesFolder {
  if ($env:NVIMOS_TEST_TIMES) { return $env:NVIMOS_TEST_TIMES }
  if ($env:APPDATA) { return Join-Path $env:APPDATA 'nvimos/test-times' }
  $state = if ($env:XDG_STATE_HOME) { $env:XDG_STATE_HOME } else { Join-Path $env:HOME '.local/state' }
  Join-Path $state 'nvimos/test-times'
}

# The value of the last of an option's spellings (flutter takes the last one), or nothing.
function Get-OptionValue([string[]]$list, [string]$pattern) {
  $value = $null
  for ($i = 0; $i -lt $list.Count; $i++) {
    if ($list[$i] -cmatch "^(?:$pattern)(?:=(.*))?$") {
      $value = if ($null -ne $Matches[1]) { $Matches[1] } else { $list[$i + 1] }
    } elseif ($list[$i] -cmatch '^-j(\d+)$' -and '-j' -cmatch "^(?:$pattern)$") {
      $value = $Matches[1]
    }
  }
  $value
}

# The SDK's own dart, beside the flutter in use (the dart.bat wrapper is slower).
function Get-Dart {
  $bin = Split-Path (Get-Command $Flutter -ErrorAction Stop | Select-Object -First 1).Source
  $exe = Join-Path $bin "cache/dart-sdk/bin/dart$($IsWindows ? '.exe' : '')"
  if (Test-Path $exe) { $exe } else { 'dart' }
}

# Where flutter writes this run's events: the caller's own json file reporter if there is one,
# otherwise a file of ours in the store's pending folder (added to the arguments).
function Start-Recording {
  # `--exclude-tags=verify...` (make test leaves the verify and integration suites out) is
  # still a whole run, not a partial one: drop it before judging the shape.
  $shape = @($script:TestArgs | Where-Object { $_ -cnotmatch '^--exclude-tags=verify' })
  $partial = [int][bool]($shape -cmatch
    '^(--name|-n|--plain-name|-N|--tags|-t|--exclude-tags|-x|--total-shards|--shard-index)\b|\.dart\?|\.dart:\d')
  $run = @{
    commit   = "$(git rev-parse --short HEAD 2>$null)"
    workers  = Get-OptionValue $script:TestArgs '--concurrency|-j'
    partial  = $partial
    failfast = [int]($script:TestArgs -ccontains '--fail-fast')
    clock    = [Diagnostics.Stopwatch]::StartNew()
    since    = (Get-Date).AddSeconds(-2)
  }
  $given = Get-OptionValue $script:TestArgs '--file-reporter'
  if ($given) {
    if ($given -notlike 'json:*') { throw 'the --file-reporter given is not json:<file> (give it as two words)' }
    return $run + @{ report = $given.Substring(5); keep = 1 }
  }
  $pending = Join-Path (Get-TimesFolder) 'pending'
  $null = New-Item -ItemType Directory -Force $pending -ErrorAction Stop
  # the name says what a later run needs to fold it, should this one be killed
  $name = '{0}_{1}_{2}_{3}_{4}_{5}.json' -f $PID, (Get-Date).Ticks, $run.commit, $run.workers, $run.partial, $run.failfast
  $report = Join-Path $pending $name
  # flutter must not fail the run over a file it cannot write: write it once first
  Set-Content $report '' -NoNewline -ErrorAction Stop
  $script:TestArgs += "--file-reporter=json:$report"
  $run + @{ report = $report; keep = 0 }
}

function Add-Report([string[]]$options) {
  $output = & (Get-Dart) (Join-Path $PSScriptRoot 'test_times.dart') record "store=$(Get-TimesFolder)" @options 2>&1
  if ($LASTEXITCODE -ne 0) { throw "$(@($output)[0])" }
}

# Reports a killed run left behind: its pwsh is gone, so the cases that finished are folded now.
function Add-LeftReports {
  $pending = Join-Path (Get-TimesFolder) 'pending'
  foreach ($file in Get-ChildItem $pending -Filter '*.json' -ErrorAction SilentlyContinue) {
    $owner, $null, $commit, $workers, $partial, $failfast = $file.BaseName -split '_'
    if ($owner -eq $PID -or (Get-Process -Id $owner -ErrorAction SilentlyContinue)) { continue }
    if ($file.LastWriteTime -lt (Get-Date).AddDays(-7)) { Remove-Item $file -Force; continue }
    Add-Report "report=$($file.FullName)", "commit=$commit", "workers=$workers", "partial=$partial", "failfast=$failfast"
  }
}

function Save-Times($run) {
  $report = Get-Item -LiteralPath $run.report -ErrorAction SilentlyContinue
  if (-not $report -or $report.LastWriteTime -lt $run.since -or $report.Length -eq 0) {
    if (-not $run.keep -and $report) { Remove-Item -LiteralPath $report.FullName -Force }
    throw 'flutter wrote no report'
  }
  Add-LeftReports
  Add-Report "report=$($report.FullName)", "commit=$($run.commit)", "workers=$($run.workers)",
    "partial=$($run.partial)", "failfast=$($run.failfast)", "keep=$($run.keep)",
    "wall=$($run.clock.ElapsedMilliseconds)"
}

function Write-NotRecorded($problem) { [Console]::Out.WriteLine("not-recorded $($problem.Exception.Message)") }

# }}}

$TestArgs = @($TestArgs | Where-Object { $_ })
if (-not ($TestArgs -match '^(--concurrency|-j)')) { $TestArgs += "--concurrency=$(Get-CoreCount)" }

$run = $null
# Default to the compact reporter unless the caller asked for another one.
if (-not ($TestArgs -match '^--reporter')) { $TestArgs += "--reporter=$Reporter" }
try { $run = Start-Recording } catch { Write-NotRecorded $_ }

$oldPath = $env:PATH
if ($TestTemp) {
  $null = New-Item -ItemType Directory -Force $TestTemp
  $env:TEMP = $TestTemp
  $env:TMP = $TestTemp
  $env:TMPDIR = $TestTemp
}
$gitFolder = Get-RealGitFolder
if ($gitFolder) { $env:PATH = "$gitFolder;$env:PATH" }
try {
  $lastProgress = [DateTime]::Now
  & $Flutter test @TestArgs 2>&1 | ForEach-Object {
    $text = if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { "$_" }
    $short = Shorten-TestPaths $text
    # Keep failures and summaries; collapse other per-test progress lines to one every 25 s.
    # Verdict lines ([E], failure, All/Some tests) are never throttled.
    if ($short -match '^\d+:\d+\s+\+\d+:' -and $short -notmatch '\[E\]|All tests|Some tests|failure') {
      if (([DateTime]::Now - $lastProgress).TotalSeconds -ge 25) {
        [Console]::Out.WriteLine($short)
        $lastProgress = [DateTime]::Now
      }
    } else {
      [Console]::Out.WriteLine($short)
    }
  }
} finally {
  $code = $LASTEXITCODE
  $env:PATH = $oldPath
  if ($code -eq 0) { [Console]::Out.WriteLine('PASS') } else { [Console]::Out.WriteLine("FAIL (exit $code)") }
  # in finally: a run stopped with Ctrl+C still records the cases that finished
  if ($run) { try { Save-Times $run } catch { Write-NotRecorded $_ } }
}
exit $code
