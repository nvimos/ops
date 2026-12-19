# Verify: TASK-262, History's ref filter over two real remotes. With no ticks the default branches
# show (local branches and origin/main); ticking origin/main and m1/mac-run/main draws only those,
# with the m1 branch's name on its commit. Two bare remotes, real keys, a real window.

$CaseInfo = @{
  task       = 'TASK-262'
  proposal   = 'ops-remote-branches'
  label      = 'History ref filter ticks and remote labels'
  box        = 'History with no filter set looks as today; tick `origin/main` and `m1/mac-run/main`: two lines and where they part; an `m1/.` branch name shows on its commit'
  did        = 'History default; `b`, Down Down Right, Down Space (origin/main), Down Right, Down Space (m1/mac-run/main), Escape x3'
  expected   = 'default graph shows local only and first, not mac work; the ticked graph shows 2 refs, mac work, origin/main and m1/mac-run/main, without local only'
  checks     = @('default', 'dialog', 'ticked-only', 'm1-label')
  notCovered = 'reopening the repository (history_refs_test kept per repository); the two lines layout judged by eye; a Neovim backend'
  keep       = 'keep: the History filter now lists every remote, and a wrong tick hides commits the user expects to see'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'base'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'first' | Out-Null

  $parent = Split-Path -Parent $Repo
  $origin = Join-Path $parent 'origin.git'
  $m1 = Join-Path $parent 'm1.git'
  foreach ($bare in @($origin, $m1)) {
    New-Item -ItemType Directory -Force -Path $bare | Out-Null
    $out = & git init --bare -q -b main $bare 2>&1
    if ($LASTEXITCODE -ne 0) { throw "git init --bare failed: $($out -join ' ')" }
  }
  Invoke-Git $Repo remote add origin $origin | Out-Null
  Invoke-Git $Repo remote add m1 $m1 | Out-Null
  Invoke-Git $Repo push -q -u origin main | Out-Null
  Invoke-Git $Repo push -q m1 'main:refs/heads/mac-run/main' | Out-Null

  # m1/mac-run/main moves one commit ahead of origin/main; local main gets its own commit.
  Set-FixtureFile $Repo 'mac.txt' 'mac work'
  Invoke-Git $Repo add mac.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'mac work' | Out-Null
  Invoke-Git $Repo push -q m1 'main:refs/heads/mac-run/main' | Out-Null
  Invoke-Git $Repo fetch -q m1 | Out-Null
  Invoke-Git $Repo reset -q --hard origin/main | Out-Null
  Set-FixtureFile $Repo 'local.txt' 'local only'
  Invoke-Git $Repo add local.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'local only' | Out-Null
}

function Test-Text($Status, [string]$text) { return @($Status.texts) -contains $text }

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  Assert-Ready ((Invoke-Git $Repo rev-parse --abbrev-ref HEAD) -eq 'main') 'the fixture is not on main'
  Assert-Ready ((Invoke-Git $Repo branch --list) -match '^\* main$') 'the fixture has another local branch'

  Assert-Ready ($null -ne (Wait-Status { param($s) $s.statusRead } 8000)) 'the status of main never came'
  Enter-Mode $App 4 'history' 'history'
  $s = Wait-Status { param($s) (Test-Text $s 'local only') -and (Test-Text $s 'first') } 12000
  $default = ($null -ne $s) -and -not (Test-Text (Get-Status) 'mac work')
  Assert-Check 'default' $default 'the default graph shows local only and first, not mac work' `
    "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'default'

  Send-AhkKeys $App @('b')
  $s = Wait-Status { param($s) (Test-Text $s 'Branches to draw') -and $s.focus -eq 'history refs' } 5000
  Assert-Check 'dialog' ($null -ne $s) 'b opens the ref filter dialog with the picker focused' `
    "focus=$((Get-Status).focus) texts=$((Get-Status).texts -join ' | ')"

  # Rows start: main, origin header, m1 header. Down enters the list on main, two Downs reach origin;
  # Right opens it, Down is origin/main, Space ticks it. Then m1: Down to header, Right opens, Down
  # to m1/mac-run/main, Space ticks it.
  Send-AhkKeys $App @('down', 'down', 'right')
  Send-AhkKeys $App @('down', 'space')
  Send-AhkKeys $App @('down', 'right')
  Send-AhkKeys $App @('down', 'space')
  Send-AhkKeys $App @('escape', 'escape', 'escape')
  Assert-Ready ($null -ne (Wait-Status { param($s) -not $s.dialogOpen } 4000)) 'the ref filter dialog did not close'

  $s = Wait-Status { param($s) (Test-Text $s '2 refs') -and (Test-Text $s 'mac work') } 10000
  $only = ($null -ne $s) -and -not (Test-Text (Get-Status) 'local only')
  Assert-Check 'ticked-only' $only 'the ticked graph shows 2 refs and mac work, without local only (and still first)' `
    "texts=$((Get-Status).texts -join ' | ')"
  $labels = (Test-Text (Get-Status) 'm1/mac-run/main') -and (Test-Text (Get-Status) 'origin/main')
  Assert-Check 'm1-label' $labels 'the graph labels m1/mac-run/main on its commit and origin/main' `
    "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'ticked'
}
