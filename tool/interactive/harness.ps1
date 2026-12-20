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
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ScreenToClient(IntPtr h, ref POINT p);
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

# The test window keeps out of the user's way (the user, 2026-12-10): small, in the bottom right
# corner of the primary screen's work area. Size in logical pixels, scaled by the window's DPI;
# the app's own minimum width (468) still applies. $env:VERIFY_WINDOW = 'normal' leaves it as the
# app opened it, for a case that needs the room.
function Set-CaseWindowCorner([System.Diagnostics.Process]$app, [int]$width = 560, [int]$height = 480) {
  if ($env:VERIFY_WINDOW -eq 'normal') { return }
  $hwnd = $app.MainWindowHandle
  if ($hwnd -eq [IntPtr]::Zero) { return }
  Add-Type -AssemblyName System.Windows.Forms
  $area = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
  $dpi = [OpsInteractive]::GetDpiForWindow($hwnd)
  $scale = if ($dpi) { $dpi / 96.0 } else { 1.0 }
  $w = [int]($width * $scale); $h = [int]($height * $scale)
  # SWP_NOZORDER | SWP_NOACTIVATE
  [void][OpsInteractive]::SetWindowPos($hwnd, [IntPtr]::Zero, $area.Right - $w, $area.Bottom - $h, $w, $h, 0x0014)
}

function Activate-App([System.Diagnostics.Process]$app) {
  $hwnd = $app.MainWindowHandle
  if ($hwnd -eq [IntPtr]::Zero) { throw 'no MainWindowHandle' }  [void][OpsInteractive]::ShowWindow($hwnd, 9)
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

# An element by its accessible name: exact first, then a name that contains it (a tappable row's
# semantics often joins its label and hint). The probe forces Flutter's semantics bridge, so these
# are in the UIA tree; hidden modes are not.
function Find-UiaElement([System.Windows.Automation.AutomationElement]$root, [string]$name, [int]$waitMs = 4000) {
  $deadline = (Get-Date).AddMilliseconds($waitMs)
  $exact = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::NameProperty, $name)
  while ((Get-Date) -lt $deadline) {
    $el = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $exact)
    if ($null -ne $el) { return $el }
    $all = $root.FindAll(
      [System.Windows.Automation.TreeScope]::Descendants,
      [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($node in $all) {
      $n = [string]$node.Current.Name
      if ($n -and $n.Contains($name)) { return $node }
    }
    Start-Sleep -Milliseconds 120
  }
  return $null
}

# A screen rectangle's centre as client coordinates of the app's window: what the mouse tokens use.
function ConvertTo-ClientPoint([System.Diagnostics.Process]$app, $rect, [int]$dx = 0, [int]$dy = 0) {
  $p = New-Object OpsInteractive+POINT
  $p.X = [int]($rect.Left + $rect.Width / 2) + $dx
  $p.Y = [int]($rect.Top + $rect.Height / 2) + $dy
  if (-not [OpsInteractive]::ScreenToClient($app.MainWindowHandle, [ref]$p)) { throw 'ScreenToClient failed' }
  return $p
}

# A word on screen from the probe's boxes: exact first, then the first box that contains it. When
# two words share a name (a sidebar entry and a rail item), -Rightmost picks the larger x.
function Find-StatusBox($status, [string]$name, [switch]$Rightmost) {
  $boxes = @($status.boxes)
  $exact = @($boxes | Where-Object { [string]::Equals([string]$_.t, $name, [StringComparison]::Ordinal) })
  $hits = if ($exact.Count -gt 0) { $exact } else {
    @($boxes | Where-Object { ([string]$_.t).IndexOf($name, [StringComparison]::Ordinal) -ge 0 })
  }
  if ($hits.Count -eq 0) { return $null }
  if ($Rightmost) { return ($hits | Sort-Object { [double]$_.x } -Descending | Select-Object -First 1) }
  return $hits[0]
}

# A box's centre as client coordinates of the app's window: logical pixels times the device ratio.
function Get-StatusBoxPoint($status, $box, [int]$dx = 0, [int]$dy = 0) {
  $ratio = [double]$status.dpr
  $p = New-Object OpsInteractive+POINT
  $p.X = [int](([double]$box.x + [double]$box.w / 2) * $ratio) + $dx
  $p.Y = [int](([double]$box.y + [double]$box.h / 2) * $ratio) + $dy
  return $p
}

# Wait for a word's box, then click it. Fallback: the UIA tree (an older build or a native control).
function Click-StatusBox([System.Diagnostics.Process]$app, [string]$name, [switch]$Rightmost, [int]$waitMs = 4000) {
  $deadline = (Get-Date).AddMilliseconds($waitMs)
  $last = $null
  while ((Get-Date) -lt $deadline) {
    $s = Read-InteractiveStatus
    $last = $s
    $box = Find-StatusBox $s $name -Rightmost:$Rightmost
    if ($null -ne $box) {
      $p = Get-StatusBoxPoint $s $box
      Send-AhkKeys $app @("click:$($p.X),$($p.Y)")
      Wait-Idle 500
      return
    }
    Start-Sleep -Milliseconds 120
  }
  $words = if ($null -eq $last) { 'no status' } else { @($last.boxes | ForEach-Object { [string]$_.t }) -join ' | ' }
  throw "no on-screen word '$name' (have: $words)"
}

# The matches for a name, rightmost first: a sidebar entry ("Changes") shares its word with a mode
# rail item, and the sidebar sits right of the rail.
function Find-UiaRightmost([System.Windows.Automation.AutomationElement]$root, [string]$name, [int]$waitMs = 4000) {
  $deadline = (Get-Date).AddMilliseconds($waitMs)
  while ((Get-Date) -lt $deadline) {
    $all = $root.FindAll(
      [System.Windows.Automation.TreeScope]::Descendants,
      [System.Windows.Automation.Condition]::TrueCondition)
    $hits = @($all | Where-Object {
        $n = [string]$_.Current.Name
        $n -and $n.Contains($name) -and $_.Current.BoundingRectangle.Width -gt 0
      } | Sort-Object { $_.Current.BoundingRectangle.Left } -Descending)
    if ($hits.Count -gt 0) { return $hits[0] }
    Start-Sleep -Milliseconds 120
  }
  return $null
}

# Click the control whose word is [name]. The probe's boxes are the source (Flutter does not expose
# them to UIA); the UIA tree is a fallback.
function Click-Uia([System.Diagnostics.Process]$app, [System.Windows.Automation.AutomationElement]$root, [string]$name,
    [int]$waitMs = 4000, [int]$dx = 0, [int]$dy = 0) {
  try { Click-StatusBox $app $name -waitMs $waitMs; return } catch {}
  $el = Find-UiaElement $root $name $waitMs
  if ($null -eq $el) { throw "no on-screen word '$name'" }
  $rect = $el.Current.BoundingRectangle
  if ($rect.Width -le 0 -or $rect.Height -le 0) { throw "word '$name' has no area (${rect})" }
  $p = ConvertTo-ClientPoint $app $rect $dx $dy
  Send-AhkKeys $app @("click:$($p.X),$($p.Y)")
  Wait-Idle 500
}

# Put the pointer on a control and leave it there (a tooltip's hover timer starts).
function Move-Uia([System.Diagnostics.Process]$app, [System.Windows.Automation.AutomationElement]$root, [string]$name,
    [int]$waitMs = 4000) {
  $deadline = (Get-Date).AddMilliseconds($waitMs)
  while ((Get-Date) -lt $deadline) {
    $s = Read-InteractiveStatus
    $box = Find-StatusBox $s $name
    if ($null -ne $box) {
      $p = Get-StatusBoxPoint $s $box
      Send-AhkKeys $app @("move:$($p.X),$($p.Y)")
      Wait-Idle 300
      return
    }
    Start-Sleep -Milliseconds 120
  }
  $el = Find-UiaElement $root $name 1000
  if ($null -eq $el) { throw "no on-screen word '$name'" }
  $p = ConvertTo-ClientPoint $app $el.Current.BoundingRectangle
  Send-AhkKeys $app @("move:$($p.X),$($p.Y)")
  Wait-Idle 300
}

# Click a sidebar entry (or anything whose word also names a rail mode), by its rightmost match.
function Click-UiaRightmost([System.Diagnostics.Process]$app, [System.Windows.Automation.AutomationElement]$root, [string]$name,
    [int]$waitMs = 4000) {
  try { Click-StatusBox $app $name -Rightmost -waitMs $waitMs; return } catch {}
  $el = Find-UiaRightmost $root $name $waitMs
  if ($null -eq $el) { throw "no on-screen word '$name'" }
  $p = ConvertTo-ClientPoint $app $el.Current.BoundingRectangle
  Send-AhkKeys $app @("click:$($p.X),$($p.Y)")
  Wait-Idle 500
}

function RightClick-Uia([System.Diagnostics.Process]$app, [System.Windows.Automation.AutomationElement]$root, [string]$name,
    [int]$waitMs = 4000) {
  try {
    $s = Read-InteractiveStatus
    $box = Find-StatusBox $s $name
    if ($null -ne $box) {
      $p = Get-StatusBoxPoint $s $box
      Send-AhkKeys $app @("rclick:$($p.X),$($p.Y)")
      Wait-Idle 500
      return
    }
  } catch {}
  $el = Find-UiaElement $root $name $waitMs
  if ($null -eq $el) { throw "no on-screen word '$name'" }
  $p = ConvertTo-ClientPoint $app $el.Current.BoundingRectangle
  Send-AhkKeys $app @("rclick:$($p.X),$($p.Y)")
  Wait-Idle 500
}

# Drag from the left of [from] to the right of [to] (one selection across a title and its text).
function Drag-Uia([System.Diagnostics.Process]$app, [System.Windows.Automation.AutomationElement]$root,
    [string]$from, [string]$to) {
  $deadline = (Get-Date).AddMilliseconds(4000)
  while ((Get-Date) -lt $deadline) {
    $s = Read-InteractiveStatus
    $a = Find-StatusBox $s $from
    $b = Find-StatusBox $s $to
    if ($null -ne $a -and $null -ne $b) {
      $ratio = [double]$s.dpr
      $x1 = [int](([double]$a.x + 2) * $ratio)
      $y1 = [int](([double]$a.y + [double]$a.h / 2) * $ratio)
      $x2 = [int](([double]$b.x + [double]$b.w - 2) * $ratio)
      $y2 = [int](([double]$b.y + [double]$b.h / 2) * $ratio)
      Send-AhkKeys $app @("drag:$x1,$y1,$x2,$y2")
      Wait-Idle 400
      return
    }
    Start-Sleep -Milliseconds 120
  }
  throw "no on-screen words '$from' and '$to'"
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

# Tokens: alt+6 enter down gi shift+c escape alt+] type:why? …
function Send-AhkKeys([System.Diagnostics.Process]$app, [string[]]$tokens) {
  Assert-CaseTimeLeft
  for ($try = 1; ; $try++) {
    $start = [System.Diagnostics.ProcessStartInfo]::new((Get-AutoHotkey))
    # /ErrorStdOut: a script error is text here, not a dialog that waits for someone.
    $start.ArgumentList.Add('/ErrorStdOut')
    $start.ArgumentList.Add((Join-Path $PSScriptRoot 'ahk\keys.ahk'))
    $start.ArgumentList.Add("$($app.Id)")
    foreach ($t in $tokens) { $start.ArgumentList.Add($t) }
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $keys = [System.Diagnostics.Process]::Start($start)
    if (-not $keys.WaitForExit(20000)) {
      $keys.Kill()
      throw "ahk keys hung: $($tokens -join ' ')"
    }
    if ($keys.ExitCode -eq 0) {
      Wait-Idle 200
      Assert-CaseTimeLeft
      return
    }
    $output = $keys.StandardOutput.ReadToEnd() + $keys.StandardError.ReadToEnd()
    # A window coming to the front can miss the activation by a moment (seen in unattended runs).
    # Only when no key was sent yet: bring it up once more and retry. A loss halfway is an error, or
    # the retry would send the first keys twice (DeepSeek's review, 2026-12-10).
    if ($try -lt 2 -and $output -match 'nothing sent yet|WinWaitActive failed') {
      Activate-App $app | Out-Null
      Wait-Idle 400
      Assert-CaseTimeLeft
      continue
    }
    throw "ahk keys failed (exit $($keys.ExitCode)): $($tokens -join ' ') $output"
  }
}

# One result line, the same layout for plain and verify cases, made to be split on whitespace into
# six fields (PowerShell: -split '\s+', 6): verdict, time, task, proposal, case, detail.
# - verdict, time, task, proposal and case are one token each: spaces in a verdict become -, a
#   missing time, task or proposal is -
# - the detail is the rest of the line (free text, newlines folded), absent when there is none
# - columns are padded to the longest value of the run ($global:CaseWidths, set by run.ps1) so the
#   lines also read as a table; the time is right-aligned, its ms in one column
function Format-CaseLine([string]$verdict, [int]$ms, [string]$task, [string]$proposal, [string]$name,
    [string]$detail = '') {
  $w = $global:CaseWidths
  $time = if ($ms -ge 0) { "${ms}ms" } else { '-' }
  $cells = @(
    # Left-aligned, unlike the time: a line starts with its first token, no leading blank field.
    ($verdict -replace '\s+', '-').PadRight(13)
    $time.PadLeft(8)
    (Get-Token $task).PadRight([int]$w.task)
    (Get-Token $proposal).PadRight([int]$w.proposal)
    $name.PadRight([int]$w.name)
    ($detail -replace '\s*\r?\n\s*', ' ')
  )
  return ($cells -join ' ').TrimEnd()
}

function Get-Token([string]$text) { if ($text) { return ($text -replace '\s+', '-') } else { return '-' } }

function Write-CaseResult([string]$name, [bool]$ok, [int]$ms = -1, [string]$detail = '') {
  $verdict = if ($ok) { 'passed' } else { 'failed' }
  Write-Host (Format-CaseLine $verdict $ms '' '' $name $detail)
  if ($ms -ge 0) {
    $result = if ($ok) { 'pass' } else { 'fail' }
    try { & dart (Join-Path $PSScriptRoot '../test_times.dart') record-interactive "case=$name" "ms=$ms" "result=$result" 2>$null } catch { }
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

# Verify cases (cases/verify-*.ps1) ----------------------------------------------------------------

# The status fields they read; the app writes its own number (lib/ui/interactive_snapshot.dart).
$global:InteractiveProbeVersion = 6

# Poll until $test, given the status, says true; the status then, or $null after $waitMs. A status
# that could not be read (no probe field) is never handed to $test.
function Wait-Status([scriptblock]$test, [int]$waitMs = 8000) {
  $waitDeadline = (Get-Date).AddMilliseconds((Get-CaseWaitMs $waitMs))
  while ($true) {
    $waitStatus = Read-InteractiveStatus
    if ($waitStatus.probe -and (& $test $waitStatus)) { return $waitStatus }
    if ((Get-Date) -ge $waitDeadline) { return $null }
    Start-Sleep -Milliseconds 120
  }
}

# The status as it is now, waiting out a half-written file.
function Get-Status {
  $s = Wait-Status { $true } 3000
  Assert-Ready ($null -ne $s) 'the status file could not be read'
  return $s
}

# Alt+<digit>; Enter only when that left the keyboard somewhere else than the mode's pane.
# The rail key can be lost when the window was still coming to the front (seen once in a verify
# run), so it is sent once more before the case is called unable to run.
function Enter-Mode([System.Diagnostics.Process]$app, [int]$digit, [string]$mode, [string]$focus) {
  for ($try = 1; ; $try++) {
    Send-AhkKeys $app @("alt+$digit")
    try {
      Wait-InteractiveMode $mode 5000
      break
    } catch {
      if ($try -ge 2) { throw }
    }
  }
  if ($null -eq (Wait-Status { param($s) $s.focus -eq $focus } 2000)) { Send-AhkKeys $app @('enter') }
  Wait-InteractiveFocus $focus
}

# The window as a PNG in the report's folder (PrintWindow, as tool/shots_live.ps1). A shot that
# fails is not a failed check.
$global:VerifyShotDir = ''
$global:VerifyShotPrefix = ''
$global:VerifyRunNumber = 0
$global:VerifyShots = [System.Collections.Generic.List[string]]::new()

function Save-Shot([System.Diagnostics.Process]$app, [string]$label) {
  if (-not $global:VerifyShotDir) { return }
  try {
    Add-Type -AssemblyName System.Drawing
    if (-not ('OpsShot' -as [type])) {
      Add-Type @'
using System;
using System.Runtime.InteropServices;
public class OpsShot {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
}
'@
    }
    Wait-Idle 400
    $rect = New-Object OpsShot+RECT
    [void][OpsShot]::GetWindowRect($app.MainWindowHandle, [ref]$rect)
    $bmp = New-Object System.Drawing.Bitmap ($rect.Right - $rect.Left), ($rect.Bottom - $rect.Top)
    try {
      $g = [System.Drawing.Graphics]::FromImage($bmp)
      $hdc = $g.GetHdc()
      try { $drawn = [OpsShot]::PrintWindow($app.MainWindowHandle, $hdc, 2) } finally { $g.ReleaseHdc($hdc); $g.Dispose() }
      if (-not $drawn) { throw 'PrintWindow failed' }
      $suffix = if ($global:VerifyRunNumber -gt 0) { "-$($global:VerifyRunNumber)" } else { '' }
      $name = "$($global:VerifyShotPrefix)-$label$suffix.png"
      $bmp.Save((Join-Path $global:VerifyShotDir $name), [System.Drawing.Imaging.ImageFormat]::Png)
      $global:VerifyShots.Add($name)
    } finally {
      $bmp.Dispose()
    }
  } catch {
    Write-Host "  no screenshot '$label': $($_.Exception.Message)"
  }
}
