# Verify: TASK-236, the Tasks list follows the facets and the planning files. Click through facets,
# type a filter, then change a task file on disk: its row updates without `r`.

$CaseInfo = @{
  task       = 'TASK-236'
  proposal   = 'ops-tasks-incremental-reload'
  label      = 'facets and a file edit move the Tasks list'
  box        = 'with a filter typed, clicking through the facets moves the list at once while an agent edits tasks'
  did        = 'Tasks: clicked the Tasks facet, then Changes; back to Tasks, `/` TASK-1, rewrote the task title on disk'
  expected   = 'the facets change the list; the filtered row takes the new title without r'
  checks     = @('facets', 'filtered', 'reloaded')
  notCovered = 'a Neovim backend''s watcher (this is the local backend); the spinner; a change file edited at the same time'
  keep       = 'keep: a watcher that stops reloading leaves a stale list, and clicking facets is the busiest Tasks path'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'backlog/tasks') | Out-Null
  Set-FixtureFile $Repo 'backlog/tasks/task-1 - alpha.md' "---`nid: TASK-1`ntitle: alpha`nstatus: To Do`ncreated_date: '2026-12-01'`n---`n`n## Acceptance Criteria`n`n- [ ] one step"
  Set-FixtureFile $Repo 'backlog/tasks/task-2 - beta.md' "---`nid: TASK-2`ntitle: beta`nstatus: To Do`ncreated_date: '2026-12-01'`n---`n`n## Acceptance Criteria`n`n- [ ] one step"
  New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'openspec/changes/demo') | Out-Null
  Set-FixtureFile $Repo 'openspec/changes/demo/proposal.md' "# demo change`n`nStatus: To Do"
  Invoke-Git $Repo add -A | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
}

function Get-Texts { return @((Get-Status).texts) }

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $root = Get-UiaRoot $App.MainWindowHandle

  Enter-Mode $App 5 'tasks' 'tasks'
  Click-UiaRightmost $App $root 'Open tasks'
  Assert-Ready ($null -ne (Wait-Status { param($s) (@($s.texts) -contains 'alpha') -and (@($s.texts) -contains 'beta') } 8000)) 'the Tasks facet never showed both tasks'

  Click-UiaRightmost $App $root 'Changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'demo change' } 6000)) 'the Changes facet never listed the change'
  Click-UiaRightmost $App $root 'Open tasks'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'alpha' } 6000)) 'the Tasks facet never came back'
  $texts = Get-Texts
  Assert-Check 'facets' (($texts -contains 'alpha') -and (-not ($texts -contains 'demo change'))) 'Tasks shows the tasks, not the change' "texts=$($texts -join ' | ')"

  Send-AhkKeys $App @('type:/', 'type:TASK-1')
  Assert-Ready ($null -ne (Wait-Status { param($s) (@($s.texts) -contains 'alpha') -and -not (@($s.texts) -contains 'beta') } 5000)) 'the filter did not leave only TASK-1'
  Assert-Check 'filtered' $true 'the filter leaves TASK-1 and hides TASK-2' "texts=$(Get-Texts -join ' | ')"

  Set-FixtureFile $Repo 'backlog/tasks/task-1 - alpha.md' "---`nid: TASK-1`ntitle: alpha renamed`nstatus: To Do`ncreated_date: '2026-12-01'`n---`n`n## Acceptance Criteria`n`n- [ ] one step"
  $s = Wait-Status { param($s) @($s.texts) -contains 'alpha renamed' } 10000
  Assert-Check 'reloaded' ($null -ne $s) 'the row takes the new title without r' "texts=$(Get-Texts -join ' | ')"
  Save-Shot $App 'renamed'
}

