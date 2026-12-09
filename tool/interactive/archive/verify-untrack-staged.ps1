# Verify: ops-ask-before-losing-work case 7 (TASK-291). Ignore and untrack must ask before it drops
# the only copy of a staged version.

$CaseInfo = @{
  task       = 'TASK-291'
  proposal   = 'ops-ask-before-losing-work'
  box        = 'ops-ask-before-losing-work, case 7: stage, change again, ignore and untrack'
  did        = 'Add and Ignore on a file with a staged version that differs from commit and disk: Shift+I, Enter, Esc; Shift+I again, Tab to the button, Enter'
  expected   = 'the question names the file; Enter and Esc change nothing; confirming writes the rule, untracks, and leaves the file on disk'
  checks     = @('asked', 'enter-keeps', 'cancel-keeps', 'confirm-does')
  notCovered = 'the row''s eye button (mouse); several files at once; a staged file that was deleted; staging again while the question is open; a Neovim backend'
  keep       = 'one-off: the logic has real-git tests; keys add little after one look'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'a.txt' 'committed'
  Invoke-Git $Repo add a.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  Set-FixtureFile $Repo 'a.txt' 'staged only'
  Invoke-Git $Repo add a.txt | Out-Null
  Set-FixtureFile $Repo 'a.txt' 'on disk'
}

function Get-UntrackState([string]$Repo) {
  return "index='$(Get-IndexText $Repo 'a.txt')' disk='$(Get-FixtureFile $Repo 'a.txt')' .gitignore='$(Get-FixtureFile $Repo '.gitignore')'"
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $untouched = "index='staged only' disk='on disk' .gitignore='<no file>'"
  Assert-Ready ((Get-UntrackState $Repo) -eq $untouched) "the fixture is not as set up: $(Get-UntrackState $Repo)"

  Enter-Mode $App 3 'addIgnore' 'add and ignore'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.files | Where-Object { $_.path -eq 'a.txt' -and $_.staged }).Count })) 'a.txt never showed as staged'
  Wait-Idle 800

  Send-AhkKeys $App @('shift+i')
  $s = Wait-Status { param($s) $s.dialogOpen -or (Get-UntrackState $Repo) -ne $untouched }
  Assert-Ready ($null -ne $s) 'after Shift+I no question and no change: the key may not have reached the list'
  $words = @($s.dialog) -join ' / '
  Assert-Check 'asked' ($s.dialogOpen -and $words.Contains('Drop the staged version?') -and $words.Contains('a.txt') -and (Get-UntrackState $Repo) -eq $untouched) `
    'the question "Drop the staged version?" naming a.txt, nothing changed yet' "dialog='$words' $(Get-UntrackState $Repo)"
  Save-Shot $App 'question'

  Send-AhkKeys $App @('enter')
  Wait-Idle 1500
  Assert-Check 'enter-keeps' ((Get-UntrackState $Repo) -eq $untouched) "after Enter: $untouched" (Get-UntrackState $Repo)

  if ((Get-Status).dialogOpen) { Send-AhkKeys $App @('escape') }
  Assert-Ready ($null -ne (Wait-Status { param($s) -not $s.dialogOpen })) 'the question did not close on Esc'
  Wait-Idle 1500
  Assert-Check 'cancel-keeps' ((Get-UntrackState $Repo) -eq $untouched) "after Esc: $untouched" (Get-UntrackState $Repo)

  Assert-Ready ($null -ne (Wait-Status { param($s) $s.focus -eq 'add and ignore' } 3000)) "the list did not get the keyboard back (focus='$((Get-Status).focus)')"
  Send-AhkKeys $App @('shift+i')
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.dialogOpen })) 'the question did not come a second time'
  for ($i = 0; $i -lt 5 -and (Get-Status).focusLabel -ne 'Ignore and untrack'; $i++) { Send-AhkKeys $App @('tab') }
  Assert-Ready ((Get-Status).focusLabel -eq 'Ignore and untrack') "Tab did not reach the button (focus on '$((Get-Status).focusLabel)')"
  Send-AhkKeys $App @('enter')
  $done = {
    (Get-IndexText $Repo 'a.txt') -eq '<not in index>' -and (Get-FixtureFile $Repo '.gitignore') -ne '<no file>'
  }
  [void](Wait-Status { & $done } 10000)
  $ok = (& $done) -and (Get-FixtureFile $Repo 'a.txt') -eq 'on disk' -and (Get-FixtureFile $Repo '.gitignore') -match 'a\.txt'
  Assert-Check 'confirm-does' $ok 'a.txt untracked, named in .gitignore, on disk as before' (Get-UntrackState $Repo)
}
