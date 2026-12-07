# Live: Directories `gi` from the list focuses the filter (bugs.md).

function Run-Case {
  param(
    [System.Diagnostics.Process]$App,
    [IntPtr]$Hwnd,
    [System.Windows.Automation.AutomationElement]$Root
  )

  Send-AhkKeys $App @('alt+6', 'enter')
  Wait-Idle 800
  Wait-InteractiveMode 'repos'

  # Arrow-down / Tab leave the filter for the list (dirs_view _filterKey).
  Send-AhkKeys $App @('down')
  Wait-Idle 400
  $afterLeave = Read-InteractiveStatus
  if ($afterLeave.focus -eq 'dirs filter') {
    Send-AhkKeys $App @('tab')
    Wait-Idle 400
    $afterLeave = Read-InteractiveStatus
  }
  Assert-True ($afterLeave.focus -ne 'dirs filter') (
    "expected to leave the filter, still focus='$($afterLeave.focus)'")

  Send-AhkKeys $App @('gi')
  Wait-InteractiveFocus 'dirs filter'

  Send-AhkKeys $App @('down')
  Wait-Idle 300
  if ((Read-InteractiveStatus).focus -eq 'dirs filter') {
    Send-AhkKeys $App @('tab')
    Wait-Idle 300
  }
  Send-AhkKeys $App @('gi')
  Wait-InteractiveFocus 'dirs filter'
}
