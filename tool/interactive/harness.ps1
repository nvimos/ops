# Shared helpers for tool/interactive/cases/*.ps1 — real HWND, SendInput, light UIA checks.
# Dot-sourced by run.ps1; cases call these. Same key path as tool/shots_live.ps1.

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName Microsoft.VisualBasic

if (-not ('OpsInteractive' -as [type])) {
  Add-Type @'
using System;
using System.Runtime.InteropServices;
public class OpsInteractive {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr wParam, IntPtr lParam);
  [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vKey);
}
'@
}

function Wait-Idle([int]$ms = 200) {
  Start-Sleep -Milliseconds $ms
}

function Send-Vk([byte]$vk, [int]$downMs = 50, [int]$afterMs = 80) {
  [OpsInteractive]::keybd_event($vk, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds $downMs
  [OpsInteractive]::keybd_event($vk, 0, 2, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds $afterMs
}

function Send-ModChord([byte[]]$mods, [byte]$vk) {
  foreach ($m in $mods) {
    [OpsInteractive]::keybd_event($m, 0, 0, [UIntPtr]::Zero)
  }
  Start-Sleep -Milliseconds 40
  Send-Vk $vk 40 60
  [void][Array]::Reverse($mods)
  foreach ($m in $mods) {
    [OpsInteractive]::keybd_event($m, 0, 2, [UIntPtr]::Zero)
  }
  Start-Sleep -Milliseconds 120
}

# VK codes: Alt 0x12, Shift 0x10, Ctrl 0x11, Enter 0x0D, Escape 0x1B, Down 0x28
# Digits 0x30+n, letters 'A'=0x41…
function Send-AltDigit([int]$digit) {
  if ($digit -lt 1 -or $digit -gt 9) { throw "digit $digit" }
  Send-ModChord @([byte]0x12) ([byte](0x30 + $digit))
}

function Send-Enter { Send-Vk 0x0D 40 100 }
function Send-Escape { Send-Vk 0x1B 40 150 }
function Send-Down([int]$n = 1) {
  for ($i = 0; $i -lt $n; $i++) { Send-Vk 0x28 40 100 }
}

function Open-Mode([int]$digit) {
  # Alt+N lands on the rail; Enter enters the mode (loads what it shows).
  Send-AltDigit $digit
  Wait-Idle 250
  Send-Enter
  Wait-Idle 1200
}

function Send-ShiftKey([byte]$vk) {
  Send-ModChord @([byte]0x10) $vk
}

function Send-Text([string]$text) {
  # Unicode via clipboard paste would also work; char-by-char is fine for short markers.
  foreach ($ch in $text.ToCharArray()) {
    $vk = [byte][char]::ToUpperInvariant($ch)
    if ($vk -lt 0x41 -or $vk -gt 0x5A) { throw "Send-Text only A–Z for now, got '$ch'" }
    Send-Vk $vk 30 40
  }
}

function Activate-App([System.Diagnostics.Process]$app) {
  $hwnd = $app.MainWindowHandle
  if ($hwnd -eq [IntPtr]::Zero) { throw 'no MainWindowHandle' }
  [void][OpsInteractive]::ShowWindow($hwnd, 9)
  [void][OpsInteractive]::SetForegroundWindow($hwnd)
  try {
    [Microsoft.VisualBasic.Interaction]::AppActivate($app.Id) | Out-Null
  } catch {
    Write-Host "  AppActivate: $($_.Exception.Message)"
  }
  Wait-Idle 400
  return $hwnd
}

function Get-UiaRoot([IntPtr]$hwnd) {
  return [System.Windows.Automation.AutomationElement]::FromHandle($hwnd)
}

function Find-UiaText([System.Windows.Automation.AutomationElement]$root, [string]$text, [int]$waitMs = 4000) {
  $deadline = (Get-Date).AddMilliseconds($waitMs)
  $exact = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::NameProperty, $text)
  while ((Get-Date) -lt $deadline) {
    $el = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $exact)
    if ($null -ne $el) { return $el }
    # Flutter often exposes typed field text only via ValuePattern, or as a Name substring.
    $all = $root.FindAll(
      [System.Windows.Automation.TreeScope]::Descendants,
      [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($node in $all) {
      $name = [string]$node.Current.Name
      if ($name -and $name.Contains($text)) { return $node }
      try {
        $vp = $node.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
        if ($null -ne $vp -and [string]$vp.Current.Value -and $vp.Current.Value.Contains($text)) {
          return $node
        }
      } catch {}
    }
    Start-Sleep -Milliseconds 150
  }
  return $null
}

function Test-UiaContains([System.Windows.Automation.AutomationElement]$root, [string]$text, [int]$waitMs = 4000) {
  return $null -ne (Find-UiaText $root $text $waitMs)
}

function Get-FocusedName {
  $el = [System.Windows.Automation.AutomationElement]::FocusedElement
  if ($null -eq $el) { return '' }
  return [string]$el.Current.Name
}

function Get-FocusedControlType {
  $el = [System.Windows.Automation.AutomationElement]::FocusedElement
  if ($null -eq $el) { return $null }
  return $el.Current.ControlType
}

function Assert-True([bool]$cond, [string]$why) {
  if (-not $cond) { throw $why }
}

function Get-AutoHotkey {
  $candidates = @(
    'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe',
    'C:\Program Files\AutoHotkey\v2\AutoHotkey.exe'
  )
  foreach ($c in $candidates) {
    if (Test-Path -LiteralPath $c) { return $c }
  }
  throw 'AutoHotkey v2 not found (expected under C:\Program Files\AutoHotkey\v2\)'
}

# Tokens: alt+6 enter down gi shift+c escape alt+] …
function Send-AhkKeys([System.Diagnostics.Process]$app, [string[]]$tokens) {
  Assert-CaseTimeLeft
  $ahk = Get-AutoHotkey
  $script = Join-Path $PSScriptRoot 'ahk\keys.ahk'
  # Call operator keeps args as separate argv (Start-Process ArgumentList quoting is messy).
  $output = & $ahk $script "$($app.Id)" @tokens 2>&1
  if ($LASTEXITCODE -ne 0) {
    throw "ahk keys failed (exit $LASTEXITCODE): $($tokens -join ' ') $output"
  }
  Wait-Idle 200
  Assert-CaseTimeLeft
}

function Write-CaseResult([string]$name, [bool]$ok, [int]$ms = -1, [string]$detail = '') {
  $mark = if ($ok) { 'pass' } else { 'FAIL' }
  $time = if ($ms -ge 0) { '{0,5}ms' -f $ms } else { '     ' }
  if ($detail) {
    Write-Host ("{0,-6} {1} {2} — {3}" -f $mark, $time, $name, $detail)
  } else {
    Write-Host ("{0,-6} {1} {2}" -f $mark, $time, $name)
  }
}

# Status file written by lib/ui/interactive_probe.dart when OPS_INTERACTIVE=1.
$global:InteractiveStatusPath = $env:OPS_INTERACTIVE_STATUS
if (-not $global:InteractiveStatusPath) {
  $global:InteractiveStatusPath = Join-Path $env:TEMP 'nvimos-interactive-status.json'
}

function Read-InteractiveStatus {
  if (-not (Test-Path -LiteralPath $global:InteractiveStatusPath)) {
    return @{ focus = ''; mode = ''; ms = 0 }
  }
  try {
    return Get-Content -LiteralPath $global:InteractiveStatusPath -Raw | ConvertFrom-Json
  } catch {
    return @{ focus = ''; mode = ''; ms = 0 }
  }
}

# Per-case deadline (set by run.ps1). Must be $global: — harness is dot-sourced, so $script:
# in these functions is harness.ps1's scope, not run.ps1's.
$global:InteractiveCaseDeadline = $null
$global:InteractiveCaseTimeoutSeconds = 20

function Assert-CaseTimeLeft {
  if ($null -eq $global:InteractiveCaseDeadline) { return }
  if ((Get-Date) -gt $global:InteractiveCaseDeadline) {
    throw "case timed out after $($global:InteractiveCaseTimeoutSeconds)s"
  }
}

function Get-CaseWaitMs([int]$wantMs) {
  Assert-CaseTimeLeft
  if ($null -eq $global:InteractiveCaseDeadline) { return $wantMs }
  $left = [int]($global:InteractiveCaseDeadline - (Get-Date)).TotalMilliseconds
  if ($left -le 0) { throw "case timed out after $($global:InteractiveCaseTimeoutSeconds)s" }
  if ($left -lt $wantMs) { return $left }
  return $wantMs
}

function Wait-InteractiveMode([string]$mode, [int]$waitMs = 8000) {
  $budget = Get-CaseWaitMs $waitMs
  $deadline = (Get-Date).AddMilliseconds($budget)
  while ((Get-Date) -lt $deadline) {
    Assert-CaseTimeLeft
    $s = Read-InteractiveStatus
    if ($s.mode -eq $mode) { return }
    Start-Sleep -Milliseconds 100
  }
  $s = Read-InteractiveStatus
  throw "mode '$mode' not reached (status mode='$($s.mode)' focus='$($s.focus)')"
}

function Wait-InteractiveFocus([string]$focus, [int]$waitMs = 5000) {
  $budget = Get-CaseWaitMs $waitMs
  $deadline = (Get-Date).AddMilliseconds($budget)
  while ((Get-Date) -lt $deadline) {
    Assert-CaseTimeLeft
    $s = Read-InteractiveStatus
    if ($s.focus -eq $focus) { return }
    Start-Sleep -Milliseconds 80
  }
  $s = Read-InteractiveStatus
  throw "focus '$focus' not reached (status mode='$($s.mode)' focus='$($s.focus)')"
}

# The command file InteractiveProbe polls (set by run.ps1); the status field `done` answers it.
$global:InteractiveCommandPath = $env:OPS_INTERACTIVE_COMMAND
$global:InteractiveCommandId = 0

# Soft reset between cases: same process and folder, back to Pull request with the shell's keyboard.
# Waits for the app to say so; the first call also waits for the project to be open.
function Invoke-InteractiveReset([int]$waitMs = 15000) {
  $global:InteractiveCommandId++
  $id = $global:InteractiveCommandId
  # Written aside and moved, so the app never reads half a file.
  $tmp = "$($global:InteractiveCommandPath).tmp"
  Set-Content -LiteralPath $tmp -Value (@{ op = 'reset'; id = $id } | ConvertTo-Json -Compress)
  # The move fails while the app is reading the old file: try again for a moment.
  for ($try = 1; ; $try++) {
    try {
      Move-Item -LiteralPath $tmp -Destination $global:InteractiveCommandPath -Force
      break
    } catch {
      if ($try -ge 10) { throw }
      Start-Sleep -Milliseconds 50
    }
  }
  $deadline = (Get-Date).AddMilliseconds($waitMs)
  while ((Get-Date) -lt $deadline) {
    $s = Read-InteractiveStatus
    if ($s.done -eq $id -and $s.mode -eq 'pullRequest' -and $s.focus -eq 'shell') { return }
    Start-Sleep -Milliseconds 100
  }
  $s = Read-InteractiveStatus
  throw "reset $id not done in ${waitMs}ms (done=$($s.done) mode='$($s.mode)' focus='$($s.focus)' error='$($s.error)')"
}
