# On-demand RAM disk for IO-heavy tests. Not a service: created and removed by hand.
# Needs ImDisk (https://sourceforge.net/projects/imdisk-toolkit/) or OSFMount.
param(
  [ValidateSet('create','remove','status')][string]$Mode = 'status',
  [ValidatePattern('^[A-Za-z]$')][string]$Letter = 'R',
  [string]$Size = '2g',
  [string]$Label = 'nvimos-tmp'
)
$ErrorActionPreference = 'Stop'
# The OS drive is never a RAM disk: creating "over" it only lies, and removing it would be fatal.
if ($Letter -eq $env:SystemDrive.TrimEnd(':')) { throw "refusing $($Letter): it is the system drive" }
# A native command's failure is not an error to pwsh: every one below is checked.
function Assert-LastExit([string]$what) {
  if ($LASTEXITCODE) { throw "$what failed (exit $LASTEXITCODE)" }
}
# The letter already holds something (a mounted RAM disk included): the drive root answers,
# or the volume exists even when its root path does not.
function Test-RamDisk([string]$letter) {
  (Test-Path "$letter`:") -or [bool](Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue)
}
# A formatted volume at the letter (a real drive or a ready RAM disk): create leaves it alone.
# A RAW one is not ready: it is what a mount leaves before the format below.
function Test-RamDiskReady([string]$letter) {
  $v = Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue
  if ($v) { return [bool]$v.FileSystemType -and $v.FileSystemType -ne 'RAW' }
  return Test-Path "$letter`:"
}
# Already there is not a mistake: say so and do nothing, before any elevation prompt.
if ($Mode -eq 'create' -and (Test-RamDiskReady $Letter)) { Write-Host "already present: $($Letter): (remove it first to change the size)"; return }
# RAM disk creation/removal needs admin rights; re-launch elevated if needed.
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and $Mode -in 'create','remove') {
  $argList = "-NoProfile -File `"$PSCommandPath`" -Mode '$Mode' -Size '$Size' -Letter '$Letter' -Label '$Label'"
  $p = Start-Process pwsh -ArgumentList $argList -Verb RunAs -Wait -PassThru
  exit $p.ExitCode
}
$disk = "$Letter`:"
switch ($Mode) {
  'status' {
    if (Test-RamDisk $Letter) { "ramdisk $disk present" } else { "ramdisk $disk absent" }
  }
  'create' {
    if (Test-RamDiskReady $Letter) { Write-Host "already present: $disk (remove it first to change the size)"; return }
    $osf = Get-Command OSFMount.com -ErrorAction SilentlyContinue
    if (-not $osf) { $osf = Get-ChildItem 'C:\Program Files\OSFMount\OSFMount.com' -ErrorAction SilentlyContinue }
    $imdisk = Get-Command imdisk -ErrorAction SilentlyContinue
    if (-not $osf -and -not $imdisk) {
      throw 'no RAM disk utility available: install OSFMount (winget install PassMark.OSFMount) or ImDisk'
    }
    if (-not (Get-Volume -DriveLetter $Letter -ErrorAction SilentlyContinue)) {
      if ($osf) {
        & $osf -a -t vm -m $disk -s $Size
      } elseif ($imdisk) {
        & imdisk -a -t vm -m $disk -s $Size
      }
      $code = $LASTEXITCODE
      # the mount can refuse because the letter is taken: that volume is used, not an error
      if ($code -and -not (Test-RamDisk $Letter)) { throw "the RAM disk mount failed (exit $code)" }
      if ($code) { Write-Host "already mounted: $disk (the mount said: drive letter in use)" }
    }
    # Only a volume without a file system is formatted: a letter that is a real drive is never wiped.
    $vol = Get-Volume -DriveLetter $Letter -ErrorAction SilentlyContinue
    $fs = if ($vol) { $vol.FileSystemType } else { '' }
    if ($fs -and $fs -ne 'RAW') { throw "$disk already holds a $fs file system; refusing to format it" }
    & format.com $disk /FS:NTFS /Q /Y /V:$Label | Out-Null
    Assert-LastExit 'the format'
    New-Item -ItemType Directory -Force (Join-Path $disk $Label) | Out-Null
    Write-Host "created $disk\$Label ($Size)"
  }
  'remove' {
    if (-not (Test-Path $disk)) { Write-Host "absent: $disk"; return }
    $osf = Get-Command OSFMount.com -ErrorAction SilentlyContinue
    if (-not $osf) { $osf = Get-ChildItem 'C:\Program Files\OSFMount\OSFMount.com' -ErrorAction SilentlyContinue }
    $imdisk = Get-Command imdisk -ErrorAction SilentlyContinue
    if ($osf) { & $osf -d -m $disk } elseif ($imdisk) { & imdisk -d -m $disk } else { throw 'no RAM disk utility available' }
    Assert-LastExit 'the RAM disk dismount'
    if (Test-Path $disk) { throw "$disk is still present after the dismount" }
    Write-Host "removed $disk"
  }
}