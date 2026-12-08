# Turn a GitHub prerelease into Latest. Used by `make promote tag=v…`.
param(
  [Parameter(Mandatory)][string]$Tag
)
$ErrorActionPreference = 'Stop'
if (-not $Tag) { throw 'tag= is required (e.g. make promote tag=v2026-11-30)' }
if ($Tag -like 'ci-*') { throw "Refusing to promote CI data: $Tag" }

$isPrerelease = gh release view $Tag --repo nvimos/ops --json isPrerelease -q '.isPrerelease'
if ($isPrerelease -ne 'true') {
  throw "Refusing to promote non-prerelease: $Tag"
}
gh release edit $Tag --repo nvimos/ops --prerelease=false --latest
"promoted $Tag to Latest"
