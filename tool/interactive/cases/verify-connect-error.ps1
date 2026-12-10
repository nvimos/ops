# Verify: TASK-241, an address nobody listens on. The start screen over Repos takes the address,
# says on screen that no Neovim answers, and a recent entry still reopens the folder that was open.

$CaseInfo = @{
  task       = 'TASK-241'
  proposal   = ''
  label      = 'a dead address says so; Recent reopens'
  box        = 'an address nobody listens on: the error shows, a recent entry reopens the old repo'
  did        = 'Repos: Esc to the start screen, Tab to the address, ctrl+a, typed 127.0.0.1:1, Enter; Esc, Enter on the recent entry'
  expected   = 'the screen says "no Neovim listening on 127.0.0.1:1"; Enter on Recent opens the folder again with main'
  checks     = @('error-shown', 'reopened')
  notCovered = 'a remote address and its unencrypted badge; Retry; starting a Neovim from the screen; a Neovim backend'
  keep       = 'keep: the error is the only thing a person sees when the address is wrong, and reopening the recent entry is the way back'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'connect error'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  Send-AhkKeys $App @('alt+6')
  Wait-InteractiveMode 'repos'
  Wait-Idle 800

  # Repos, then Esc: the start screen takes the list's place.
  for ($try = 0; $try -lt 3 -and (Get-Status).focus -ne 'recent list'; $try++) {
    Send-AhkKeys $App @('escape')
    [void](Wait-Status { param($s) $s.focus -eq 'recent list' } 2000)
  }
  Assert-Ready ((Get-Status).focus -eq 'recent list') "the start screen did not take the keyboard (focus '$((Get-Status).focus)')"

  $onAddress = $false
  for ($try = 0; $try -lt 12; $try++) {
    if ((Get-Status).focus -eq 'nvim address') { $onAddress = $true; break }
    Send-AhkKeys $App @('tab')
  }
  Assert-Ready $onAddress "the address field never got the keyboard (focus '$((Get-Status).focus)')"

  Send-AhkKeys $App @('ctrl+a', 'type:127.0.0.1:1', 'enter')
  $s = Wait-Status { param($s) @($s.texts | Where-Object { $_ -like 'no Neovim listening*' }).Count -gt 0 } 15000
  Assert-Check 'error-shown' ($null -ne $s) 'the screen says no Neovim is listening on 127.0.0.1:1' "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'error'

  # Esc from the field goes back to Recent; Enter opens the only entry, the folder opened at start.
  Send-AhkKeys $App @('escape')
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.focus -eq 'recent list' } 4000)) 'Esc did not bring the Recent list back'
  Send-AhkKeys $App @('enter')
  $s = Wait-Status { param($s) $s.statusRead -and $s.branch -eq 'main' } 15000
  Assert-Check 'reopened' ($null -ne $s) 'the recent entry reopened the folder on main' "statusRead=$($s.statusRead) branch='$((Get-Status).branch)' texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'reopened'
}
