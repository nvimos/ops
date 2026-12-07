# The visual pass, print-true: the built app in a real window, one PNG per mode.
#
# `make test-widgets` (tool/visual_pass_test.dart) is the cheap pass: no build, no window, a widget
# test that draws the app's own widgets with flutter test's fonts. This is its counterpart for the
# few things only the real window has: the real fonts, the title bar, the window chrome, the exe's
# own icon. It starts the Debug build, walks the modes with Alt+<n> and Enter (as a person does),
# and saves the window - PrintWindow, so an overlapped window still captures whole - to out/visual.
#
# It needs `make dev` first, and it takes the keyboard for about ten seconds, so it is not part of
# `make test` or `make test-widgets`.

param(
  # The exe to run. Default: this checkout's Debug build.
  [string]$Exe = (Join-Path (Split-Path -Parent $PSScriptRoot) 'build\windows\x64\runner\Debug\ops.exe'),
  # Where the PNGs go; relative to the checkout.
  [string]$Out = 'out/visual',
  # The modes to walk, as the digits of Alt+1..9 in rail order: 1 Pull request, 2 Changes,
  # 3 Add and Ignore, 4 History, 5 Tasks, 6 Repos, 7 Settings, 8 Log, 9 Help. Empty: only the
  # window as it opens. The walk sends real keys to the real window, so it needs the app to keep the
  # keyboard; from a background shell the keys can go nowhere, and the script warns when two shots
  # come out the same.
  [string]$Modes = '',
  # How long the app may take to show its window.
  [int]$TimeoutSeconds = 40
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Exe)) {
  throw "no $Exe - run `make dev` first, or pass -Exe with another build"
}
$Exe = (Resolve-Path -LiteralPath $Exe).Path
$shots = Join-Path (Split-Path -Parent $PSScriptRoot) $Out
New-Item -ItemType Directory -Force -Path $shots | Out-Null

Add-Type -AssemblyName System.Drawing

Add-Type @'
using System;
using System.Runtime.InteropServices;
public class OpsWindow {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
}
'@

function Send-Key([byte]$vk) {
  [OpsWindow]::keybd_event($vk, 0, 0, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 60
  [OpsWindow]::keybd_event($vk, 0, 2, [UIntPtr]::Zero)
  Start-Sleep -Milliseconds 120
}

# Alt+<digit>, then Enter: the digit puts the keyboard on the mode rail, Enter goes into the mode,
# and a mode loads what it shows only once it has the keyboard.
function Open-Mode([int]$digit) {
  [OpsWindow]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)   # Alt down
  Send-Key ([byte](0x30 + $digit))
  [OpsWindow]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)   # Alt up
  Start-Sleep -Milliseconds 300
  Send-Key 0x0D                                           # Enter
  Start-Sleep -Milliseconds 1500
}

function Save-Window([IntPtr]$hwnd, [string]$path) {
  $rect = New-Object OpsWindow+RECT
  if (-not [OpsWindow]::GetWindowRect($hwnd, [ref]$rect)) { throw 'GetWindowRect failed' }
  $w = $rect.Right - $rect.Left
  $h = $rect.Bottom - $rect.Top
  if ($w -le 0 -or $h -le 0) { throw "the window has no size ($w x $h)" }
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  try {
    # 2 = PW_RENDERFULLCONTENT: capture what the app draws, even where it is overlapped.
    if (-not [OpsWindow]::PrintWindow($hwnd, $hdc, 2)) { throw 'PrintWindow failed' }
  } finally {
    $g.ReleaseHdc($hdc)
    $g.Dispose()
  }
  try {
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  } finally {
    $bmp.Dispose()
  }
  Write-Host "shot $path ($w x $h)"
}

$app = Start-Process -FilePath $Exe -WorkingDirectory (Split-Path -Parent $Exe) -PassThru
try {
  $hwnd = [IntPtr]::Zero
  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  while ((Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 250
    $app.Refresh()
    if ($app.HasExited) { throw "the app exited (code $($app.ExitCode)) before showing a window" }
    $hwnd = $app.MainWindowHandle
    if ($hwnd -ne [IntPtr]::Zero) { break }
  }
  if ($hwnd -eq [IntPtr]::Zero) { throw "no window after $TimeoutSeconds s" }

  [void][OpsWindow]::ShowWindow($hwnd, 9) # SW_RESTORE
  # It takes the keyboard, so Alt+<n> lands in it: a key sent to a window that is not in front goes
  # nowhere. AppActivate reaches further than SetForegroundWindow when the shell already has focus.
  [void][OpsWindow]::SetForegroundWindow($hwnd)
  try {
    Add-Type -AssemblyName Microsoft.VisualBasic
    [Microsoft.VisualBasic.Interaction]::AppActivate($app.Id) | Out-Null
  } catch {
    Write-Host "AppActivate: $($_.Exception.Message)"
  }
  Start-Sleep -Milliseconds 1200

  $i = 0
  # The window as it opens, before any key: proof the capture works even if the walk below cannot.
  Save-Window $hwnd (Join-Path $shots 'live-00-open.png')
  $previous = (Get-Item (Join-Path $shots 'live-00-open.png')).Length

  $list = @($Modes -split '[,\s]+' | Where-Object { $_ } | ForEach-Object { [int]$_ })
  foreach ($mode in $list) {
    $i++
    Open-Mode $mode
    $path = Join-Path $shots ('live-{0:00}-mode{1}.png' -f $i, $mode)
    Save-Window $hwnd $path
    $size = (Get-Item $path).Length
    if ($size -eq $previous) {
      Write-Warning ("mode $mode looks like the shot before it: the keys did not reach the window. " +
        "Run this from a console with the app in front, or click the modes by hand and capture again.")
    }
    $previous = $size
  }
} finally {
  if (-not $app.HasExited) {
    [void][OpsWindow]::PostMessage($app.MainWindowHandle, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) # WM_CLOSE
    if (-not $app.WaitForExit(5000)) { $app.Kill() }
  }
}
