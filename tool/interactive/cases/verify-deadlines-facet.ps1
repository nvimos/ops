# Verify: TASK-294, the Deadlines facet. A dated task is listed under its day; an undated one is
# not. The facet is a sidebar entry, so the case clicks it by name.

$CaseInfo = @{
  task       = 'TASK-294'
  proposal   = 'ops-deadlines'
  label      = 'Deadlines lists the dated task only'
  box        = 'open Deadlines and say what to change'
  did        = 'Tasks, clicked the Deadlines facet'
  expected   = 'the dated task is listed under Today and the undated task is not'
  checks     = @('listed', 'no-undated')
  notCovered = 'the count beside the facet; an overdue and a next-30 group; the rows'' colours; a Neovim backend'
  keep       = 'keep: a deadline that does not appear where it is looked for is the same as no deadline'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'backlog/tasks') | Out-Null
  $today = (Get-Date).ToString('yyyy-MM-dd')
  Set-FixtureFile $Repo 'backlog/tasks/task-1 - due soon.md' "---`nid: TASK-1`ntitle: due soon`nstatus: To Do`ncreated_date: '2026-12-01'`ndue_date: '$today'`n---`n`n## Acceptance Criteria`n`n- [ ] one step"
  Set-FixtureFile $Repo 'backlog/tasks/task-2 - undated.md' "---`nid: TASK-2`ntitle: undated`nstatus: To Do`ncreated_date: '2026-12-01'`n---`n`n## Acceptance Criteria`n`n- [ ] one step"
  Invoke-Git $Repo add -A | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
}

function Get-Texts {
  $s = Get-Status
  return @($s.texts)
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $root = Get-UiaRoot $App.MainWindowHandle
  Enter-Mode $App 5 'tasks' 'tasks'
  Wait-Idle 800

  Click-Uia $App $root 'Deadlines'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'due soon' } 6000)) 'the Deadlines view never listed the dated task'
  $texts = Get-Texts
  Assert-Check 'listed' ($texts -contains 'due soon') 'the dated task is under Deadlines' "texts=$($texts -join ' | ')"
  Assert-Check 'no-undated' ($texts -notcontains 'undated') 'the undated task is not listed' "texts=$($texts -join ' | ')"
  Save-Shot $App 'deadlines'
}
