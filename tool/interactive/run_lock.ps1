# One interactive run at a time on this desktop: they share the keyboard and the foreground window.
# A named mutex (machine-wide) is the lock; a note beside it says who holds it. The operating system
# frees the mutex when its process dies, so a killed run never leaves the lock held.

$global:OpsRunMutex = $null
$global:OpsRunNote = Join-Path ([IO.Path]::GetTempPath()) 'ops-interactive-lock.txt'

function Read-RunHolder {
  if (-not (Test-Path -LiteralPath $global:OpsRunNote)) { return 'another run' }
  return (Get-Content -LiteralPath $global:OpsRunNote -Raw).Trim()
}

# Wait up to $waitSeconds for the lock; true when this run has it now.
function Enter-RunLock([string]$root, [int]$waitSeconds = 600, [string]$name = 'Global\OpsInteractiveDesktop') {
  $mutex = [System.Threading.Mutex]::new($false, $name)
  $got = $false
  $told = $false
  $deadline = (Get-Date).AddSeconds($waitSeconds)
  while (-not $got) {
    try {
      $got = $mutex.WaitOne(0)
    } catch [System.Threading.AbandonedMutexException] {
      $got = $true # its holder was killed; the lock is ours
    }
    if ($got) { break }
    if (-not $told) {
      Write-Host "waiting for the desktop: held by $(Read-RunHolder)"
      $told = $true
    }
    if ((Get-Date) -ge $deadline) { $mutex.Dispose(); return $false }
    Start-Sleep -Milliseconds 500
  }
  $global:OpsRunMutex = $mutex
  Set-Content -LiteralPath $global:OpsRunNote -Value "pid $PID in $root, since $(Get-Date -Format 'HH:mm:ss')"
  return $true
}

function Exit-RunLock {
  if ($null -eq $global:OpsRunMutex) { return }
  Remove-Item -LiteralPath $global:OpsRunNote -ErrorAction SilentlyContinue
  try { $global:OpsRunMutex.ReleaseMutex() } catch { }
  $global:OpsRunMutex.Dispose()
  $global:OpsRunMutex = $null
}

# Other runs of this script that did not take the lock (an older checkout's runner): their keys and
# windows still collide with ours. Empty when there are none, else a sentence for a failure message.
function Get-UnlockedRunNote {
  $others = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
      $_.ProcessId -ne $PID -and $_.CommandLine -like '*interactive*run.ps1*' -and $_.Name -like 'pwsh*'
    })
  if ($others.Count -eq 0) { return '' }
  return " (another interactive run is on this machine, pid $($others[0].ProcessId): without the lock it shares the keyboard)"
}
