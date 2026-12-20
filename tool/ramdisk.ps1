# On-demand RAM disk for IO-heavy tests. Not a service: created and removed by hand.
# Needs ImDisk (https://sourceforge.net/projects/imdisk-toolkit/) or OSFMount.
param(
  [ValidateSet('create','remove','status')][string]$Mode = 'status',
  [string]$Letter = 'R',
  [string]$Size = '1g',
  [string]$Label = 'nvimos-tmp'
)
$ErrorActionPreference = 'Stop'
# RAM disk creation/removal needs admin rights; re-launch elevated if needed.
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and $Mode -in 'create','remove') {
  $argList = "-NoProfile -File `"$PSCommandPath`" -Mode $Mode -Size $Size -Letter $Letter -Label $Label"
  $p = Start-Process pwsh -ArgumentList $argList -Verb RunAs -Wait -PassThru
  exit $p.ExitCode
}
$disk = "$Letter`:"
switch ($Mode) {
  'status' {
    if (Test-Path $disk) { "ramdisk $disk present" } else { "ramdisk $disk absent" }
  }
  'create' {
    if (Test-Path $disk) { Write-Host "already present: $disk"; return }
    $osf = Get-Command OSFMount.com -ErrorAction SilentlyContinue
    if (-not $osf) { $osf = Get-ChildItem 'C:\Program Files\OSFMount\OSFMount.com' -ErrorAction SilentlyContinue }
    $imdisk = Get-Command imdisk -ErrorAction SilentlyContinue
    if (-not $osf -and -not $imdisk) {
      Write-Host 'RAM disk utility not found; installing OSFMount via winget...'
      winget install --id PassMark.OSFMount --silent --accept-package-agreements --accept-source-agreements
      $osf = Get-ChildItem 'C:\Program Files\OSFMount\OSFMount.com' -ErrorAction SilentlyContinue
    }
    if ($osf) {
      & $osf -a -t vm -m $disk -s $Size
    } elseif ($imdisk) {
      & imdisk -a -t vm -m $disk -s $Size
    } else {
      throw 'no RAM disk utility available'
    }
    # format NTFS on demand (not at boot/login)
    & format.com $disk /FS:NTFS /Q /Y /V:$Label | Out-Null
    New-Item -ItemType Directory -Force (Join-Path $disk $Label) | Out-Null
    Write-Host "created $disk\$Label ($Size)"
  }
  'remove' {
    if (-not (Test-Path $disk)) { Write-Host "absent: $disk"; return }
    $osf = Get-Command OSFMount.com -ErrorAction SilentlyContinue
    if (-not $osf) { $osf = Get-ChildItem 'C:\Program Files\OSFMount\OSFMount.com' -ErrorAction SilentlyContinue }
    $imdisk = Get-Command imdisk -ErrorAction SilentlyContinue
    if ($osf) { & $osf -d -m $disk } elseif ($imdisk) { & imdisk -d -m $disk } else { throw 'no RAM disk utility available' }
    Write-Host "removed $disk"
  }
}