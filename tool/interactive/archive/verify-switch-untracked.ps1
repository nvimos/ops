# Verify: ops-ask-before-losing-work case 4 (TASK-290). Switching with changes must list the
# untracked file the target branch has too, and the default answer must keep everything.

$CaseInfo = @{
  task       = 'TASK-290'
  proposal   = 'ops-ask-before-losing-work'
  box        = 'ops-ask-before-losing-work, case 4: switch with changes and an untracked file the target has'
  did        = 'Changes, Shift+C, typed the branch name, Enter; then Enter on the question as it opened'
  expected   = 'a question listing a.txt and notes.txt with Cancel as the default button; Enter leaves branch, both files and the stash list as they were'
  checks     = @('asked', 'cancel-is-default', 'kept')
  notCovered = '"Checkout and discard" and "Stash and checkout"; a file that appears while the question is open; ignored files and case differences in the list; a Neovim backend'
  keep       = 'one-off: the same dialog and keys as verify-switch-ignored, and the list has real-git tests'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'a.txt' 'committed'
  Invoke-Git $Repo add a.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  Invoke-Git $Repo switch -q -c feature | Out-Null
  Set-FixtureFile $Repo 'notes.txt' 'from feature'
  Invoke-Git $Repo add notes.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'notes' | Out-Null
  Invoke-Git $Repo switch -q main | Out-Null
  Set-FixtureFile $Repo 'a.txt' 'my change'
  Set-FixtureFile $Repo 'notes.txt' 'mine only'
}

function Get-SwitchState([string]$Repo) {
  return "branch='$(Invoke-Git $Repo branch --show-current)' a.txt='$(Get-FixtureFile $Repo 'a.txt')' notes.txt='$(Get-FixtureFile $Repo 'notes.txt')' stashes='$(Invoke-Git $Repo stash list)'"
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $untouched = "branch='main' a.txt='my change' notes.txt='mine only' stashes=''"
  Assert-Ready ((Get-SwitchState $Repo) -eq $untouched) "the fixture is not as set up: $(Get-SwitchState $Repo)"

  Enter-Mode $App 2 'changes' 'changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.branch -eq 'main' -and @($s.files).Count -eq 2 })) 'the two changed files never showed'
  Send-AhkKeys $App @('shift+c')
  Wait-InteractiveFocus 'branch switcher'
  Wait-Idle 800
  Send-AhkKeys $App @('type:feature')
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.input -eq 'feature' })) "the field holds '$((Get-Status).input)', not 'feature'"
  Send-AhkKeys $App @('enter')

  $s = Wait-Status { param($s) $s.dialogOpen -or (Get-SwitchState $Repo) -ne $untouched } 10000
  Assert-Ready ($null -ne $s) 'after Enter no question and no switch: the branch may not have been picked'
  $words = @($s.dialog) -join ' / '
  $named = @($s.dialog) -contains 'a.txt' -and @($s.dialog) -contains 'notes.txt'
  Assert-Check 'asked' ($s.dialogOpen -and $words.Contains('Switch to feature?') -and $named -and (Get-SwitchState $Repo) -eq $untouched) `
    'the question "Switch to feature?" listing a.txt and notes.txt, nothing changed yet' "dialog='$words' $(Get-SwitchState $Repo)"
  Save-Shot $App 'question'
  $s = Wait-Status { param($s) $s.focusLabel -eq 'Cancel' } 3000
  Assert-Check 'cancel-is-default' ($null -ne $s) 'Cancel has the keyboard' "the button with the keyboard: '$((Get-Status).focusLabel)'"

  Send-AhkKeys $App @('enter')
  Assert-Ready ($null -ne (Wait-Status { param($s) -not $s.dialogOpen })) 'the question did not close on Enter'
  Wait-Idle 2000
  Assert-Check 'kept' ((Get-SwitchState $Repo) -eq $untouched) $untouched (Get-SwitchState $Repo)
}
