# make pdf-check: the PDF render check on Windows (integration_test/pdf_preview_test.dart, OpenSpec
# change ops-pdf-preview). Turns PDF on (pdfrx builds PDFium: slow), runs the test in the Windows
# app, and turns PDF off again, also when the test fails. The release workflow's pdf job runs the
# same test.
param([string]$Flutter = 'C:/tools/flutter/bin/flutter.bat')
$ErrorActionPreference = 'Stop'
$code = 1
try {
    & pwsh -NoProfile -File tool/configure.ps1 -Pdf on -Flutter $Flutter
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & $Flutter test integration_test/pdf_preview_test.dart -d windows
    $code = $LASTEXITCODE
} finally {
    & pwsh -NoProfile -File tool/configure.ps1 -Pdf off -Flutter $Flutter
}
exit $code
