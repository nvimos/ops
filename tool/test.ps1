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

& $Flutter test @TestArgs 2>&1 | ForEach-Object {
  $text = if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { "$_" }
  [Console]::Out.WriteLine((Shorten-TestPaths $text))
}
exit $LASTEXITCODE
