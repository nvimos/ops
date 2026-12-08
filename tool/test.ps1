# Run flutter test and print suite names as basename without .dart
# (status_store_test instead of C:/…/test/status_store_test.dart).
# Usage: pwsh -File tool/test.ps1 -Flutter <flutter.bat|flutter> [-- test args…]
param(
  [Parameter(Mandatory)][string]$Flutter,
  [Parameter(ValueFromRemainingArguments = $true)][string[]]$TestArgs
)
$ErrorActionPreference = 'Continue'

function Shorten-TestPaths([string]$s) {
  if ([string]::IsNullOrEmpty($s)) { return $s }
  # Only *_test.dart suite paths (absolute or relative): keep lib/ and support/ stack traces.
  # Consume the whole path so `test/foo_test.dart` becomes `foo_test`, not `testfoo_test`.
  return [regex]::Replace(
    $s,
    '(?:file:///)?(?:[A-Za-z]:)?[/\\]?(?:[^/\\:\s\r\n\x1b]+[/\\])*([^/\\:\s\r\n\x1b]+_test)\.dart\b',
    '${1}'
  )
}

# On Windows the `git` of the PATH is usually cmd\git.exe, a wrapper that starts the real one: two
# processes per call, and the tests make thousands. Put the real git's folder first for this run
# (git names it itself, so any install and architecture works); elsewhere there is no wrapper.
function Get-RealGitFolder {
  if (-not $IsWindows -or -not (Get-Command git -ErrorAction SilentlyContinue)) { return }
  $execPath = git --exec-path # <root>/mingw64/libexec/git-core
  if (-not $execPath) { return }
  $bin = [IO.Path]::GetFullPath((Join-Path $execPath '../../bin'))
  if (Test-Path (Join-Path $bin 'git.exe')) { $bin }
}

$oldPath = $env:PATH
$gitFolder = Get-RealGitFolder
if ($gitFolder) { $env:PATH = "$gitFolder;$env:PATH" }
try {
  & $Flutter test @TestArgs 2>&1 | ForEach-Object {
    $text = if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { "$_" }
    [Console]::Out.WriteLine((Shorten-TestPaths $text))
  }
} finally {
  $env:PATH = $oldPath
}
exit $LASTEXITCODE
