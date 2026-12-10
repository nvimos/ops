# Verify: ops-ask-before-losing-work case 6 (TASK-290). A switch with a clean tree must ask before
# git writes over an ignored file.

$CaseInfo = @{
  task       = 'TASK-290'
  proposal   = 'ops-ask-before-losing-work'
  label      = 'losing work, case 6: ignored file, switch'
  box        = 'ops-ask-before-losing-work, case 6: switch with a clean tree and an ignored file the target tracks'
  did        = 'Changes, Shift+C, typed the branch name, Enter; then Enter on the question as it opened'
  expected   = 'a question naming local.cfg with Cancel as the default button; Enter leaves branch and file as they were'
  checks     = @('asked', 'cancel-is-default', 'kept')
  notCovered = 'answering "Switch and overwrite"; a file that appears while the question is open; picking the branch with the mouse; a remote branch; a Neovim backend'
  keep       = 'keep: the quietest loss of the five (often a secrets or settings file), and the default button is only proven by a real Enter'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo '.gitignore' 'local.cfg'
  Invoke-Git $Repo add .gitignore | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  Invoke-Git $Repo switch -q -c feature | Out-Null
  Set-FixtureFile $Repo 'local.cfg' 'from feature'
  Invoke-Git $Repo add -f local.cfg | Out-Null
  Invoke-Git $Repo commit -q -m 'track local.cfg' | Out-Null
  Invoke-Git $Repo switch -q main | Out-Null
  Set-FixtureFile $Repo 'local.cfg' 'mine only'
}

function Get-SwitchState([string]$Repo) {
  return "branch='$(Invoke-Git $Repo branch --show-current)' local.cfg='$(Get-FixtureFile $Repo 'local.cfg')'"
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $untouched = "branch='main' local.cfg='mine only'"
  Assert-Ready ((Get-SwitchState $Repo) -eq $untouched -and -not (Invoke-Git $Repo status --porcelain)) 'the fixture is not a clean tree on main'

  Enter-Mode $App 2 'changes' 'changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.statusRead -and $s.branch -eq 'main' })) 'the status of main never came'
  Send-AhkKeys $App @('shift+c')
  Wait-InteractiveFocus 'branch switcher'
  Wait-Idle 800
  Send-AhkKeys $App @('type:feature')
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.input -eq 'feature' })) "the field holds '$((Get-Status).input)', not 'feature'"
  Send-AhkKeys $App @('enter')

  $s = Wait-Status { param($s) $s.dialogOpen -or (Get-SwitchState $Repo) -ne $untouched } 10000
  Assert-Ready ($null -ne $s) 'after Enter no question and no switch: the branch may not have been picked'
  $words = @($s.dialog) -join ' / '
  Assert-Check 'asked' ($s.dialogOpen -and $words.Contains('Switch to feature?') -and $words.Contains('local.cfg') -and (Get-SwitchState $Repo) -eq $untouched) `
    'the question "Switch to feature?" naming local.cfg, nothing changed yet' "dialog='$words' $(Get-SwitchState $Repo)"
  Save-Shot $App 'question'
  $s = Wait-Status { param($s) $s.focusLabel -eq 'Cancel' } 3000
  Assert-Check 'cancel-is-default' ($null -ne $s) 'Cancel has the keyboard' "the button with the keyboard: '$((Get-Status).focusLabel)'"

  Send-AhkKeys $App @('enter')
  Assert-Ready ($null -ne (Wait-Status { param($s) -not $s.dialogOpen })) 'the question did not close on Enter'
  Wait-Idle 2000
  Assert-Check 'kept' ((Get-SwitchState $Repo) -eq $untouched) $untouched (Get-SwitchState $Repo)
}
