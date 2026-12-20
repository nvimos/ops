# On-demand RAM disk for IO-heavy tests. Not a service: created and removed by hand.
# Needs ImDisk (https://sourceforge.net/projects/imdisk-toolkit/) or OSFMount.
param(
  [ValidateSet('create','remove','status')][string]$Mode = 'status',
  [string]$Letter = 'R',
  [string]$Size = '512m',
  [string]$Label = 'nvimos-tmp'
)
$ErrorActionPreference = 'Stop'
$disk = "$Letter`:"
switch ($Mode) {
  'status' {
    if (Test-Path $disk) { "ramdisk $disk present" } else { "ramdisk $disk absent" }
  }
  'create' {
    if (Test-Path $disk) { Write-Host "already present: $disk"; return }
    $imdisk = Get-Command imdisk -ErrorAction SilentlyContinue
    if (-not $imdisk) { throw 'imdisk not found; install ImDisk Toolkit or pass a different tool' }
    & imdisk -a -t vm -m $disk -s $Size
    # format NTFS on demand (not at boot/login)
    & format.com $disk /FS:NTFS /Q /Y /V:$Label | Out-Null
    New-Item -ItemType Directory -Force (Join-Path $disk $Label) | Out-Null
    Write-Host "created $disk\$Label ($Size)"
  }
  'remove' {
    if (-not (Test-Path $disk)) { Write-Host "absent: $disk"; return }
    & imdisk -d -m $disk
    Write-Host "removed $disk"
  }
}