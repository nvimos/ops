# Verify: TASK-299, the Unmerged map shows a branch whose commits are merged but whose worktree
# holds uncommitted work, and drops it once the work is gone and the map reloads.

$CaseInfo = @{
  task       = 'TASK-299'
  proposal   = 'ops-unmerged-map-dirty-worktrees'
  label      = 'a dirty worktree''s merged branch on the map'
  box        = 'make a worktree for a merged branch, change a file in it, open History > Unmerged: the branch is there with the mark; revert the change, reload: it is gone'
  did        = 'History, `u` with the merged branch''s worktree holding wip.txt; removed it, `r`'
  expected   = 'merged is on the map while the worktree is dirty, and gone after the reload'
  checks     = @('listed', 'gone')
  notCovered = 'the mark itself (a dot and a tooltip, judged by eye); an unmerged branch; an ignored file; a Neovim backend'
  keep       = 'keep: this is the near-loss that started the task, and a merged-branch cleanup is hard to undo'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'a.txt' 'base'
  Invoke-Git $Repo add a.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  Invoke-Git $Repo switch -q -c merged | Out-Null
  Set-FixtureFile $Repo 'b.txt' 'on the branch'
  Invoke-Git $Repo add b.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'branch work' | Out-Null
  Invoke-Git $Repo switch -q main | Out-Null
  Invoke-Git $Repo merge -q --no-ff -m 'merge merged' merged | Out-Null
  $wt = Join-Path (Split-Path -Parent $Repo) 'wt'
  Invoke-Git $Repo worktree add -q $wt merged | Out-Null
  Set-FixtureFile $wt 'wip.txt' 'uncommitted work'
  $global:DirtyWorktree = $wt
}

function Get-Worktree { return $global:DirtyWorktree }

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  Enter-Mode $App 4 'history' 'history'
  Send-AhkKeys $App @('u')
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'merged' } 10000)) 'the map never listed the dirty merged branch'
  $texts = @((Get-Status).texts)
  Assert-Check 'listed' ($texts -contains 'merged') 'merged is on the map' "texts=$($texts -join ' | ')"
  Save-Shot $App 'listed'

  Remove-Item -LiteralPath (Join-Path (Get-Worktree) 'wip.txt') -Force
  Send-AhkKeys $App @('r')
  $s = Wait-Status { param($s) @($s.texts) -notcontains 'merged' } 10000
  Assert-Check 'gone' ($null -ne $s) 'merged left the map after the reload' "texts=$(@((Get-Status).texts) -join ' | ')"
  Save-Shot $App 'gone'
}
