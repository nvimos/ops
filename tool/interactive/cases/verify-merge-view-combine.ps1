# Verify: TASK-310, the merge view in the real window on a conflict made on purpose (the adjacent
# fixture of tool/merge_fixtures.dart, a backup script): main changes the source folder and the
# target, feature the target. Pull request merges feature into main in a merge worktree; the view
# opens; Alt+C combines the conflict line by line, and the result saved in the worktree holds each
# side's change once.

# backup.sh on each side, and the right merge: main's source, both targets
$global:BackupBase = "set -e`nsrc=~/docs`nrsync -a `$src /mnt/old`necho done"
$global:BackupFeature = "set -e`nsrc=~/docs`nrsync -a `$src /mnt/usb`necho done"
$global:BackupMain = "set -e`nsrc=~/work`nrsync -a `$src /mnt/nas`necho done"
$global:BackupMerged = "set -e`nsrc=~/work`nrsync -a `$src /mnt/nas`nrsync -a `$src /mnt/usb`necho done"

$CaseInfo = @{
  task       = 'TASK-310'
  proposal   = 'ops-merge-view-trials'
  label      = 'merge view: Alt+C combines neighbouring changes'
  box        = 'the merge view in the window: merge, then Alt+C, and the saved backup.sh has main''s source and both targets'
  did        = 'Pull request on feature against main, merge, Alt+C on the open conflict'
  expected   = 'the merge view opens with one conflict; after Alt+C backup.sh reads src=~/work, rsync to /mnt/nas, rsync to /mnt/usb'
  checks     = @('view-open', 'combined')
  notCovered = 'the buttons by mouse, Open in Meld, Mergiraf suggestions, commit and the steps after'
  keep       = 'keep: the only check of the merge view in a window'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'backup.sh' $global:BackupBase
  Invoke-Git $Repo add backup.sh | Out-Null
  Invoke-Git $Repo commit -q -m 'backup to the old disk' | Out-Null
  Invoke-Git $Repo checkout -q -b feature | Out-Null
  Set-FixtureFile $Repo 'backup.sh' $global:BackupFeature
  Invoke-Git $Repo commit -q -am 'back up to the usb disk' | Out-Null
  Invoke-Git $Repo checkout -q main | Out-Null
  Set-FixtureFile $Repo 'backup.sh' $global:BackupMain
  Invoke-Git $Repo commit -q -am 'main side' | Out-Null
  Invoke-Git $Repo checkout -q feature | Out-Null
}

# The merge worktree Ops made for feature, or ''.
function Get-MergeWorktree([string]$Repo) {
  $lines = (Invoke-Git $Repo worktree list --porcelain) -split "`n"
  # the first entry is the repository itself: never that one; Ops puts the merge worktree under
  # %TEMP%\nvimos-ops\<repo name>\merge-<head> (the default setting)
  $n = 0
  foreach ($l in $lines) {
    if ($l -like 'worktree *') {
      $n++
      $path = $l.Substring(9).Trim()
      if ($n -gt 1 -and $path -like '*nvimos-ops*merge-feature') { return $path }
    }
  }
  return ''
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  # the three panes need room: still in the corner, but larger than the default
  Set-CaseWindowCorner $App 1200 720
  Send-AhkKeys $App @('alt+1')
  Wait-InteractiveMode 'pullRequest' 5000
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'merge' } 10000)) 'the merge button never showed'
  # head starts as main and base empty: base gets feature, then gs swaps them (base main, head feature)
  if (@((Get-Status).texts) -contains 'branch, tag or sha') {
    Click-StatusBox $App 'branch, tag or sha'
    Send-AhkKeys $App @('type:feature', 'enter')
    [void](Wait-Status { param($s) @($s.texts) -notcontains 'branch, tag or sha' } 5000)
    Send-AhkKeys $App @('escape')
    Start-Sleep -Milliseconds 400
    Send-AhkKeys $App @('g', 's')
    Start-Sleep -Milliseconds 600
  }
  Assert-Ready ((Get-Status).mode -eq 'pullRequest') "the keys left Pull request (mode $((Get-Status).mode))"
  Click-StatusBox $App 'merge'
  [void](Wait-Status { param($s) (Get-MergeWorktree $Repo) -ne '' -and @($s.texts | Where-Object { $_ -like '*file left*' }).Count } 15000)
  Click-StatusBox $App 'backup.sh' -Rightmost
  $s = Wait-Status { param($s) (Get-MergeWorktree $Repo) -ne '' -and @($s.texts | Where-Object { $_ -like '*1 open*' }).Count } 15000
  $wt = Get-MergeWorktree $Repo
  try {
    Assert-Check 'view-open' ($null -ne $s -and $wt -ne '') 'a merge worktree exists and the view shows the conflict' "worktree='$wt' texts=$(@((Get-Status).texts) -join ' | ')"
    Save-Shot $App 'open'

    # no click first: opening the file gives the merge panes the keys
    Send-AhkKeys $App @('alt+c')
    # exact text: the fixture is LF, so a stray CR (a double conversion) must fail the check
    $ok = Wait-Status { (Get-FixtureFile $wt 'backup.sh') -eq $global:BackupMerged } 8000
    $text = (Get-FixtureFile $wt 'backup.sh') -replace "`n", ' / '
    Assert-Check 'combined' ($null -ne $ok) "the saved result is $($global:BackupMerged -replace "`n", ' / ')" "backup.sh='$text' focus=$((Get-Status).focus)"
    Save-Shot $App 'combined'
  } finally {
    # the merge worktrees live outside the repository (%TEMP%\nvimos-ops\<repo name>\merge-<branch>):
    # take them away with the case, also when the case stopped before it found one. Only a folder
    # this repository registered as its worktree is touched: another repository with the same
    # leaf name may have a merge waiting there.
    if (-not $wt) { $wt = Get-MergeWorktree $Repo }
    if ($wt) { try { Invoke-Git $Repo worktree remove --force $wt | Out-Null } catch {} }
    $norm = { param($p) "$p".Replace('\', '/').TrimEnd('/').ToLower() }
    $registered = @((Invoke-Git $Repo worktree list --porcelain) -split "`n" |
      Where-Object { $_ -like 'worktree *' } | ForEach-Object { & $norm $_.Substring(9).Trim() })
    $mine = Join-Path (Join-Path $env:TEMP 'nvimos-ops') (Split-Path -Leaf $Repo)
    foreach ($b in 'merge-feature', 'merge-main') {
      $dir = Join-Path $mine $b
      if ($registered -notcontains (& $norm $dir)) { continue }
      try { Invoke-Git $Repo worktree remove --force $dir | Out-Null } catch {}
      if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ((Test-Path -LiteralPath $mine) -and -not (Get-ChildItem -LiteralPath $mine)) { Remove-Item -LiteralPath $mine -Force }
  }
}
