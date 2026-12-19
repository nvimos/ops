# Verify: TASK-259, remote branch sections in the Changes switcher and the Pull request pickers.
# origin and m1 start collapsed; Right opens the section at the cursor. Changes folds main's
# upstream into main's row (the behind mark, no origin/main row); Pull request lists origin/main.

$CaseInfo = @{
  task       = 'TASK-259'
  proposal   = 'ops-remote-branches'
  label      = 'remote sections in Changes and Pull request'
  box        = 'Changes and Pull request show origin and m1 as collapsed sections; Right opens one; Changes main shows its marks and no origin/main row; Pull request lists origin/main'
  did        = 'Changes, Shift+C; Down Down Right on origin; then Pull request, Shift+P; Down Right on origin'
  expected   = 'Changes: origin then m1 collapsed, main has the behind mark and no upstream-of row; Right opens origin (fix-login). Pull request: origin and m1 collapsed; Right opens origin and lists origin/main as upstream of main'
  checks     = @('changes-sections', 'changes-fold', 'changes-right-opens', 'pr-sections', 'pr-right-opens', 'pr-lists-origin-main')
  notCovered = 'click on a header (covered by widget test); m1 section content; a Neovim backend'
  keep       = 'keep: the picker replaced the flat list, and the two uses fold differently; a regression would hide a remote or double its tracked row'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'base'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null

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
  Invoke-Git $Repo push -q m1 main | Out-Null

  $peer = Join-Path $parent 'peer'
  $clone = & git clone -q $origin $peer 2>&1
  if ($LASTEXITCODE -ne 0) { throw "git clone failed: $($clone -join ' ')" }
  Invoke-Git $peer config user.name 'Verify Run' | Out-Null
  Invoke-Git $peer config user.email 'verify@test.local' | Out-Null

  # origin/fix-login: a remote branch with no local twin.
  Invoke-Git $peer switch -q -c fix-login | Out-Null
  Set-FixtureFile $peer 'fix-login.txt' 'only on fix-login'
  Invoke-Git $peer add fix-login.txt | Out-Null
  Invoke-Git $peer commit -q -m 'fix login' | Out-Null
  Invoke-Git $peer push -q origin fix-login | Out-Null

  # origin/main moves one commit ahead of local main (the behind mark).
  Invoke-Git $peer switch -q main | Out-Null
  Set-FixtureFile $peer 'upstream.txt' 'upstream change'
  Invoke-Git $peer add upstream.txt | Out-Null
  Invoke-Git $peer commit -q -m 'upstream change' | Out-Null
  Invoke-Git $peer push -q origin main | Out-Null

  # m1/mac-run/main: a nested branch on the second remote.
  Invoke-Git $peer switch -q -c mac-run/main origin/main | Out-Null
  Set-FixtureFile $peer 'from-mac.txt' 'on m1'
  Invoke-Git $peer add from-mac.txt | Out-Null
  Invoke-Git $peer commit -q -m 'on m1' | Out-Null
  Invoke-Git $peer push -q $m1 'mac-run/main:refs/heads/mac-run/main' | Out-Null

  Invoke-Git $Repo fetch -q --all | Out-Null
}

function Test-Text($Status, [string]$text) { return @($Status.texts) -contains $text }

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $behind = Invoke-Git $Repo rev-list --count 'HEAD..@{upstream}'
  $up = Invoke-Git $Repo rev-parse --abbrev-ref --symbolic-full-name '@{upstream}'
  Assert-Ready ($behind -eq '1' -and $up -eq 'origin/main' -and (Invoke-Git $Repo branch --show-current) -eq 'main') `
    "the fixture is not main one behind origin/main: behind='$behind' upstream='$up'"

  $mark = [string][char]0x2193 + '1'
  $s = Wait-Status { param($s) $s.statusRead } 8000
  Assert-Ready ($null -ne $s) 'the status of main never came'
  Enter-Mode $App 2 'changes' 'changes'
  Send-AhkKeys $App @('shift+c')
  Wait-InteractiveFocus 'branch switcher'
  $s = Wait-Status { param($s) (Test-Text $s 'origin') -and (Test-Text $s 'm1') } 8000
  Assert-Ready ($null -ne $s) 'the remote sections never loaded in Changes'

  $ob = Find-StatusBox $s 'origin'
  $mb = Find-StatusBox $s 'm1'
  $collapsed = ($null -ne $ob -and $null -ne $mb -and [double]$ob.y -lt [double]$mb.y -and
    -not (Test-Text $s 'fix-login') -and -not (Test-Text $s 'mac-run/main'))
  Assert-Check 'changes-sections' $collapsed 'Changes shows origin then m1 as collapsed headers, no remote rows' `
    "texts=$(@($s.texts) -join ' | ')"

  $folded = (Test-Text $s $mark) -and -not (Test-Text $s 'upstream of main')
  Assert-Check 'changes-fold' $folded "Changes shows main's behind mark ($mark) and no origin/main row" `
    "texts=$(@($s.texts) -join ' | ')"

  # From the field: Down enters the list on main, Down moves to the origin header, Right opens it.
  Send-AhkKeys $App @('down', 'down', 'right')
  $s = Wait-Status { param($s) Test-Text $s 'fix-login' } 5000
  Assert-Check 'changes-right-opens' ($null -ne $s) 'Right on the origin header opens its section (fix-login shows)' `
    "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'changes-open'

  # Pull request: the pickers list the remote branches; fold is off, so origin/main has its row.
  Enter-Mode $App 1 'pullRequest' 'shell'
  Wait-Idle 500
  Send-AhkKeys $App @('shift+p')
  Wait-InteractiveFocus 'head picker'
  $s = Wait-Status { param($s) (Test-Text $s 'origin') -and (Test-Text $s 'm1') } 8000
  Assert-Ready ($null -ne $s) 'the remote sections never loaded in Pull request'
  $collapsed = ($null -ne (Find-StatusBox $s 'origin') -and $null -ne (Find-StatusBox $s 'm1') -and
    -not (Test-Text $s 'fix-login') -and -not (Test-Text $s 'mac-run/main'))
  Assert-Check 'pr-sections' $collapsed 'Pull request shows origin and m1 as collapsed headers, no remote rows' `
    "texts=$(@($s.texts) -join ' | ')"

  # The head picker has no local rows here (main is the base); Down enters the list on origin,
  # Right opens it. origin's two branches are fix-login and main: the opened section adds a second
  # visible 'main' row (the header has one).
  $mainRows = @($s.boxes | Where-Object { [string]$_.t -eq 'main' }).Count
  Send-AhkKeys $App @('down', 'right')
  $s = Wait-Status { param($s) (Test-Text $s 'fix-login') -and @($s.boxes | Where-Object { [string]$_.t -eq 'main' }).Count -gt $mainRows } 5000
  $ok = $false
  if ($null -ne $s) {
    $so = Get-Status
    $oh = Find-StatusBox $so 'origin'
    $mh = Find-StatusBox $so 'm1'
    $ok = ($null -ne $oh -and $null -ne $mh -and
      @($so.boxes | Where-Object { [string]$_.t -eq 'main' -and [double]$_.y -gt [double]$oh.y -and [double]$_.y -lt [double]$mh.y }).Count -gt 0)
  }
  Assert-Check 'pr-right-opens' ($null -ne $s) 'Right on the origin header opens it (fix-login and origin/main rows show)' `
    "texts=$((Get-Status).texts -join ' | ')"
  Assert-Check 'pr-lists-origin-main' $ok 'Pull request lists origin/main as a main row inside the opened origin section' `
    "main boxes=$mainRows -> $(@((Get-Status).boxes | Where-Object { [string]$_.t -eq 'main' }).Count) texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'pr-open'
}
