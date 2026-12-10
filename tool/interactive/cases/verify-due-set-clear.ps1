# Verify: TASK-293, a task's due date is written and taken out through the Due menu, and the file
# says so. The menu is a pointer menu (there is no key for it), so this case clicks it by name.

$CaseInfo = @{
  task       = 'TASK-293'
  proposal   = 'ops-deadlines'
  label      = 'set and clear a due date; the file says so'
  box        = 'set and clear a date, then look at the file'
  did        = 'Tasks, opened task-1, clicked "No due date", Today; then the date, No date'
  expected   = "the file gains due_date: '<today>', then loses the line"
  checks     = @('dated', 'cleared')
  notCovered = 'a date typed by hand in the dialog; a proposal''s Due: line (TASK-295); colours and tooltips; a Neovim backend'
  keep       = 'keep: the menu is the only way to set the field, and a failed clear leaves a stale deadline'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'backlog/tasks') | Out-Null
  Set-FixtureFile $Repo 'backlog/tasks/task-1 - one.md' "---`nid: TASK-1`ntitle: one`nstatus: To Do`ncreated_date: '2026-12-01'`n---`n`n## Acceptance Criteria`n`n- [ ] one step"
  Invoke-Git $Repo add -A | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
}

function Get-TaskText([string]$Repo) {
  return Get-FixtureFile $Repo 'backlog/tasks/task-1 - one.md'
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $today = (Get-Date).ToString('yyyy-MM-dd')
  $root = Get-UiaRoot $App.MainWindowHandle

  Enter-Mode $App 5 'tasks' 'tasks'
  # Tasks opens on Inbox; the Due property lives on the full Tasks list.
  Click-UiaRightmost $App $root 'Open tasks'
  Wait-Idle 500
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'one' } 10000)) 'the task list never showed the fixture task'
  Click-Uia $App $root 'one'
  if ($null -eq (Wait-Status { param($s) @($s.texts) -contains 'No due date' } 4000)) { Send-AhkKeys $App @('enter') }
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'No due date' } 8000)) 'the task detail never showed the Due property'

  Click-Uia $App $root 'No due date'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'Today' } 4000)) 'the Due menu never opened'
  Click-Uia $App $root 'Today'
  [void](Wait-Status { (Get-TaskText $Repo) -match "due_date: '$today'" } 8000)
  $dated = Get-TaskText $Repo
  Assert-Check 'dated' ($dated -match "due_date: '$today'") "the file holds due_date: '$today'" "file='$dated'"
  Save-Shot $App 'dated'

  # The value now reads the long date and "today"; either names the control.
  Click-Uia $App $root 'today'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'No date' } 4000)) 'the Due menu never opened on the date'
  Click-Uia $App $root 'No date'
  [void](Wait-Status { (Get-TaskText $Repo) -notmatch 'due_date:' } 8000)
  $cleared = Get-TaskText $Repo
  Assert-Check 'cleared' ($cleared -notmatch 'due_date:') 'the due_date line is gone' "file='$cleared'"
  Save-Shot $App 'cleared'
}

