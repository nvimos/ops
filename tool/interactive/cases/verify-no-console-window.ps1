# Verify: TASK-159, "manual: no console window appears when opening a local folder". The runner opens
# the app on a folder (the command-line way); this case proves two things about that session: ops.exe
# is built so that Explorer opens no console for it (a console-subsystem exe whose manifest says
# consoleAllocationPolicy=detached, windows/runner/CMakeLists.txt), and no console window shows up
# while the modes that run git are opened.
# A watcher thread scans the visible top-level windows every 50 ms for a console host's window
# (a classic console or a Windows Terminal window) that was not there before.

$CaseInfo = @{
  task       = 'TASK-159'
  proposal   = 'purrage-local-git-backend'
  label      = 'no console window opening a local folder'
  box        = 'manual: no console window appears when opening a local folder'
  did        = 'the folder as the command-line argument (the runner); then Changes, History and Add and Ignore opened in turn and 4 s left alone, a watcher thread looking for new console windows throughout'
  expected   = 'the manifest inside ops.exe says consoleAllocationPolicy detached; no console window (ConsoleWindowClass, Windows Terminal) appeared'
  checks     = @('console-detached', 'no-console-window')
  notCovered = 'starting ops.exe from Explorer (the runner starts it from a console, which it then shares, so the policy is read from the exe, not seen at work); a window that showed and went before the case began (the app starts before the case does); opening a folder from the start screen; a console that is not a classic console or a Windows Terminal window; a Neovim backend (it starts Neovim in a console on purpose)'
  keep       = 'one-off: retire once recorded in the task'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'a.txt' 'committed'
  Invoke-Git $Repo add a.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  Set-FixtureFile $Repo 'a.txt' 'my change'
  Set-FixtureFile $Repo 'new.txt' 'untracked'
}

if (-not ('OpsConsoleWatch' -as [type])) {
  Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static class OpsConsoleWatch {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);

  static readonly object gate = new object();
  static readonly HashSet<long> known = new HashSet<long>();
  static readonly List<string> found = new List<string>();
  static Thread worker;
  static volatile bool stopping;

  static void Scan(bool baseline) {
    EnumWindows((h, l) => {
      if (!IsWindowVisible(h)) return true;
      var name = new StringBuilder(256);
      GetClassName(h, name, 256);
      var cls = name.ToString();
      if (cls != "ConsoleWindowClass" && cls != "CASCADIA_HOSTING_WINDOW_CLASS") return true;
      lock (gate) {
        if (!known.Add(h.ToInt64())) return true;
        if (baseline) return true;
        uint pid;
        GetWindowThreadProcessId(h, out pid);
        found.Add(cls + "|" + pid);
      }
      return true;
    }, IntPtr.Zero);
  }

  public static void Start() {
    lock (gate) { known.Clear(); found.Clear(); }
    Scan(true);
    stopping = false;
    worker = new Thread(() => { while (!stopping) { Scan(false); Thread.Sleep(50); } });
    worker.IsBackground = true;
    worker.Start();
  }

  // The new console windows seen since Start, as "class|pid".
  public static string[] Stop() {
    stopping = true;
    if (worker != null) worker.Join(2000);
    lock (gate) { return found.ToArray(); }
  }
}
'@
}

# The policy the exe's embedded manifest sets (UTF-8 text in the resources), or '' when it has none.
function Get-ConsolePolicy([string]$exe) {
  $text = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($exe))
  $m = [regex]::Match($text, '<consoleAllocationPolicy[^>]*>([^<]*)</consoleAllocationPolicy>')
  return $m.Groups[1].Value
}

# The process id and every parent of it, from the process table.
function Get-ParentChain([int]$processId) {
  $chain = @()
  while ($processId -and $chain -notcontains $processId) {
    $chain += $processId
    $row = Get-CimInstance Win32_Process -Filter "ProcessId = $processId" -ErrorAction SilentlyContinue
    $processId = if ($row) { [int]$row.ParentProcessId } else { 0 }
  }
  return $chain
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $exe = $App.MainModule.FileName
  $policy = Get-ConsolePolicy $exe
  Assert-Check 'console-detached' ($policy -eq 'detached') 'the manifest in ops.exe says consoleAllocationPolicy detached' "policy '$policy' in $exe"

  [OpsConsoleWatch]::Start()
  $seen = @()
  try {
    foreach ($m in @(@(2, 'changes'), @(4, 'history'), @(3, 'addIgnore'))) {
      Send-AhkKeys $App @("alt+$($m[0])")
      Wait-InteractiveMode $m[1]
      Wait-Idle 1500
    }
    Save-Shot $App 'add-and-ignore'
    Wait-Idle 4000
  } finally {
    $seen = @([OpsConsoleWatch]::Stop())
  }

  $mine = @()
  $unknown = @()
  foreach ($entry in $seen) {
    $cls, $windowPid = $entry -split '\|'
    if ((Get-ParentChain ([int]$windowPid)) -contains $App.Id) { $mine += $entry } else { $unknown += $entry }
  }
  Assert-Check 'no-console-window' ($mine.Count -eq 0) 'no console window of the app or its children' $(if ($mine) { "new: $($mine -join ', ')" } else { 'none seen' })
  Assert-Ready ($unknown.Count -eq 0) "a console window appeared that is not the app's ($($unknown -join ', ')): leave the desktop alone during the run"
}
