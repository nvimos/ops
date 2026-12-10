# Verify: TASK-242, "a commit message accepts `?`". `?` is the Help key everywhere else, so a real
# Shift key press in the commit field is what has to be proven. Stages and commits on the way.

$CaseInfo = @{
  task       = 'TASK-242'
  proposal   = 'ops-polish-2026'
  label      = 'a commit message accepts `?`'
  box        = 'a commit message accepts `?`'
  did        = 'Changes: `t` on the changed file, `cc`, typed why? key by key, Ctrl+Enter'
  expected   = 'a.txt staged; the field reads why? and Help does not open; a commit with the subject why? holds the change'
  checks     = @('staged', 'typed', 'committed')
  notCovered = 'the other boxes of TASK-242 (`?` and `/` in the search fields); the larger message window; the Commit button; other keyboard layouts than the one active during the run; a Neovim backend'
  keep       = 'keep: stage and commit end to end with real keys, and `?` depends on the keyboard layout, which widget tests only imitate'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'a.txt' 'committed'
  Invoke-Git $Repo add a.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  Set-FixtureFile $Repo 'a.txt' 'my change'
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  Assert-Ready (-not (Invoke-Git $Repo diff --cached --name-only)) 'the fixture has something staged already'

  Enter-Mode $App 2 'changes' 'changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.files | Where-Object { $_.path -eq 'a.txt' -and $_.unstaged }).Count })) 'a.txt never showed as changed'
  Wait-Idle 800
  Send-AhkKeys $App @('t')
  [void](Wait-Status { (Invoke-Git $Repo diff --cached --name-only) -eq 'a.txt' })
  $cached = Invoke-Git $Repo diff --cached --name-only
  Assert-Ready ($cached -ne '') 'after `t` nothing is staged: the key may not have reached the list'
  Assert-Check 'staged' ($cached -eq 'a.txt') 'a.txt in the index' "staged: '$cached'"
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.files | Where-Object { $_.path -eq 'a.txt' -and $_.staged }).Count })) 'the app never showed a.txt as staged'
  Wait-Idle 500

  Send-AhkKeys $App @('c', 'c')
  Wait-InteractiveFocus 'commit message'
  Send-AhkKeys $App @('type:why?')
  [void](Wait-Status { param($s) $s.input -eq 'why?' -or $s.mode -eq 'help' } 5000)
  $s = Get-Status
  Assert-Ready ($s.mode -eq 'help' -or $s.input -ne '') 'nothing arrived in the field'
  Assert-Check 'typed' ($s.mode -eq 'changes' -and $s.focus -eq 'commit message' -and $s.input -eq 'why?') `
    'the field reads why?, the mode is still Changes' "field='$($s.input)' mode='$($s.mode)' focus='$($s.focus)'"
  Save-Shot $App 'message'

  Send-AhkKeys $App @('ctrl+enter')
  [void](Wait-Status { (Invoke-Git $Repo log -1 '--format=%s') -ne 'start' } 10000)
  $subject = Invoke-Git $Repo log -1 '--format=%s'
  $left = Invoke-Git $Repo status --porcelain
  $committed = Invoke-Git $Repo show 'HEAD:a.txt'
  Assert-Check 'committed' ($subject -eq 'why?' -and $committed -eq 'my change' -and -not $left) `
    'HEAD is why? with the change, the tree clean' "subject='$subject' HEAD:a.txt='$committed' status='$left'"
  Save-Shot $App 'committed'
}
