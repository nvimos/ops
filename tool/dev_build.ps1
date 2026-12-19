# Body of `make dev`: free the debug exe, shorten PATH for vcvars64.bat, build.
param(
  [string]$Flutter = 'C:/tools/flutter/bin/flutter.bat',
  [switch]$Kill
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
& "$PSScriptRoot/free_exe.ps1" -Exe (Join-Path $root 'build/windows/x64/runner/Debug/ops.exe') -Kill:$Kill
. "$PSScriptRoot/short_build_path.ps1"
$prev = $env:PATH
$env:PATH = Get-ShortBuildPath -FlutterBat $Flutter
try {
  & $Flutter build windows --debug --no-pub
  if ($LASTEXITCODE -ne 0) { throw "flutter build failed: $LASTEXITCODE" }
} finally {
  $env:PATH = $prev
}