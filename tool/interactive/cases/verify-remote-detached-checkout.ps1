# Verify: TASK-260, picking a remote branch that has no local twin. With Picking a remote branch at
# its default (Detach), the commit is checked out alone and the header says `detached at origin/...`
# at once. Real keys, real git, a remote built beside the fixture.

$CaseInfo = @{
  task       = 'TASK-260'
  proposal   = 'ops-remote-branches'
  label      = 'a remote-only branch detaches'
  box        = 'pick `origin/<branch>` with no local twin: detached checkout, the header says so at once'
  did        = 'Changes, Shift+C, typed origin/feature, Enter'
  expected   = 'HEAD is the remote commit, no local feature branch, a clean tree, and the header reads "detached at origin/feature"'
  checks     = @('detached', 'no-local-branch', 'header')
  notCovered = 'Track it and Ask (the settings and the naming dialog); a remote that is unreachable; a Neovim backend'
  keep       = 'keep: the remote branch path is new and a detach is the default that every pick takes'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'base'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  [void](New-FixtureRemoteBranch -repo $Repo -branch 'feature' -change {
    param($r)
    Set-FixtureFile $r 'feature.txt' 'only on the remote branch'
  })
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $sha = Invoke-Git $Repo rev-parse refs/remotes/origin/feature
  Assert-Ready ((Invoke-Git $Repo branch --show-current) -eq 'main' -and -not (Invoke-Git $Repo branch --list feature)) 'the fixture is not on main with feature only on the remote'

  Enter-Mode $App 2 'changes' 'changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.statusRead } 8000)) 'the status of main never came'
  Send-AhkKeys $App @('shift+c')
  Wait-InteractiveFocus 'branch switcher'
  # The remote sections load after the list opens; typing before they arrive would take the text as
  # a local revision.
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'origin' } 8000)) 'the remote sections never loaded'
  Send-AhkKeys $App @('type:origin/feature')
  Send-AhkKeys $App @('enter')

  [void](Wait-Status { (Invoke-Git $Repo rev-parse HEAD) -eq $sha } 12000)
  $head = Invoke-Git $Repo rev-parse HEAD
  $current = Invoke-Git $Repo branch --show-current
  $dirty = Invoke-Git $Repo status --porcelain
  Assert-Check 'detached' ($head -eq $sha -and $current -eq '' -and -not $dirty) `
    "HEAD is the remote commit $sha, no branch is checked out, the tree is clean" "HEAD='$head' branch='$current' status='$dirty'"

  $local = Invoke-Git $Repo branch --list feature
  Assert-Check 'no-local-branch' (-not $local) 'no local feature branch was made' "local='$local'"

  $s = Wait-Status { param($s) @($s.texts) -contains 'detached at origin/feature' } 5000
  Assert-Check 'header' ($null -ne $s) 'the header reads "detached at origin/feature"' "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'detached'
}
