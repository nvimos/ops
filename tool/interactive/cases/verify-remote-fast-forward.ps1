# Verify: TASK-260, a checked-out branch behind its upstream. The bar asks before the fast-forward
# touches an edited file; Stash and fast-forward moves the branch and keeps the work in a stash.

$CaseInfo = @{
  task       = 'TASK-260'
  proposal   = 'ops-remote-branches'
  label      = 'a fast-forward asks and stashes'
  box        = 'checked-out branch behind its upstream: the bar asks; Fast-forward updates the working tree'
  did        = 'Changes with a.txt edited, clicked Fast-forward, then Stash and fast-forward'
  expected   = 'the question names a.txt; after it, HEAD is origin/main and a.txt is the upstream text, with the edit stashed'
  checks     = @('asked', 'forwarded', 'kept-work')
  notCovered = 'Fast-forward and discard; a remote that cannot be fetched; a Neovim backend'
  keep       = 'keep: a fast-forward writes the working tree, and the stash is the only copy of the edit'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'a.txt' 'base'
  Invoke-Git $Repo add a.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  $bare = Join-Path (Split-Path -Parent $Repo) 'origin.git'
  New-Item -ItemType Directory -Force -Path $bare | Out-Null
  $out = & git init --bare -q -b main $bare 2>&1
  if ($LASTEXITCODE -ne 0) { throw "git init --bare failed: $($out -join ' ')" }
  Invoke-Git $Repo remote add origin $bare | Out-Null
  Invoke-Git $Repo push -q -u origin main | Out-Null

  $other = Join-Path (Split-Path -Parent $Repo) 'other'
  $clone = & git clone -q $bare $other 2>&1
  if ($LASTEXITCODE -ne 0) { throw "git clone failed: $($clone -join ' ')" }
  Invoke-Git $other config user.name 'Verify Run' | Out-Null
  Invoke-Git $other config user.email 'verify@test.local' | Out-Null
  Set-FixtureFile $other 'a.txt' 'upstream'
  Invoke-Git $other add a.txt | Out-Null
  Invoke-Git $other commit -q -m 'upstream change' | Out-Null
  Invoke-Git $other push -q origin main | Out-Null

  Invoke-Git $Repo fetch -q origin | Out-Null
  Set-FixtureFile $Repo 'a.txt' 'mine'
}

function Get-State([string]$Repo) {
  return "branch='$(Invoke-Git $Repo rev-parse --abbrev-ref HEAD)' head='$(Invoke-Git $Repo rev-parse --short HEAD)' origin='$(Invoke-Git $Repo rev-parse --short refs/remotes/origin/main)' a.txt='$(Get-FixtureFile $Repo 'a.txt')' stashes='$(Invoke-Git $Repo stash list)'"
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $root = Get-UiaRoot $App.MainWindowHandle
  $upstreamSha = Invoke-Git $Repo rev-parse refs/remotes/origin/main

  Enter-Mode $App 2 'changes' 'changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.files | Where-Object { $_.path -eq 'a.txt' -and $_.unstaged }).Count })) 'a.txt never showed as changed'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.texts) -contains 'Fast-forward' } 8000)) 'the fast-forward bar never showed'

  Click-Uia $App $root 'Fast-forward'
  $s = Wait-Status { param($s) $s.dialogOpen } 8000
  $words = if ($s) { @($s.dialog) -join ' / ' } else { '' }
  Assert-Check 'asked' ($null -ne $s -and $words.Contains('Fast-forward main?') -and $words.Contains('a.txt')) `
    'the question "Fast-forward main?" names a.txt before the working tree is touched' "dialog='$words' $(Get-State $Repo)"
  Save-Shot $App 'question'

  Click-Uia $App $root 'Stash and fast-forward'
  # Both: HEAD and the working tree are written one after the other, and a check between the two
  # failed (the corner window, 2026-12-10: HEAD moved, a.txt not yet).
  [void](Wait-Status { (Invoke-Git $Repo rev-parse HEAD) -eq $upstreamSha -and (Get-FixtureFile $Repo 'a.txt') -eq 'upstream' } 12000)
  $state = Get-State $Repo
  $head = Invoke-Git $Repo rev-parse HEAD
  $text = Get-FixtureFile $Repo 'a.txt'
  Assert-Check 'forwarded' ($head -eq $upstreamSha -and $text -eq 'upstream') `
    'HEAD is origin/main and a.txt is the upstream text' "$state seen: head=$head upstream=$upstreamSha a.txt='$text'"
  Assert-Check 'kept-work' ((Invoke-Git $Repo stash list) -ne '') 'the edit is in a stash' $state
  Save-Shot $App 'forwarded'
}
