# Verify: TASK-242, the search-field boxes. `?` and `/` share a physical key, so only real presses on
# the real keyboard layout show that one opens Help and the other goes to the mode's field.

$CaseInfo = @{
  task       = 'TASK-242'
  proposal   = 'ops-polish-2026'
  label      = '`?` and `/` in the modes with a search'
  box        = 'Repos: `?` and back; every mode with a search field: Shift+slash opens Help, `/` focuses the field'
  did        = 'Repos, History, Add and Ignore, Tasks and Settings: typed ? twice, then / (Repos: ? twice as entered)'
  expected   = '? shows Help and ? again the mode it came from; / puts the keyboard in the mode''s search field'
  checks     = @('repos-question', 'modes-question', 'modes-slash')
  notCovered = 'Shift+slash pressed in a field that has text; the commit message (verify-commit-question-mark); a Neovim backend'
  keep       = 'keep: depends on the keyboard layout, which widget tests only imitate'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'backlog/tasks') | Out-Null
  Set-FixtureFile $Repo 'backlog/tasks/task-1 - one.md' "---`nid: TASK-1`ntitle: one`nstatus: To Do`n---"
  Invoke-Git $Repo add -A | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  Set-FixtureFile $Repo 'new.txt' 'untracked'
}

# Alt+digit, then Enter when that left the keyboard on the rail.
function Enter-Shown([System.Diagnostics.Process]$app, [int]$digit, [string]$mode) {
  Send-AhkKeys $app @("alt+$digit")
  Wait-InteractiveMode $mode
  if ($null -eq (Wait-Status { param($s) $s.focus -ne 'rail' -and $s.focus -ne 'shell' } 1500)) { Send-AhkKeys $app @('enter') }
  Wait-Idle 800
}

# ? opens Help, ? again comes back. Empty when both held, else what happened.
function Test-Question([System.Diagnostics.Process]$app, [string]$mode) {
  Send-AhkKeys $app @('type:?')
  if ($null -eq (Wait-Status { param($s) $s.mode -eq 'help' } 4000)) { return "${mode}: ? gave mode='$((Get-Status).mode)'" }
  Send-AhkKeys $app @('type:?')
  if ($null -eq (Wait-Status { param($s) $s.mode -eq $mode } 4000)) { return "${mode}: ? again gave mode='$((Get-Status).mode)'" }
  return ''
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)

  Enter-Shown $App 6 'repos'
  $repos = Test-Question $App 'repos'
  Assert-Check 'repos-question' (-not $repos) '? opens Help from Repos as entered, ? goes back' $(if ($repos) { $repos } else { 'both held' })
  Save-Shot $App 'repos'

  # digit, mode, search field
  $modes = @(
    @(4, 'history', 'history search'),
    @(3, 'addIgnore', 'add and ignore filter'),
    @(5, 'tasks', 'tasks filter'),
    @(7, 'settings', 'settings search')
  )
  $question = @()
  $slash = @()
  foreach ($m in $modes) {
    Enter-Shown $App $m[0] $m[1]
    $q = Test-Question $App $m[1]
    if ($q) { $question += $q }
    Wait-Idle 500
    Send-AhkKeys $App @('type:/')
    $field = $m[2]
    if ($null -eq (Wait-Status { param($s) $s.focus -eq $field } 4000)) { $slash += "$($m[1]): / left focus='$((Get-Status).focus)'" }
    Send-AhkKeys $App @('escape')
    Wait-Idle 500
  }
  Assert-Check 'modes-question' ($question.Count -eq 0) '? opens Help from each mode''s list, ? goes back' $(if ($question) { $question -join '; ' } else { 'held in all four' })
  Assert-Check 'modes-slash' ($slash.Count -eq 0) '/ focuses the search field in each mode' $(if ($slash) { $slash -join '; ' } else { 'held in all four' })
}
