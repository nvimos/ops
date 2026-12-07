# Live: Escape after Shift+C leaves labelled focus so Alt+] still switches modes (bugs.md).

function Run-Case {
  param(
    [System.Diagnostics.Process]$App,
    [IntPtr]$Hwnd,
    [System.Windows.Automation.AutomationElement]$Root
  )

  Send-AhkKeys $App @('alt+2', 'enter')
  Wait-Idle 800
  Wait-InteractiveMode 'changes'

  Send-AhkKeys $App @('shift+c', 'escape', 'escape', 'alt+]')
  Wait-InteractiveMode 'addIgnore'
}
