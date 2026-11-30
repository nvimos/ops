# Shorten $env:PATH so MSVC's vcvars64.bat can run. pdfium_dart's native hook calls that bat via
# native_toolchain_c; with a long/duplicated user PATH, cmd hits "The input line is too long" and
# flutter_assemble fails. Safe to call from any build that turns PDF on. Returns the previous PATH
# so the caller can restore it.
function Get-ShortBuildPath {
  param([string]$FlutterBat = '')
  $flutterBin = if ($FlutterBat) { Split-Path -Parent $FlutterBat } else { '' }
  $prefer = @(
    $flutterBin,
    'C:\Windows\System32',
    'C:\Windows',
    'C:\Windows\System32\Wbem',
    'C:\Windows\System32\WindowsPowerShell\v1.0',
    'C:\Program Files\PowerShell\7',
    'C:\Program Files\Git\cmd',
    'C:\Program Files\GitHub CLI',
    'C:\Program Files\dotnet',
    "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer"
  )
  $seen = @{}
  $out = [System.Collections.Generic.List[string]]::new()
  foreach ($p in ($prefer + ($env:PATH -split ';'))) {
    if (-not $p) { continue }
    # Wrong SDK on PATH rewrites package_config on a stray pub get (CLAUDE.md).
    if ($p -match '(?i)(?:^|\\)H:\\flutter\\bin$') { continue }
    if ($p -match '(?i)\\Microsoft\\WinGet\\Packages\\') { continue }
    $k = $p.ToLowerInvariant()
    if ($seen.ContainsKey($k)) { continue }
    $seen[$k] = $true
    [void]$out.Add($p)
  }
  # Leave headroom for vcvars64.bat to prepend MSVC/Windows SDK dirs (~2–3 KB).
  $joined = $out -join ';'
  if ($joined.Length -gt 4500) {
    $keep = [System.Collections.Generic.List[string]]::new()
    $n = 0
    foreach ($p in $out) {
      $add = $(if ($keep.Count -eq 0) { $p.Length } else { $p.Length + 1 })
      if (($n + $add) -gt 4500) { break }
      [void]$keep.Add($p)
      $n += $add
    }
    $joined = $keep -join ';'
  }
  return $joined
}

function Use-ShortBuildPath {
  param([string]$FlutterBat = '')
  $prev = $env:PATH
  $env:PATH = Get-ShortBuildPath -FlutterBat $FlutterBat
  return $prev
}
