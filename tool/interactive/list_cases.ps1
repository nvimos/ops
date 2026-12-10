# The verify cases as a table: case, task, label (what the case checks, in a few words).
# Read from each case file's CaseInfo, so a new case adds only its own file and no shared table can
# conflict between branches (ops-agent-workflow, 2026-12-10). Opens no window.
#
#   pwsh -NoProfile -File tool/interactive/list_cases.ps1
#   pwsh -NoProfile -File tool/interactive/list_cases.ps1 -Case verify-remote-*

param([string]$Case = 'verify-*')

$cases = Join-Path $PSScriptRoot 'cases'

# A field of the case's CaseInfo, as written: 'text', '' standing for one quote.
function Get-CaseField([string]$path, [string]$key) {
  $m = Select-String -LiteralPath $path -Pattern "^\s*$key\s*=\s*'((?:[^']|'')*)'" | Select-Object -First 1
  if ($m) { return $m.Matches[0].Groups[1].Value -replace "''", "'" } else { return '-' }
}

$rows = @(Get-ChildItem -LiteralPath $cases -Filter '*.ps1' | Where-Object { $_.BaseName -like $Case } |
    Sort-Object Name | ForEach-Object {
      [pscustomobject]@{
        case  = $_.BaseName
        task  = Get-CaseField $_.FullName 'task'
        label = Get-CaseField $_.FullName 'label'
      }
    })
if (-not $rows) { Write-Host "no case like $Case"; exit 1 }
$w = @{}
foreach ($k in 'case', 'task', 'label') {
  $w[$k] = (@($rows | ForEach-Object { $_.$k }) + $k | Measure-Object -Property Length -Maximum).Maximum
}
'{0} {1} {2}' -f 'case'.PadRight($w.case), 'task'.PadRight($w.task), 'label'
foreach ($r in $rows) { '{0} {1} {2}' -f $r.case.PadRight($w.case), $r.task.PadRight($w.task), $r.label }
