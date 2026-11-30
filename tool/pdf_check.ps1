# make pdf-check: the PDF render check on Windows (integration_test/pdf_preview_test.dart, OpenSpec
# change ops-pdf-preview). Turns PDF on (pdfrx builds PDFium: slow), runs the test in the Windows
# app, and turns PDF off again, also when the test fails. The release workflow's pdf job runs the
# same test.
param([string]$Flutter = 'C:/tools/flutter/bin/flutter.bat')
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/short_build_path.ps1"
$code = 1
$pathBefore = $null
try {
    & pwsh -NoProfile -File tool/configure.ps1 -Pdf on -Flutter $Flutter
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    # Same vcvars64 PATH trap as make single (pdfium_dart native hook).
    $pathBefore = Use-ShortBuildPath -FlutterBat $Flutter
    & $Flutter test integration_test/pdf_preview_test.dart -d windows
    $code = $LASTEXITCODE
} finally {
    if ($null -ne $pathBefore) { $env:PATH = $pathBefore }
    & pwsh -NoProfile -File tool/configure.ps1 -Pdf off -Flutter $Flutter
}
exit $code
