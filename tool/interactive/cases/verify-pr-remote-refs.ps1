# Verify: TASK-261, Pull request with a remote base and head. Base origin/main and head
# m1/mac-run/main: the file list is their comparison; Merge and Rebase are dimmed, and their
# tooltip names both remote sides. Real keys, a real window, two bare remotes.

$CaseInfo = @{
  task       = 'TASK-261'
  proposal   = 'ops-remote-branches'
  label      = 'remote base and head in Pull request'
  box        = 'base `origin/main`, head `m1/mac-run/main`: the file list is the comparison; Merge and Rebase dimmed with a clear tooltip'
  did        = 'Pull request: i, Down, Escape, typed origin/main, Enter; typed m1/mac-run/main, Enter; hovered merge and rebase; clicked both'
  expected   = 'FILES CHANGED lists from-mac.txt; hovering merge and rebase shows "head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops does not update it"; clicking either changes nothing'
  checks     = @('files', 'tooltip-merge', 'tooltip-rebase', 'inert')
  notCovered = 'picking the remote rows with the mouse; a local branch named like a remote one (widget test); a Neovim backend'
  keep       = 'keep: a remote base or head is new, and a dimmed Merge that still ran would write to the remote'
  timeout    = 120
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'base'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null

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
  Invoke-Git $Repo push -q m1 main | Out-Null

  # m1/mac-run/main: origin/main plus one commit of its own.
  Invoke-Git $Repo switch -q -c tmp-mac | Out-Null
  Set-FixtureFile $Repo 'from-mac.txt' 'only on m1'
  Invoke-Git $Repo add from-mac.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'from mac' | Out-Null
  Invoke-Git $Repo push -q $m1 'tmp-mac:refs/heads/mac-run/main' | Out-Null
  Invoke-Git $Repo switch -q main | Out-Null
  Invoke-Git $Repo branch -q -D tmp-mac | Out-Null
  Invoke-Git $Repo fetch -q --all | Out-Null
}

function Test-Text($Status, [string]$text) { return @($Status.texts) -contains $text }

function Open-Picker([System.Diagnostics.Process]$App, [string]$focus) {
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.focus -eq $focus } 4000)) "$focus did not take the keyboard"
  Send-AhkKeys $App @('down')
  $s = Wait-Status { param($s) (Test-Text $s 'origin') -and (Test-Text $s 'm1') } 8000
  Assert-Ready ($null -ne $s) "the remote sections never loaded in the $focus"
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $head = Invoke-Git $Repo rev-parse --short HEAD
  Assert-Ready ($head -ne '') 'the fixture has no HEAD'

  $mode = Wait-Status { param($s) $s.mode -eq 'pullRequest' -and $s.focus -eq 'shell' } 8000
  Assert-Ready ($null -ne $mode) 'Pull request is not the mode after the reset'

  # Base: i focuses the base picker; open the list once so the remotes load, then type.
  Send-AhkKeys $App @('i')
  Open-Picker $App 'base picker'
  Send-AhkKeys $App @('escape')
  Send-AhkKeys $App @('type:origin/main')
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.input -eq 'origin/main' } 4000)) `
    "the base field reads '$((Get-Status).input)', not origin/main"
  Send-AhkKeys $App @('enter')

  # Head: picking the base handed the keyboard to the head picker.
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.focus -eq 'head picker' } 5000)) 'the head picker did not get the keyboard'
  Send-AhkKeys $App @('type:m1/mac-run/main')
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.input -eq 'm1/mac-run/main' } 5000)) `
    "the head field reads '$((Get-Status).input)', not m1/mac-run/main"
  Send-AhkKeys $App @('enter')

  $s = Wait-Status { param($s) Test-Text $s 'from-mac.txt' } 15000
  Assert-Check 'files' ($null -ne $s) 'the file list is origin/main..m1/mac-run/main (from-mac.txt)' `
    "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'files'

  $root = Get-UiaRoot $App.MainWindowHandle
  $tip = "head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops doesn't update it"
  # A tooltip appears once the pointer rests on the button; a lost focus or a pointer already there
  # can make one hover miss, so move off and hover again rather than call a good tooltip failed.
  function Hover-Tip([string]$name, [string]$message) {
    for ($try = 0; $try -lt 3; $try++) {
      if ($try -gt 0) { Move-Uia $App $root 'FILES CHANGED'; Wait-Idle 200 }
      Move-Uia $App $root $name
      $s = Wait-Status { param($s) Test-Text $s $message } 3000
      if ($null -ne $s) { return $s }
    }
    return $null
  }
  $s = Hover-Tip 'merge' $tip
  Assert-Check 'tooltip-merge' ($null -ne $s) "hovering merge shows the blocking tooltip: $tip" `
    "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'merge-tooltip'

  # Move off the button so the merge tooltip goes, then hover rebase.
  Move-Uia $App $root 'FILES CHANGED'
  [void](Wait-Status { param($s) -not (Test-Text $s $tip) } 5000)
  $s = Hover-Tip 'rebase' $tip
  Assert-Check 'tooltip-rebase' ($null -ne $s) "hovering rebase shows the blocking tooltip: $tip" `
    "texts=$((Get-Status).texts -join ' | ')"

  $before = Invoke-Git $Repo rev-parse --short HEAD
  $beforeBranches = Invoke-Git $Repo for-each-ref --format='%(refname:short)' refs/heads
  Click-Uia $App $root 'merge'
  Wait-Idle 600
  Click-Uia $App $root 'rebase'
  Wait-Idle 600
  $after = Invoke-Git $Repo rev-parse --short HEAD
  $afterBranches = Invoke-Git $Repo for-each-ref --format='%(refname:short)' refs/heads
  $s = Get-Status
  $inert = ($after -eq $before) -and ($afterBranches -eq $beforeBranches) -and -not $s.dialogOpen -and -not $s.notice
  Assert-Check 'inert' $inert 'clicking the dimmed merge and rebase changes nothing (no commit, branch, dialog or notice)' `
    "head $before -> $after branches='$afterBranches' dialogOpen=$($s.dialogOpen) notice='$($s.notice)'"
}
