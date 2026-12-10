# Verify: TASK-266, "Ops open on a copy follows each change". `make planning-churn` is played here by
# the case itself: it ticks and unticks boxes in the task files on disk, as an agent at work would,
# while Ops shows the Tasks mode, and reads what Ops holds from the status file (`tasks`).

$CaseInfo = @{
  task       = 'TASK-266'
  proposal   = 'ops-snappy-planning-churn'
  label      = 'Ops follows planning files changing on disk'
  box        = '`make planning-churn dir=<a temp copy of nvimos-meta>` prints one line per toggled box, and Ops open on that copy follows each change'
  did        = 'Tasks mode open on a repository with three tasks; the case ticked a box, then toggled 14 random boxes 250-700 ms apart (seed 266), then renamed a task and added a task file, all on disk'
  expected   = 'after each step the tasks Ops holds (title, status, ticked and total boxes) match the files on disk, with no key pressed and no restart'
  checks     = @('follows-tick', 'follows-churn', 'follows-edit-and-add')
  notCovered = 'the tool tool/planning_churn.dart itself or its output lines (covered by test/planning_churn_test.dart); the frame times (make snappy-app); typing in the filter or moving the list while the files change; what the list rows look like, only the tasks Ops holds are read; a Neovim backend; a folder outside the repository'
  keep       = 'one-off: retire once the result is recorded in TASK-266'
  timeout    = 90
}

function New-TaskText([string]$n, [string]$title, [string]$status) {
  return @"
---
id: TASK-$n
title: $title
status: $status
assignee: []
labels: []
dependencies: []
---

## Description

Task $n.

## Acceptance Criteria
<!-- AC:BEGIN -->
- [ ] #1 first
- [ ] #2 second
<!-- AC:END -->

## Verify

- [ ] hands-on one
- [ ] hands-on two
- [ ] hands-on three
"@
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'backlog/tasks') | Out-Null
  Set-FixtureFile $Repo 'backlog/tasks/task-1 - one.md' (New-TaskText '1' 'one' 'To Do')
  Set-FixtureFile $Repo 'backlog/tasks/task-2 - two.md' (New-TaskText '2' 'two' 'In Progress')
  Set-FixtureFile $Repo 'backlog/tasks/task-3 - three.md' (New-TaskText '3' 'three' 'To Do')
  Invoke-Git $Repo add -A | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
}

# One checkbox of the file flipped: $nth counts every `- [ ]` / `- [x]` line in the file.
function Switch-Box([string]$path, [int]$nth) {
  $lines = [IO.File]::ReadAllLines($path)
  $seen = -1
  for ($i = 0; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -match '^- \[( |x)\] ') {
      $seen++
      if ($seen -eq $nth) {
        $lines[$i] = if ($Matches[1] -eq ' ') { $lines[$i] -replace '^- \[ \]', '- [x]' } else { $lines[$i] -replace '^- \[x\]', '- [ ]' }
        break
      }
    }
  }
  [IO.File]::WriteAllText($path, (($lines -join "`n") + "`n"))
}

# What the files on disk say, in the form of the probe's line: "id title status acc=a/b ver=a/b".
function Get-DiskTasks([string]$Repo) {
  $out = @{}
  foreach ($f in Get-ChildItem -LiteralPath (Join-Path $Repo 'backlog/tasks') -Filter 'task-*.md') {
    $text = [IO.File]::ReadAllText($f.FullName)
    $id = [regex]::Match($text, '(?m)^id: (\S+)').Groups[1].Value
    $title = [regex]::Match($text, '(?m)^title: (.*?)\s*$').Groups[1].Value
    $status = [regex]::Match($text, '(?m)^status: (.*?)\s*$').Groups[1].Value
    $ac = [regex]::Match($text, '(?s)## Acceptance Criteria(.*?)## Verify').Groups[1].Value
    $ve = $text.Substring($text.IndexOf('## Verify'))
    $count = { param($t, $mark) ([regex]::Matches($t, "(?m)^- \[$mark\] ")).Count }
    $a = & $count $ac 'x'; $aAll = $a + (& $count $ac ' ')
    $v = & $count $ve 'x'; $vAll = $v + (& $count $ve ' ')
    $out[$id] = "$title|$status|acc=$a/$aAll|ver=$v/$vAll"
  }
  return $out
}

# The same, from the status file.
function Get-ProbeTasks($s) {
  $out = @{}
  foreach ($t in @($s.tasks)) {
    $out[$t.id] = "$($t.title)|$($t.status)|acc=$($t.acceptance[0])/$($t.acceptance[1])|ver=$($t.verify[0])/$($t.verify[1])"
  }
  return $out
}

# Empty when Ops holds exactly what the disk holds, else the first difference.
function Get-TaskDiff([string]$Repo, $s) {
  $disk = Get-DiskTasks $Repo
  $app = Get-ProbeTasks $s
  foreach ($id in ($disk.Keys | Sort-Object)) {
    if (-not $app.ContainsKey($id)) { return "$id missing in Ops" }
    if ($app[$id] -ne $disk[$id]) { return "$id disk '$($disk[$id])' Ops '$($app[$id])'" }
  }
  foreach ($id in $app.Keys) { if (-not $disk.ContainsKey($id)) { return "$id only in Ops" } }
  return ''
}

function Wait-TasksMatch([string]$Repo, [int]$ms) {
  $s = Wait-Status { param($s) -not (Get-TaskDiff $Repo $s) } $ms
  if ($null -ne $s) { return '' }
  return Get-TaskDiff $Repo (Get-Status)
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $dir = Join-Path $Repo 'backlog/tasks'

  Send-AhkKeys $App @('alt+5')
  Wait-InteractiveMode 'tasks'
  $first = Wait-TasksMatch $Repo 15000
  Assert-Ready (-not $first -and @((Get-Status).tasks).Count -eq 3) "Ops did not load the three tasks first: $first"
  Save-Shot $App 'before'

  # One tick, alone.
  Switch-Box (Join-Path $dir 'task-1 - one.md') 3
  $diff = Wait-TasksMatch $Repo 10000
  Assert-Check 'follows-tick' (-not $diff) 'task 1 shows one Verify box ticked after the file changed on disk' $(if ($diff) { $diff } else { 'matched: ' + (Get-ProbeTasks (Get-Status))['TASK-1'] })

  # The churn: random box, random task, 250-700 ms apart; the same shape as tool/planning_churn.dart.
  $rng = [System.Random]::new(266)
  $files = @(Get-ChildItem -LiteralPath $dir -Filter 'task-*.md')
  for ($i = 0; $i -lt 14; $i++) {
    Switch-Box $files[$rng.Next($files.Count)].FullName $rng.Next(5)
    Start-Sleep -Milliseconds $rng.Next(250, 700)
  }
  $diff = Wait-TasksMatch $Repo 15000
  Assert-Check 'follows-churn' (-not $diff) 'after 14 toggles every task in Ops matches its file' $(if ($diff) { $diff } else { 'all three matched' })
  Save-Shot $App 'after-churn'

  # What the churn does not do: a title and status edit, and a new task file.
  $two = Join-Path $dir 'task-2 - two.md'
  [IO.File]::WriteAllText($two, ([IO.File]::ReadAllText($two) -replace '(?m)^title: two', 'title: two renamed' -replace '(?m)^status: In Progress', 'status: Done'))
  [IO.File]::WriteAllText((Join-Path $dir 'task-4 - four.md'), (New-TaskText '4' 'four' 'To Do') + "`n")
  $diff = Wait-TasksMatch $Repo 15000
  Assert-Check 'follows-edit-and-add' (-not $diff) 'task 2 renamed and Done, task 4 present' $(if ($diff) { $diff } else { "$(@((Get-Status).tasks).Count) tasks, matched" })
  Save-Shot $App 'after-edit'
}
