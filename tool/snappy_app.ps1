# make snappy-app: the frame timings of the Tasks mode and the file modes (Changes, Add and Ignore,
# Pull request) in the profile app on Windows
# (integration_test/snappy_app_test.dart, driver test_driver/integration_test.dart).
# The app runs with APPDATA in a temp folder, so it never touches the user's state.json or
# ui-timing.json; the folder is removed afterwards. -Strict: drift against the baseline fails too.
param(
    [string]$Flutter = 'C:/tools/flutter/bin/flutter.bat',
    [switch]$Strict,
    # 1: the planning churn ticks boxes in the Tasks fixture while it is measured (TASK-266); 0: off.
    [string]$Churn = '1'
)
$ErrorActionPreference = 'Stop'
$appData = Join-Path ([System.IO.Path]::GetTempPath()) ('nvimos_appdata_snappy_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $appData | Out-Null
$saved = $env:APPDATA
try {
    # The driver records the run (timings, memory) in the real local state, not the temp APPDATA.
    $env:SNAPPY_RECORD_DIR = Join-Path $saved 'nvimos/snappy-app'
    $env:APPDATA = $appData
    $env:SNAPPY_STRICT = if ($Strict) { '1' } else { '0' }
    # The switch goes in as a --dart-define (bool.fromEnvironment in the test), fixed in the build.
    & $Flutter drive --profile -d windows --dart-define=SNAPPY_CHURN=$Churn --driver=test_driver/integration_test.dart --target=integration_test/snappy_app_test.dart
    $code = $LASTEXITCODE
} finally {
    $env:APPDATA = $saved
    Remove-Item -Recurse -Force $appData -ErrorAction SilentlyContinue
}
exit $code
