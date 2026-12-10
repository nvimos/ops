# Verify: TASK-295, the Due menu on a proposal. A change without a task keeps its own `Due:` line;
# the menu sets it under Status, where the parser reads it.

$CaseInfo = @{
  task       = 'TASK-295'
  proposal   = 'ops-deadlines'
  label      = 'the Due menu writes a proposal''s Due: line'
  box        = 'the menu, the colours and the tooltips'
  did        = 'Tasks, clicked the Changes facet, opened demo change, clicked "No due date", Tomorrow'
  expected   = "the proposal gains a Due: <tomorrow> line under Status"
  checks     = @('dated')
  notCovered = 'the row''s colour and its tooltip; the Today, End of month and typed choices; a task''s due_date (TASK-293); a Neovim backend'
  keep       = 'keep: a proposal''s date is a different line from a task''s, written by the same menu'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'openspec/changes/demo') | Out-Null
  Set-FixtureFile $Repo 'openspec/changes/demo/proposal.md' "# demo change`n`nStatus: To Do`n`n## Why`n`nA change without a task."
  Invoke-Git $Repo add -A | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
}

function Get-Proposal([string]$Repo) {
  return Get-FixtureFile $Repo 'openspec/changes/demo/proposal.md'
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $tomorrow = (Get-Date).AddDays(1).ToString('yyyy-MM-dd')
  $root = Get-UiaRoot $App.MainWindowHandle

  Enter-Mode $App 5 'tasks' 'tasks'
  Click-UiaRightmost $App $root 'Changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'demo change' } 8000)) 'the Changes facet never listed demo change'
  Click-Uia $App $root 'demo change'
  if ($null -eq (Wait-Status { param($s) @($s.texts) -contains 'No due date' } 4000)) { Send-AhkKeys $App @('enter') }
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'No due date' } 6000)) 'the change detail never showed the Due property'

  Click-Uia $App $root 'No due date'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'Tomorrow' } 4000)) 'the Due menu never opened'
  Click-Uia $App $root 'Tomorrow'
  [void](Wait-Status { (Get-Proposal $Repo) -match "Due: $tomorrow" } 8000)
  $text = Get-Proposal $Repo
  Assert-Check 'dated' ($text -match "(?m)^Due: $tomorrow$") "the proposal holds Due: $tomorrow under Status" "proposal='$text'"
  Save-Shot $App 'dated'
}
