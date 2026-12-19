# Verify: TASK-261, Pull request with a local base behind its upstream. The fast-forward bar offers
# to move main; Fast-forward moves main to origin/main and the comparison reloads with the commit
# now in base out of the file list.

$CaseInfo = @{
  task       = 'TASK-261'
  proposal   = 'ops-remote-branches'
  label      = 'Pull request fast-forward bar'
  box        = 'base `main` behind `origin/main`: the bar asks; Fast-forward moves `main`, the list updates'
  did        = 'Pull request on main..topic with main 1 behind origin/main; clicked Fast-forward'
  expected   = 'the bar reads "main is 1 behind origin/main" and the list shows upstream.txt; after the click main is at origin/main, the bar goes and upstream.txt leaves the comparison'
  checks     = @('bar', 'moved', 'list-updates')
  notCovered = 'Cancel and the close button (widget test); a dirty base (widget and verify-remote-fast-forward); a Neovim backend'
  keep       = 'keep: the bar is offered from a local base, and a fast-forward of a base not on screen would leave the file list stale'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'base'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null

  $bare = Join-Path (Split-Path -Parent $Repo) 'origin.git'
  New-Item -ItemType Directory -Force -Path $bare | Out-Null
  $init = & git init --bare -q -b main $bare 2>&1
  if ($LASTEXITCODE -ne 0) { throw "git init --bare failed: $($init -join ' ')" }
  Invoke-Git $Repo remote add origin $bare | Out-Null
  Invoke-Git $Repo push -q -u origin main | Out-Null

  # Someone else moves origin/main one commit ahead.
  $peer = Join-Path (Split-Path -Parent $Repo) 'peer'
  $clone = & git clone -q $bare $peer 2>&1
  if ($LASTEXITCODE -ne 0) { throw "git clone failed: $($clone -join ' ')" }
  Invoke-Git $peer config user.name 'Verify Run' | Out-Null
  Invoke-Git $peer config user.email 'verify@test.local' | Out-Null
  Set-FixtureFile $peer 'upstream.txt' 'upstream change'
  Invoke-Git $peer add upstream.txt | Out-Null
  Invoke-Git $peer commit -q -m 'upstream change' | Out-Null
  Invoke-Git $peer push -q origin main | Out-Null
  Invoke-Git $Repo fetch -q origin | Out-Null

  # A local branch for the other side of the review, based on origin/main so the comparison shows
  # upstream.txt before the fast-forward and only topic.txt after it.
  Invoke-Git $Repo switch -q -c topic origin/main | Out-Null
  Set-FixtureFile $Repo 'topic.txt' 'on topic'
  Invoke-Git $Repo add topic.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'topic work' | Out-Null
  Invoke-Git $Repo switch -q main | Out-Null
}

function Test-Text($Status, [string]$text) { return @($Status.texts) -contains $text }

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $upstream = Invoke-Git $Repo rev-parse refs/remotes/origin/main
  $before = Invoke-Git $Repo rev-parse main
  Assert-Ready ($before -ne $upstream -and (Invoke-Git $Repo rev-list --count 'main..origin/main') -eq '1') `
    'the fixture is not main one behind origin/main'

  $mode = Wait-Status { param($s) $s.mode -eq 'pullRequest' -and $s.focus -eq 'shell' } 8000
  Assert-Ready ($null -ne $mode) 'Pull request is not the mode after the reset'

  $s = Wait-Status { param($s) (Test-Text $s 'main is 1 behind origin/main') -and (Test-Text $s 'topic.txt') -and (Test-Text $s 'upstream.txt') } 15000
  Assert-Check 'bar' ($null -ne $s) 'the bar reads "main is 1 behind origin/main" and the file list shows topic.txt and upstream.txt' `
    "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'bar'

  $root = Get-UiaRoot $App.MainWindowHandle
  Click-Uia $App $root 'Fast-forward'
  $moved = Wait-Status { param($s) (Invoke-Git $Repo rev-parse main) -eq $upstream } 15000
  $onMain = (Invoke-Git $Repo branch --show-current) -eq 'main'
  Assert-Check 'moved' ($null -ne $moved -and $onMain) 'Fast-forward moves main to origin/main and leaves it checked out' `
    "main=$(Invoke-Git $Repo rev-parse --short main) origin/main=$($upstream.Substring(0, 7)) branch='$(Invoke-Git $Repo branch --show-current)'"

  $s = Wait-Status { param($s) (Test-Text $s 'topic.txt') -and -not (Test-Text $s 'upstream.txt') -and -not (Test-Text $s 'main is 1 behind origin/main') } 12000
  Assert-Check 'list-updates' ($null -ne $s) 'the bar goes and the comparison reloads without upstream.txt' `
    "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'forwarded'
}
