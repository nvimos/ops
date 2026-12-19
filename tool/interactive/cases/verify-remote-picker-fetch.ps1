# Verify: TASK-259, filtering and fetching in the branch switcher. Typing a remote branch's name
# opens its section on the match; F5 with the cursor on the m1 header fetches m1 only. The fixture
# has an unfetched branch on each bare remote so the fetch is visible in the repository and the list.

$CaseInfo = @{
  task       = 'TASK-259'
  proposal   = 'ops-remote-branches'
  label      = 'typing opens a remote section; F5 fetches m1'
  box        = "typing a remote branch's name opens its section; F5 on m1 fetches the Mac"
  did        = 'Changes, Shift+C, Escape, typed fix-login; then Pull request and back, Shift+C, Down Down Down Right on m1, F5'
  expected   = 'typing fix-login shows the origin section and its row; F5 on the m1 header fetches mac-run/new from m1 into refs/remotes/m1, while origin/origin-only stays unfetched'
  checks     = @('typing-opens', 'm1-header', 'f5-fetches-m1', 'fetch-only-m1')
  notCovered = 'the Mac itself (m1 is a local bare repository here; the real remote is gone); a fetch that fails; the Fetch all button; a Neovim backend'
  keep       = 'keep: filtering a collapsed remote and fetching one named remote are the two picker paths that do not touch local branches'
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

  # origin/fix-login: a fetched remote branch to filter for.
  Invoke-Git $Repo push -q origin 'main:refs/heads/fix-login' | Out-Null

  # m1/mac-run/main: a nested remote branch, fetched.
  Invoke-Git $Repo switch -q -c tmp-mac | Out-Null
  Set-FixtureFile $Repo 'from-mac.txt' 'on m1'
  Invoke-Git $Repo add from-mac.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'on m1' | Out-Null
  Invoke-Git $Repo push -q $m1 'tmp-mac:refs/heads/mac-run/main' | Out-Null
  Invoke-Git $Repo switch -q main | Out-Null
  Invoke-Git $Repo branch -q -D tmp-mac | Out-Null
  Invoke-Git $Repo fetch -q --all | Out-Null

  # New branches only on the remotes: neither is in the local remote-tracking refs yet.
  $originSha = Invoke-Git $Repo rev-parse refs/remotes/origin/main
  $m1Sha = Invoke-Git $Repo rev-parse refs/remotes/m1/mac-run/main
  Invoke-Git $origin update-ref refs/heads/origin-only $originSha | Out-Null
  Invoke-Git $m1 update-ref refs/heads/mac-run/new $m1Sha | Out-Null
}

function Test-Text($Status, [string]$text) { return @($Status.texts) -contains $text }

function Test-Ref([string]$Repo, [string]$Ref) {
  & git -C $Repo rev-parse --verify --quiet $Ref *> $null
  return $LASTEXITCODE -eq 0
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  Assert-Ready (-not (Test-Ref $Repo 'refs/remotes/m1/mac-run/new') -and -not (Test-Ref $Repo 'refs/remotes/origin/origin-only')) `
    'the fixture already has the unfetched branches'
  Assert-Ready (Test-Ref $Repo 'refs/remotes/m1/mac-run/main') 'the fixture has no fetched m1 branch'

  Enter-Mode $App 2 'changes' 'changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.statusRead } 8000)) 'the status of main never came'
  Send-AhkKeys $App @('shift+c')
  Wait-InteractiveFocus 'branch switcher'
  $s = Wait-Status { param($s) (Test-Text $s 'origin') -and (Test-Text $s 'm1') } 8000
  Assert-Ready ($null -ne $s) 'the remote sections never loaded'

  # Typing from the field filters every section and opens the one with a match.
  Send-AhkKeys $App @('escape')
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.focus -eq 'branch switcher' -and $s.input -eq 'main' } 4000)) `
    'Escape did not close the list back to the field showing main'
  Send-AhkKeys $App @('type:fix-login')
  $s = Wait-Status { param($s) $s.input -eq 'fix-login' -and (Test-Text $s 'fix-login') } 5000
  $opens = ($null -ne $s) -and (Test-Text (Get-Status) 'origin')
  Assert-Check 'typing-opens' $opens 'typing fix-login opens the origin section with its row' `
    "input='$((Get-Status).input)' texts=$((Get-Status).texts -join ' | ')"

  # Back through Pull request to get a fresh branch switcher with its value (main).
  Send-AhkKeys $App @('escape')
  Enter-Mode $App 1 'pullRequest' 'shell'
  Enter-Mode $App 2 'changes' 'changes'
  Send-AhkKeys $App @('shift+c')
  Wait-InteractiveFocus 'branch switcher'
  Assert-Ready ($null -ne (Wait-Status { param($s) (Test-Text $s 'origin') -and (Test-Text $s 'm1') } 8000)) 'the remote sections never loaded again'

  # Collapsed rows: main, origin header, m1 header. Down enters the list on main; two more reach m1.
  Send-AhkKeys $App @('down', 'down', 'down')
  Send-AhkKeys $App @('right')
  $s = Wait-Status { param($s) Test-Text $s 'mac-run/main' } 5000
  Assert-Check 'm1-header' ($null -ne $s) 'the cursor reached the m1 header and Right opened its section' `
    "texts=$((Get-Status).texts -join ' | ')"

  Send-AhkKeys $App @('f5')
  $s = Wait-Status { param($s) Test-Text $s 'mac-run/new' } 15000
  $fetched = $null -ne $s -and (Test-Ref $Repo 'refs/remotes/m1/mac-run/new')
  Assert-Check 'f5-fetches-m1' $fetched 'F5 on m1 fetches mac-run/new into refs/remotes/m1 and the list reloads' `
    "texts=$((Get-Status).texts -join ' | ') ref=$(Test-Ref $Repo 'refs/remotes/m1/mac-run/new')"
  Save-Shot $App 'fetched'

  Assert-Check 'fetch-only-m1' (-not (Test-Ref $Repo 'refs/remotes/origin/origin-only')) `
    'only m1 was fetched: origin/origin-only is still absent' `
    "origin-only=$(Test-Ref $Repo 'refs/remotes/origin/origin-only')"
}
