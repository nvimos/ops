# Frees an exe path before a build or an install writes it (make dev, make single). Windows will not
# overwrite or delete a running exe. A plain exe can still be renamed: a running one is moved aside to
# <name>.old-<stamp>.exe, keeps running from there, and the next launch starts the new build; old
# copies are deleted on a later run, once nothing runs them. The single-file exe (Enigma Virtual Box)
# keeps itself open and refuses the rename: then the processes running that very file (not every
# ops.exe on the system) are closed after a prompt, or killed at once with -Kill (make kill=1).
param(
  [Parameter(Mandatory)][string]$Exe,
  [switch]$Kill
)
$ErrorActionPreference = 'Stop'
$Exe = [IO.Path]::GetFullPath($Exe)
$dir = Split-Path -Parent $Exe
$base = [IO.Path]::GetFileNameWithoutExtension($Exe)
if (-not (Test-Path -LiteralPath $dir)) { return }
foreach ($old in Get-ChildItem -LiteralPath $dir -Filter "$base.old-*.exe") {
  try { Remove-Item -LiteralPath $old.FullName -ErrorAction Stop } catch { }
}
if (-not (Test-Path -LiteralPath $Exe)) { return }
$running = @(Get-Process | Where-Object { $_.Path -and [IO.Path]::GetFullPath($_.Path) -eq $Exe })
if (-not $running) { return }

try {
  $aside = '{0}.old-{1}.exe' -f $base, (Get-Date -Format 'yyyyMMdd-HHmmss')
  Move-Item -LiteralPath $Exe (Join-Path $dir $aside) -ErrorAction Stop
  '    moved {0} -> {1}' -f (Split-Path -Leaf $Exe), $aside
  return
} catch [System.IO.IOException] { }

$pids = ($running.Id | Sort-Object) -join ', '
if (-not $Kill) {
  $busy = '{0} is running (pid {1}): close it, or run again with kill=1' -f $Exe, $pids
  if ([Console]::IsInputRedirected) { throw $busy }
  $answer = Read-Host ('{0} is running (pid {1}). Close it? [y/N]' -f $Exe, $pids)
  if ($answer -notmatch '^(y|yes)$') { throw $busy }
}
foreach ($p in $running) {
  # After the prompt: a window close first, as the X would; killed if still there after 10 s.
  if (-not $Kill -and $p.CloseMainWindow() -and $p.WaitForExit(10000)) { '   closed {0}' -f $p.Id; continue }
  Stop-Process -Id $p.Id -Force
  $p.WaitForExit(5000) | Out-Null
  '   killed {0}' -f $p.Id
}
