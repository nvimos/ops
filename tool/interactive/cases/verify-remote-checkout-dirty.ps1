# Verify: TASK-260, picking a remote branch while a tracked file has uncommitted changes. The switch
# must list the file and offer Cancel before git writes over it; Enter on the default leaves all as
# it was.

$CaseInfo = @{
  task       = 'TASK-260'
  proposal   = 'ops-remote-branches'
  label      = 'a remote checkout asks before overwriting'
  box        = 'with an edited file: the switch asks stash or discard first'
  did        = 'Changes, Shift+C, typed origin/feature, Enter; Enter on the question as it opened'
  expected   = 'a question "Switch to origin/feature?" listing a.txt, Cancel as the default; Enter keeps branch and edit'
  checks     = @('asked', 'cancel-is-default', 'kept')
  notCovered = 'Stash and checkout; Checkout and discard; a file that changes while the question is open; a Neovim backend'
  keep       = 'keep: a remote checkout is a switch through a new path, and the quiet loss is the same one the branch switch guards against'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'a.txt' 'base'
  Invoke-Git $Repo add a.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  [void](New-FixtureRemoteBranch -repo $Repo -branch 'feature' -change {
    param($r)
    Set-FixtureFile $r 'a.txt' 'feature version'
  })
  Set-FixtureFile $Repo 'a.txt' 'my change'
}

function Get-State([string]$Repo) {
  return "branch='$(Invoke-Git $Repo branch --show-current)' a.txt='$(Get-FixtureFile $Repo 'a.txt')'"
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $untouched = "branch='main' a.txt='my change'"
  Assert-Ready ((Get-State $Repo) -eq $untouched) "the fixture is not one edited file on main: $(Get-State $Repo)"

  Enter-Mode $App 2 'changes' 'changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.files | Where-Object { $_.path -eq 'a.txt' -and $_.unstaged }).Count })) 'a.txt never showed as changed'
  Send-AhkKeys $App @('shift+c')
  Wait-InteractiveFocus 'branch switcher'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'origin' } 8000)) 'the remote sections never loaded'
  Send-AhkKeys $App @('type:origin/feature')
  Send-AhkKeys $App @('enter')

  $s = Wait-Status { param($s) $s.dialogOpen -or (Get-State $Repo) -ne $untouched } 10000
  Assert-Ready ($null -ne $s) 'after Enter no question and no switch: the branch may not have been picked'
  $words = @($s.dialog) -join ' / '
  Assert-Check 'asked' ($s.dialogOpen -and $words.Contains('Switch to origin/feature?') -and $words.Contains('a.txt') -and (Get-State $Repo) -eq $untouched) `
    'the question "Switch to origin/feature?" naming a.txt, nothing changed yet' "dialog='$words' $(Get-State $Repo)"
  Save-Shot $App 'question'
  $s = Wait-Status { param($s) $s.focusLabel -eq 'Cancel' } 3000
  Assert-Check 'cancel-is-default' ($null -ne $s) 'Cancel has the keyboard' "the button with the keyboard: '$((Get-Status).focusLabel)'"

  Send-AhkKeys $App @('enter')
  Assert-Ready ($null -ne (Wait-Status { param($s) -not $s.dialogOpen } 5000)) 'the question did not close on Enter'
  Wait-Idle 1500
  Assert-Check 'kept' ((Get-State $Repo) -eq $untouched) $untouched (Get-State $Repo)
}
