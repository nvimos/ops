# Verify: TASK-186, "`git commit` in a terminal shows up in Changes". The commit is made by another
# process while the window gets no key and no click.

$CaseInfo = @{
  task       = 'TASK-186'
  proposal   = 'purrage-local-git-backend'
  box        = 'manual: `git commit` in a terminal shows up in Changes'
  did        = 'opened Changes with a.txt staged, then ran git commit from the runner; no key or click after that'
  expected   = 'a.txt leaves the status Changes shows within 15 s'
  checks     = @('listed-before', 'left-after')
  notCovered = 'the rows as drawn (the probe reads the status the list is built from; see the screenshots); History; a commit made while another mode is shown; a Neovim backend'
  keep       = 'one-off: the watcher has its own tests; this only shows once that the built app runs it'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'a.txt' 'committed'
  Invoke-Git $Repo add a.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  Set-FixtureFile $Repo 'a.txt' 'my change'
  Invoke-Git $Repo add a.txt | Out-Null
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  Enter-Mode $App 2 'changes' 'changes'
  $s = Wait-Status { param($s) @($s.files | Where-Object { $_.path -eq 'a.txt' -and $_.staged }).Count }
  Assert-Ready ($null -ne $s) 'a.txt never showed as staged, so its leaving would prove nothing'
  Assert-Check 'listed-before' $true 'a.txt listed as staged' "files: $(ConvertTo-Json -Compress -InputObject @($s.files))"
  Wait-Idle 1500
  Save-Shot $App 'before'

  Invoke-Git $Repo commit -q -m 'from a terminal' | Out-Null
  Assert-Ready ((Invoke-Git $Repo log -1 '--format=%s') -eq 'from a terminal') 'the outside commit did not happen'
  $s = Wait-Status { param($s) $s.statusRead -and @($s.files).Count -eq 0 } 15000
  Save-Shot $App 'after'
  Assert-Check 'left-after' ($null -ne $s) 'no file listed any more' "files: $(ConvertTo-Json -Compress -InputObject @((Get-Status).files))"
}
