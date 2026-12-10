# Verify: TASK-210, a tooltip on a control at the top of the window. The harness moves the real
# pointer onto the Settings Files tab and waits for the bubble's words.

$CaseInfo = @{
  task       = 'TASK-210'
  proposal   = ''
  label      = 'a tooltip appears on hover'
  box        = 'a control at the top of the window: the tooltip shows below the pointer, clear of it'
  did        = 'Settings, moved the pointer onto the Files tab'
  expected   = 'the tooltip "Delete, confirm, and the PDF preview." appears'
  checks     = @('shown')
  notCovered = 'the 8 px distance and the below-the-pointer placement (judged by the screenshot); pointer sizes 1, 6 and 15; a fixed number in Settings; a Neovim backend'
  keep       = 'keep: the hover path is separate from the keyboard, and the tooltip may be the only explanation of an icon'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'tooltip'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $root = Get-UiaRoot $App.MainWindowHandle
  Send-AhkKeys $App @('alt+7')
  Wait-InteractiveMode 'settings'
  Wait-Idle 500
  Move-Uia $App $root 'Files'
  $s = Wait-Status { param($s) @($s.texts) -contains 'Delete, confirm, and the PDF preview.' } 5000
  Assert-Check 'shown' ($null -ne $s) 'the tooltip words are on screen' "texts=$(@((Get-Status).texts) -join ' | ')"
  Save-Shot $App 'tooltip'
}
