# Verify: TASK-160, "Tasks: a task's Open in editor button (and `o`) opens the file in nvim-qt". The
# editor in Settings is a stand-in batch file that appends its arguments to a log, so the check sees
# what the real window handed to the editor and no editor opens. The `o` key only; the button is a
# mouse click, which the key sender cannot do.

$CaseInfo = @{
  task       = 'TASK-160'
  proposal   = 'purrage-local-git-backend'
  label      = 'Tasks: `o` opens the file in the editor'
  box        = 'Tasks: a task''s Open in editor button (and `o`) opens the file in nvim-qt'
  did        = 'Settings pre-seeded with a stand-in editor command; Tasks, Down to the task, `o`'
  expected   = 'the stand-in editor was started once with the task file''s absolute path and line 1'
  checks     = @('editor-started')
  notCovered = 'the Open in editor button (a mouse click); a real nvim-qt or VS Code; the Add and Ignore folder row; Ctrl+click (a new nvim-qt); a Neovim backend'
  keep       = 'one-off: retire once recorded in the task; the widget tests (editor_wiring_test) hold the same wiring'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'backlog/tasks') | Out-Null
  Set-FixtureFile $Repo 'backlog/tasks/task-1 - one.md' "---`nid: TASK-1`ntitle: one`nstatus: To Do`n---"
  Invoke-Git $Repo add -A | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null

  # The stand-in editor, and the saved choice of Settings that names it (APPDATA is dir\appdata).
  $dir = Split-Path -Parent $Repo
  $log = Join-Path $dir 'opened.log'
  $editor = Join-Path $dir 'editor.cmd'
  [IO.File]::WriteAllText($editor, "@echo off`r`necho %* >> `"$log`"`r`nexit /b 0`r`n")
  $state = Join-Path $dir 'appdata/nvimos'
  New-Item -ItemType Directory -Force -Path $state | Out-Null
  $command = "`"$editor`" {file} {line}"
  [IO.File]::WriteAllText((Join-Path $state 'state.json'), (@{ settings = @{ editorCommand = $command } } | ConvertTo-Json -Compress))
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $log = Join-Path (Split-Path -Parent $Repo) 'opened.log'
  Assert-Ready (-not (Test-Path -LiteralPath $log)) 'the editor log exists before anything was opened'

  Enter-Mode $App 5 'tasks' 'tasks'
  Wait-Idle 1500
  # Tasks opens on the empty Inbox with the keys in the empty list: `h` goes to the sidebar, Open tasks is two entries down, and
  # `l` (Right) goes from there into its list, which selects the first task.
  Send-AhkKeys $App @('h', 'down', 'down', 'l', 'down')
  Wait-Idle 800
  Save-Shot $App 'task-selected'
  Send-AhkKeys $App @('o')
  $deadline = (Get-Date).AddSeconds((Get-CaseWaitMs 8000) / 1000)
  while (-not (Test-Path -LiteralPath $log) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 150 }
  Save-Shot $App 'after-o'
  $text = if (Test-Path -LiteralPath $log) { (Get-Content -LiteralPath $log -Raw) } else { '' }
  Assert-Ready ($text -ne '') 'after `o` the editor was not started: the task may not have been selected'
  $lines = @($text -split '\r?\n' | Where-Object { $_ })
  $root = $Repo -replace '\\', '/'
  $path = "$root/backlog/tasks/task-1 - one.md"
  $held = $lines.Count -eq 1 -and $lines[0].Contains($path) -and $lines[0].TrimEnd().EndsWith(' 1')
  Assert-Check 'editor-started' $held "one start with `"$path`" and line 1" "log: $($lines -join ' | ')"
}
