# Verify: TASK-303, the key sender's new tokens. Typed into the Tasks filter, each of left, right, home,
# end and delete moves or removes something in the text, which the status file reads back. Page up and
# page down do nothing in a one-line field: the case only shows that the sender accepts them.

$CaseInfo = @{
  task       = 'TASK-303'
  proposal   = ''
  label      = 'left, right, home, end, delete in a field'
  box        = 'a case that sends each new token runs in a window and the status shows the effect'
  did        = 'Tasks, / for the filter, typed abc; home x; end y; left left z; right w; delete; page down, page up'
  expected   = 'the field reads xabc, xabcy, xabzcy, xabzcwy, then xabzcw, and still xabzcw after the page keys'
  checks     = @('home-end', 'left-right', 'delete', 'page-keys-accepted')
  notCovered = 'what Page Up and Page Down do in a list (only that the sender takes them); the tokens in a Neovim backend'
  keep       = 'one-off: retire once recorded in the task'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'backlog/tasks') | Out-Null
  Set-FixtureFile $Repo 'backlog/tasks/task-1 - one.md' "---`nid: TASK-1`ntitle: one`nstatus: To Do`n---"
  Invoke-Git $Repo add -A | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
}

# Send the tokens, then wait for the focused field to read $want; empty when it did, else what it read.
function Test-Field([System.Diagnostics.Process]$app, [string[]]$tokens, [string]$want) {
  Send-AhkKeys $app $tokens
  if ($null -ne (Wait-Status { param($s) $s.input -ceq $want } 3000)) { return '' }
  return "wanted '$want', the field reads '$((Get-Status).input)'"
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)

  Enter-Mode $App 5 'tasks' 'tasks'
  Wait-Idle 1000
  Send-AhkKeys $App @('type:/')
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.focus -eq 'tasks filter' } 4000)) 'the Tasks filter did not take the keyboard'
  Send-AhkKeys $App @('type:abc')
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.input -ceq 'abc' } 3000)) "the field reads '$((Get-Status).input)', not abc"

  $a = Test-Field $App @('home', 'type:x') 'xabc'
  $b = Test-Field $App @('end', 'type:y') 'xabcy'
  Assert-Check 'home-end' (-not $a -and -not $b) 'home puts the cursor before the first letter, end after the last' $(if ($a -or $b) { "$a $b".Trim() } else { 'xabc, then xabcy' })

  $c = Test-Field $App @('left', 'left', 'type:z') 'xabzcy'
  $d = Test-Field $App @('right', 'type:w') 'xabzcwy'
  Assert-Check 'left-right' (-not $c -and -not $d) 'left twice puts z before c, right once puts w after c' $(if ($c -or $d) { "$c $d".Trim() } else { 'xabzcy, then xabzcwy' })

  $e = Test-Field $App @('delete') 'xabzcw'
  Assert-Check 'delete' (-not $e) 'delete removes the letter after the cursor' $(if ($e) { $e } else { 'xabzcw' })
  Save-Shot $App 'field'

  $f = Test-Field $App @('pagedown', 'pageup') 'xabzcw'
  Assert-Check 'page-keys-accepted' (-not $f) 'the sender takes pagedown and pageup and the field is untouched' $(if ($f) { $f } else { 'xabzcw' })
}
