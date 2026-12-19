# Verify: TASK-263, History fetches the remotes when it is shown. A peer moved origin/main and the
# local m1 bare remote is gone: opening History fetches origin, draws the new commit without a
# manual fetch, and the header note names m1 as unreachable. Two local bare remotes, real window.

$CaseInfo = @{
  task       = 'TASK-263'
  proposal   = 'ops-remote-branches'
  label      = 'History auto-fetch on show'
  box        = 'push to `origin/main` from elsewhere, open History: the new commit shows without a manual fetch'
  did        = 'History opened on a repo where a peer pushed upstream change to origin and the m1 bare remote is missing'
  expected   = 'the graph shows upstream change, refs/remotes/origin/main is the peer commit, and the header note names m1 unreachable'
  checks     = @('commit-shows', 'fetched', 'm1-note')
  notCovered = 'the real Mac asleep (m1 is a missing local bare remote); the 5-minute interval, hidden/off and older-relay cases (history_autofetch_test on the fake clock); a Neovim backend'
  keep       = 'keep: History fetches on its own now; a fetch that does not reach the graph or hides a failed remote is invisible'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'base'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'first' | Out-Null

  $parent = Split-Path -Parent $Repo
  $origin = Join-Path $parent 'origin.git'
  $m1 = Join-Path $parent 'm1.git'
  foreach ($bare in @($origin, $m1)) {
    New-Item -ItemType Directory -Force -Path $bare | Out-Null
    $out = & git init --bare -q -b main $bare 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git init --bare failed: $($out -join ' ')" }
  }
  Invoke-Git $Repo remote add origin $origin | Out-Null
  Invoke-Git $Repo remote add m1 $m1 | Out-Null
  Invoke-Git $Repo push -q -u origin main | Out-Null
  Invoke-Git $Repo push -q m1 'main:refs/heads/mac-run/main' | Out-Null

  # A peer moves origin/main ahead; the work repo has not fetched it.
  $peer = Join-Path $parent 'peer'
  $clone = & git clone -q $origin $peer 2>&1
  if ($LASTEXITCODE -ne 0) { throw "git clone failed: $($clone -join ' ')" }
  Invoke-Git $peer config user.name 'Verify Run' | Out-Null
  Invoke-Git $peer config user.email 'verify@test.local' | Out-Null
  Set-FixtureFile $peer 'upstream.txt' 'upstream change'
  Invoke-Git $peer add upstream.txt | Out-Null
  Invoke-Git $peer commit -q -m 'upstream change' | Out-Null
  Invoke-Git $peer push -q origin main | Out-Null
  $global:UpstreamSha = Invoke-Git $peer rev-parse main

  # The m1 remote is gone, like a Mac that is asleep or unavailable: its fetch fails while origin's
  # still succeeds.
  $global:M1Path = $m1
}

function Test-Text($Status, [string]$text) { return @($Status.texts) -contains $text }

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  Assert-Ready ((Invoke-Git $Repo rev-parse refs/remotes/origin/main) -ne $global:UpstreamSha) `
    'the fixture already has the peer commit fetched'
  Remove-Item -LiteralPath $global:M1Path -Recurse -Force

  Assert-Ready ($null -ne (Wait-Status { param($s) $s.statusRead } 8000)) 'the status of main never came'
  Enter-Mode $App 4 'history' 'history'

  $s = Wait-Status { param($s) Test-Text $s 'upstream change' } 20000
  Assert-Check 'commit-shows' ($null -ne $s) 'the graph shows upstream change without a manual fetch' `
    "texts=$((Get-Status).texts -join ' | ')"
  $fetched = (Invoke-Git $Repo rev-parse refs/remotes/origin/main) -eq $global:UpstreamSha
  Assert-Check 'fetched' $fetched 'the auto-fetch moved refs/remotes/origin/main to the peer commit' `
    "origin/main=$(Invoke-Git $Repo rev-parse --short refs/remotes/origin/main) peer=$($global:UpstreamSha.Substring(0, 7))"
  $s = Wait-Status { param($s) @($s.texts | Where-Object { $_ -match '^fetched \d\d:\d\d .*m1' }).Count -gt 0 } 10000
  Assert-Check 'm1-note' ($null -ne $s) 'the header note names m1 as unreachable while origin fetched' `
    "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'fetched'
}
