# Verify: TASK-160, "Settings, Editor: a command that does not exist; an open action shows 'Could not
# start', nothing crashes". The saved editor command names a program that is not there; `o` in Tasks
# is the open action. The probe reports the notice bar's message.

$CaseInfo = @{
  task       = 'TASK-160'
  proposal   = 'purrage-local-git-backend'
  label      = 'an editor that cannot start: a message'
  box        = 'Settings, Editor: a command that does not exist; an open action shows "Could not start", nothing crashes'
  did        = 'Settings pre-seeded with a command for a program that does not exist; Tasks, Down to the task, `o`'
  expected   = 'the notice bar says "Could not start"; the window is still there, in Tasks'
  checks     = @('message', 'still-running')
  notCovered = 'typing the command into the Settings field (it is pre-seeded in the saved state); the other open actions (a diff line, a palette entry); the message''s look beyond the screenshot; a Neovim backend'
  keep       = 'one-off: retire once recorded in the task; the widget tests (local_editor_open_test) hold the same wiring'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'backlog/tasks') | Out-Null
  Set-FixtureFile $Repo 'backlog/tasks/task-1 - one.md' "---`nid: TASK-1`ntitle: one`nstatus: To Do`n---"
  Invoke-Git $Repo add -A | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null

  $dir = Split-Path -Parent $Repo
  $missing = Join-Path $dir 'nowhere/no-such-editor.exe'
  $state = Join-Path $dir 'appdata/nvimos'
  New-Item -ItemType Directory -Force -Path $state | Out-Null
  $command = "`"$missing`" {file}"
  [IO.File]::WriteAllText((Join-Path $state 'state.json'), (@{ settings = @{ editorCommand = $command } } | ConvertTo-Json -Compress))
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  Enter-Mode $App 5 'tasks' 'tasks'
  Wait-Idle 1500
  # Tasks opens on the empty Inbox with the keys in the empty list: `h` goes to the sidebar, Open tasks is two entries down, and
  # `l` (Right) goes from there into its list, which selects the first task.
  Send-AhkKeys $App @('h', 'down', 'down', 'l', 'down')
  Wait-Idle 800
  Save-Shot $App 'task-selected'
  Send-AhkKeys $App @('o')
  $s = Wait-Status { param($s) $s.notice } 8000
  Save-Shot $App 'message'
  Assert-Ready ($null -ne $s) 'after `o` no message came: the task may not have been selected'
  Assert-Check 'message' ($s.notice -like '*Could not start*') 'a notice that starts with "Could not start"' "notice: '$($s.notice)'"
  $App.Refresh()
  Assert-Check 'still-running' ((-not $App.HasExited) -and (Get-Status).mode -eq 'tasks') 'the window is open and in Tasks' "exited=$($App.HasExited) mode='$((Get-Status).mode)'"
}
