# The body of make single and make release. Turns every build option on, builds, packages, and
# always switches back to everyday_config (PDF off), including when a step fails. A failed flutter
# build or dist used to stop the Makefile before that switch.
param(
  [Parameter(Mandatory)][ValidateSet('single', 'release')][string]$Mode,
  [Parameter(Mandatory)][string]$Version,
  [Parameter(Mandatory)][string]$Flutter,
  [switch]$Prerelease,
  [switch]$Kill
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
. "$PSScriptRoot/short_build_path.ps1"

function Invoke-Native([string]$File, [string[]]$Arguments) {
  & $File @Arguments
  if ($LASTEXITCODE -ne 0) { throw "$File failed: $LASTEXITCODE" }
}

# The install target first, before a minute of build: a running copy is moved aside, or closed after
# a prompt, or killed with -Kill (tool/free_exe.ps1); a "no" stops here with nothing built.
$destDir = Join-Path $env:USERPROFILE '.local/bin'
$dest = Join-Path $destDir 'ops.exe'
if ($Mode -eq 'single') { & "$PSScriptRoot/free_exe.ps1" -Exe $dest -Kill:$Kill }

# pdfium_dart's hook runs vcvars64.bat; a long user PATH makes that bat fail ("input line is too long").
$pathBefore = $null
try {
  & "$PSScriptRoot/configure.ps1" -AllOn -Flutter $Flutter
  $pathBefore = Use-ShortBuildPath -FlutterBat $Flutter
  Invoke-Native $Flutter @('build', 'windows', '--release', '--no-pub')
  # A hashtable: splatting an array would pass '-Zip' as a value, not as the switch.
  $dist = @{ Single = $true; Zip = $Mode -eq 'release' }
  & "$PSScriptRoot/dist.ps1" -Version $Version @dist
  if ($Mode -eq 'single') {
    $exe = Join-Path $root "dist/ops-windows-x64-$Version-single.exe"
    New-Item -ItemType Directory -Force $destDir | Out-Null
    Copy-Item -Force $exe $dest
    'installed {0}\.local\bin\ops.exe' -f $env:USERPROFILE
  } else {
    $releaseArgs = @(
      'release', 'create', "v$Version",
      "dist/ops-windows-x64-$Version.zip",
      "dist/ops-windows-x64-$Version-single.exe",
      '--repo', 'nvimos/ops',
      '--title', "ops $Version",
      '--generate-notes'
    )
    if ($Prerelease) { $releaseArgs += '--prerelease' }
    # The notes start at the last app release: GitHub could pick a ci-data one (tool/ci_metrics.md).
    $previous = gh release list --repo nvimos/ops --exclude-drafts --limit 100 --json tagName --jq '[.[].tagName | select(startswith("v"))][0] // ""'
    if ($previous) { $releaseArgs += '--notes-start-tag', $previous }
    Invoke-Native 'gh' $releaseArgs
  }
} finally {
  if ($null -ne $pathBefore) { $env:PATH = $pathBefore }
  & "$PSScriptRoot/configure.ps1" -Defaults -Flutter $Flutter
}
