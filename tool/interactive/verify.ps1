# The parts of a verify run that need no window: fixtures, git reads, check records, verdicts, the
# stale-build test and the report. Dot-sourced by run.ps1. Nothing here sends keys.

$ErrorActionPreference = 'Stop'

# Git on a fixture ---------------------------------------------------------------------------------

# Invoke-Git <repo> <args...>: the output as one string without the last newline; throws on failure.
# A simple function on purpose, so -q and -m reach git and are not read as parameters.
function Invoke-Git {
  $repo = $args[0]
  $rest = @($args | Select-Object -Skip 1)
  $out = & git -C $repo -c core.fsmonitor=false @rest 2>&1
  if ($LASTEXITCODE -ne 0) { throw "git $($rest -join ' ') failed: $($out -join ' ')" }
  return (@($out | ForEach-Object { "$_" }) -join "`n")
}

# No core.hooksPath here: the app refuses to stage in a repository whose own config names a program
# directory, and the throwaway global config already keeps the user's hooks out.
function New-FixtureRepo([string]$path) {
  New-Item -ItemType Directory -Force -Path $path | Out-Null
  Invoke-Git $path init -q -b main | Out-Null
  $settings = @{
    'user.name'         = 'Verify Run'
    'user.email'        = 'verify@test.local'
    'core.autocrlf'     = 'false'
    'core.fsmonitor'    = 'false'
    'core.excludesFile' = (Join-Path $path '.git/no-excludes')
    'commit.gpgsign'    = 'false'
  }
  foreach ($key in $settings.Keys) { Invoke-Git $path config $key $settings[$key] | Out-Null }
}

function Set-FixtureFile([string]$repo, [string]$name, [string]$text) {
  [IO.File]::WriteAllText((Join-Path $repo $name), "$text`n")
}

# Adds a bare origin beside the fixture and a remote-only branch, then leaves the fixture on main
# with no local twin of it. [change] runs on the branch first (write files with Set-FixtureFile).
# Returns the branch's commit sha, as the remote's ref holds it.
function New-FixtureRemoteBranch {
  param([string]$repo, [string]$branch, [scriptblock]$change = $null)
  $bare = Join-Path (Split-Path -Parent $repo) 'origin.git'
  New-Item -ItemType Directory -Force -Path $bare | Out-Null
  $out = & git init --bare -q -b main $bare 2>&1
  if ($LASTEXITCODE -ne 0) { throw "git init --bare $bare failed: $($out -join ' ')" }
  Invoke-Git $repo remote add origin $bare | Out-Null
  Invoke-Git $repo push -q -u origin main | Out-Null
  Invoke-Git $repo switch -q -c $branch | Out-Null
  if ($null -ne $change) { & $change $repo }
  Invoke-Git $repo add -A | Out-Null
  Invoke-Git $repo commit -q -m "on $branch" | Out-Null
  Invoke-Git $repo push -q -u origin $branch | Out-Null
  Invoke-Git $repo switch -q main | Out-Null
  Invoke-Git $repo branch -q -D $branch | Out-Null
  return (Invoke-Git $repo rev-parse "refs/remotes/origin/$branch")
}

# The file's text without the last newline; '<no file>' when it is not there.
function Get-FixtureFile([string]$repo, [string]$name) {
  $path = Join-Path $repo $name
  if (-not (Test-Path -LiteralPath $path)) { return '<no file>' }
  return [IO.File]::ReadAllText($path).TrimEnd("`r", "`n")
}

# Checks and verdicts ------------------------------------------------------------------------------

$global:VerifyRecords = [System.Collections.Generic.List[object]]::new()

function Reset-Checks { $global:VerifyRecords.Clear() }

# One assertion about the app: recorded whether it holds or not; one that does not ends the case.
function Assert-Check([string]$id, [bool]$held, [string]$expected, [string]$happened) {
  $global:VerifyRecords.Add([pscustomobject]@{ id = $id; held = $held; expected = $expected; happened = $happened })
  if (-not $held) { throw "check '$id' did not hold: expected $expected; $happened" }
}

# A step the case needs before it can judge: not holding means "could not run", not "failed".
function Assert-Ready([bool]$held, [string]$why) {
  if (-not $held) { throw $why }
}

# 'failed': a check did not hold. 'verified': every declared check ran and held, and nothing else
# went wrong. Anything else: 'could not run'.
function Get-Verdict([string[]]$declared, [object[]]$records, [string]$problem) {
  if (@($records | Where-Object { -not $_.held }).Count -gt 0) { return 'failed' }
  if ($problem) { return 'could not run' }
  $held = @($records | ForEach-Object { $_.id })
  if (@($declared).Count -eq 0 -or @($declared | Where-Object { $held -notcontains $_ }).Count -gt 0) {
    return 'could not run'
  }
  return 'verified'
}

function New-CaseResult([string]$name, [hashtable]$info, [object[]]$records, [string]$problem, [int]$ms, [string[]]$shots, [object[]]$log = @()) {
  $verdict = Get-Verdict $info.checks $records $problem
  if ($verdict -eq 'could not run' -and -not $problem) {
    $ran = @($records | ForEach-Object { $_.id })
    $problem = "never ran: $(@($info.checks | Where-Object { $ran -notcontains $_ }) -join ', ')"
  }
  return [pscustomobject]@{
    name = $name; info = $info; records = @($records); problem = $problem
    verdict = $verdict; ms = $ms; shots = @($shots); log = @($log)
    # made after the case ran: its start is now less its time
    started = (Get-Date).AddMilliseconds(-$ms).ToString('s')
  }
}

# The folder name a run's files go under, results/verify/<tag>/: [tag] when given, else
# $env:VERIFY_TAG, else the branch checked out in [root] without its PR- prefix (detached: the
# word detached). Two branches, or two agents, then never write the same file, so their results
# merge without conflicts (ops-agent-workflow, 2026-12-10). Anything but letters, digits, dot,
# dash and underscore becomes a dash.
function Get-RunTag([string]$root, [string]$tag = '') {
  if (-not $tag) { $tag = "$env:VERIFY_TAG" }
  if (-not $tag) {
    $tag = & git -C $root rev-parse --abbrev-ref HEAD 2>$null
    if (-not $tag -or $tag -eq 'HEAD') { $tag = 'detached' }
    $tag = $tag -replace '^PR-', ''
  }
  $tag = ($tag -replace '[^A-Za-z0-9._-]+', '-').Trim('-')
  if (-not $tag) { $tag = 'untagged' }
  return $tag
}

# The number of the next run: one above the highest n of the result-<commit>[-dirty]-<n>.json and
# report-<n>.md files in [folder]. The report counts too: a run stopped in its first case has a
# report and no JSON yet, and the next run would have taken its number (DeepSeek's review,
# 2026-12-10). The files of older runs, which end in the commit alone, count as none.
function Get-NextRunNumber([string]$folder) {
  $highest = 0
  foreach ($f in Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue) {
    $m = [regex]::Match($f.Name, '^(?:result-[0-9a-f]+(?:-dirty)?|report)-(\d+)\.(?:json|md)$')
    if ($m.Success) { $highest = [Math]::Max($highest, [int]$m.Groups[1].Value) }
  }
  return $highest + 1
}

# A case that did not get as far as being run.
function New-NotRunResult([string]$name, [hashtable]$info, [string]$problem) {
  return New-CaseResult $name $info @() $problem 0 @()
}

# The report ---------------------------------------------------------------------------------------

function Format-Cell([string]$text) { return ($text -replace '\r?\n', ' ' -replace '\|', '\|') }

function Format-Report([object[]]$results, [string[]]$header, [int]$planned) {
  $lines = [System.Collections.Generic.List[string]]::new()
  $lines.Add('# Verify run')
  $lines.Add('')
  foreach ($h in $header) { $lines.Add("- $h") }
  if (@($results).Count -lt $planned) { $lines.Add("- NOT FINISHED: $(@($results).Count) of $planned checks have run") }
  $lines.Add('- a box is ticked by hand, after reading this; the run ticks nothing')
  $lines.Add('')
  $lines.Add('| verdict       | task     | proposal | checks | box |')
  $lines.Add('|---------------|----------|----------|--------|-----|')
  foreach ($r in $results) {
    $held = @($r.records | Where-Object { $_.held }).Count
    $proposal = if ($r.info.proposal) { $r.info.proposal } else { '-' }
    $lines.Add(('| {0,-13} | {1,-8} | {2} | {3,6} | {4} |' -f $r.verdict, $r.info.task, $proposal,
        "$held/$(@($r.info.checks).Count)", (Format-Cell $r.info.box)))
  }
  foreach ($r in $results) {
    $lines.Add('')
    $lines.Add("## $($r.name): $($r.verdict)")
    $lines.Add('')
    $lines.Add("- task and box: $($r.info.task), `"$($r.info.box)`"")
    if ($r.info.proposal) { $lines.Add("- proposal: $($r.info.proposal)") }
    if ($r.started) { $lines.Add("- run: $($r.started -replace 'T', ' ')") }
    $lines.Add("- done: $($r.info.did)")
    $lines.Add("- expected: $($r.info.expected)")
    $lines.Add('- happened:')
    foreach ($c in $r.records) {
      $mark = if ($c.held) { 'held' } else { 'DID NOT HOLD' }
      $lines.Add("  - $($c.id), ${mark}: $(Format-Cell $c.happened) (expected $(Format-Cell $c.expected))")
    }
    if (@($r.records).Count -eq 0) { $lines.Add('  - no check ran') }
    if ($r.problem) { $lines.Add("  - stopped: $(Format-Cell $r.problem)") }
    # what the app's Log mode said during the case, oldest first: every notice and note lands there
    # (the user, 2026-12-10), so a failure the screen showed only briefly is still in the report
    if (@($r.log).Count) {
      $lines.Add('- log:')
      foreach ($e in @($r.log)) {
        $mark = if ($e.error) { 'ERROR ' } else { '' }
        $tail = if ($e.detail -and $e.detail -ne $e.title) { " ($(Format-Cell $e.detail))" } else { '' }
        $lines.Add("  - $($e.time) $mark$(Format-Cell $e.title)$tail")
      }
    }
    $lines.Add("- not covered: $($r.info.notCovered)")
    $lines.Add("- keep or one-off: $($r.info.keep)")
    $lines.Add("- time: $($r.ms) ms")
    foreach ($s in $r.shots) { $lines.Add("- screenshot: ![$s]($s)") }
  }
  return ($lines -join "`n") + "`n"
}

# The results as JSON, for a program: the run, then one object per case with its checks. Written
# after every case like the report; finished is false while cases are still to come.
function Format-ResultJson([object[]]$results, [System.Collections.IDictionary]$run, [int]$planned) {
  $cases = @(foreach ($r in $results) {
      [ordered]@{
        case     = $r.name
        task     = "$($r.info.task)"
        proposal = "$($r.info.proposal)"
        verdict  = ($r.verdict -replace '\s+', '-')
        started  = "$($r.started)"
        ms       = $r.ms
        info     = [ordered]@{
          box = "$($r.info.box)"; did = "$($r.info.did)"; expected = "$($r.info.expected)"
          notCovered = "$($r.info.notCovered)"; keep = "$($r.info.keep)"
        }
        declared = @($r.info.checks)
        checks   = @($r.records | ForEach-Object {
            [ordered]@{ id = $_.id; held = $_.held; expected = $_.expected; happened = $_.happened } })
        problem  = "$($r.problem)"
        shots    = @($r.shots)
        # the app's Log during the case, oldest first, as the report lists it
        log      = @($r.log | ForEach-Object {
            [ordered]@{ time = $_.time; title = $_.title; error = [bool]$_.error; detail = $_.detail } })
      }
    })
  $doc = [ordered]@{ run = $run; finished = (@($results).Count -ge $planned); cases = $cases }
  return ($doc | ConvertTo-Json -Depth 6) + "`n"
}

# The build ----------------------------------------------------------------------------------------

# Why the build beside $exe is older than the sources under $root, or '' when it is not. A debug
# build leaves ops.exe alone when only Dart changed, so the Dart output counts too.
function Get-StaleReason([string]$root, [string]$exe) {
  $dir = Split-Path -Parent $exe
  $built = @($exe, (Join-Path $dir 'data/flutter_assets/kernel_blob.bin'), (Join-Path $dir 'data/app.so')) |
    Where-Object { Test-Path -LiteralPath $_ } |
    ForEach-Object { (Get-Item -LiteralPath $_).LastWriteTime } |
    Sort-Object -Descending | Select-Object -First 1
  $sources = @('lib', 'packages', 'windows/runner', 'pubspec.yaml') |
    ForEach-Object { Join-Path $root $_ } |
    Where-Object { Test-Path -LiteralPath $_ } |
    ForEach-Object { Get-ChildItem -LiteralPath $_ -Recurse -File } |
    Where-Object { $_.Extension -in '.dart', '.cpp', '.h', '.yaml', '.rc' -and $_.FullName -notmatch '[\\/](\.dart_tool|build)[\\/]' }
  $newest = $sources | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if ($null -eq $newest -or $newest.LastWriteTime -le $built) { return '' }
  return ('the build ({0:yyyy-MM-dd HH:mm}) is older than {1} ({2:yyyy-MM-dd HH:mm})' -f
    $built, [IO.Path]::GetRelativePath($root, $newest.FullName), $newest.LastWriteTime)
}
