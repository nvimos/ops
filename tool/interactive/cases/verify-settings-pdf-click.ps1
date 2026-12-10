# Verify: TASK-258, a search result's control works in place. `/` pdf, then click the PDF choice:
# its hint flips from off to on, and back when clicked again.

$CaseInfo = @{
  task       = 'TASK-258'
  proposal   = 'ops-settings-search'
  label      = 'the PDF result works in place'
  box        = '`/` then `pdf` shows only the PDF setting; unticking it there works'
  did        = 'Settings, Files tab, `/` pdf, clicked "Draw the first pages of a PDF" twice'
  expected   = 'the choice turns on, then off, while the search stays'
  checks     = @('turned-on', 'turned-off')
  notCovered = 'the highlight of the matched word; a choice on another tab; a Neovim backend'
  keep       = 'keep: a search result that looks right but does not react is the worst of both'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'settings click'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
}

function Test-Text($Status, [string]$text) { return @($Status.texts) -contains $text }

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $root = Get-UiaRoot $App.MainWindowHandle
  Send-AhkKeys $App @('alt+7')
  Wait-InteractiveMode 'settings'
  Wait-Idle 500
  for ($try = 0; $try -lt 4 -and (Get-Status).focus -ne 'settings tabs'; $try++) {
    if ((Get-Status).focus -eq 'settings') { Send-AhkKeys $App @('shift+tab') } else { Send-AhkKeys $App @('enter') }
    Wait-Idle 300
  }
  Send-AhkKeys $App @('l')
  Assert-Ready ($null -ne (Wait-Status { param($s) Test-Text $s 'CONFIRM' } 4000)) 'the Files tab never showed'
  Send-AhkKeys $App @('type:/', 'type:pdf')
  Assert-Ready ($null -ne (Wait-Status { param($s) Test-Text $s 'DRAW THE FIRST PAGES OF A PDF' } 5000)) 'the PDF setting never showed'

  Click-Uia $App $root 'Draw the first pages of a PDF'
  Assert-Ready ($null -ne (Wait-Status { param($s) (Test-Text $s 'on') -and (Test-Text $s 'DRAW THE FIRST PAGES OF A PDF') } 4000)) 'the choice did not turn on'
  $on = Get-Status
  Assert-Check 'turned-on' (Test-Text $on 'on') 'the hint reads on' "texts=$(@($on.texts) -join ' | ')"
  Save-Shot $App 'on'

  Click-Uia $App $root 'Draw the first pages of a PDF'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts | Where-Object { $_ -like 'off:*' }).Count -gt 0 } 4000)) 'the choice did not turn off'
  $off = Get-Status
  Assert-Check 'turned-off' (@($off.texts | Where-Object { $_ -like 'off:*' }).Count -gt 0) 'the hint reads off again' "texts=$(@($off.texts) -join ' | ')"
  Save-Shot $App 'off'
}
