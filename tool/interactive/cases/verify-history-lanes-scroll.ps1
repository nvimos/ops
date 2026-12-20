# Verify: TASK-420, the Lanes view pans sideways with the mouse when the branches exceed the
# view. A real drag over the lanes moves a pill left and a drag back moves it right again.
# Real ops.exe window, real pointer.

$CaseInfo = @{
  task       = 'TASK-420'
  proposal   = 'ops-history-lanes'
  label      = 'a mouse drag pans the lanes and back'
  box        = 'the lanes exceed the view: dragging with the mouse pans them'
  did        = 'History (Alt+4), v to the Lanes view; dragged a pill in the middle of the pane left 200 px, then right 200 px'
  expected   = 'the pill moves left with the first drag and right again with the second'
  checks     = @('panned', 'back')
  notCovered = 'the wheel (the key sender has no wheel token); dragging the scrollbar thumb; the pill tap and its menu after a drag'
  keep       = 'keep: with many branches the far columns are reachable only by panning, and a drag over the pills is easy to lose to their tap'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'lanes'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  # Twelve branches, each one commit off main and unmerged: one column each, wider than the window.
  for ($i = 1; $i -le 12; $i++) {
    Invoke-Git $Repo switch -q -c "b$i" main | Out-Null
    Set-FixtureFile $Repo "b$i.txt" "branch $i"
    Invoke-Git $Repo add "b$i.txt" | Out-Null
    Invoke-Git $Repo commit -q -m "b$i" | Out-Null
    Invoke-Git $Repo switch -q main | Out-Null
  }
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  Enter-Mode $App 4 'history' 'history'

  # v steps Graph -> Unmerged -> Lanes (the view bar's buttons drop their labels in a narrow
  # window). A key can be lost while the view loads, so press until the lanes show; the title is
  # the lanes' own (the map's legend also starts with the branch count).
  $ready = $null
  for ($try = 0; $try -lt 6 -and $null -eq $ready; $try++) {
    Send-AhkKeys $App @('v')
    $ready = Wait-Status { param($s) @($s.texts | Where-Object { $_ -like 'Lanes off*' }).Count -gt 0 } 4000
  }
  Assert-Ready ($null -ne $ready) "the lanes never loaded: texts=$((Get-Status).texts -join ' | ')"

  # The probe has every laid-out word, on screen or not, so a pill's x is its place even when it
  # is clipped; the drag starts from one in the middle of the pane, not under the rail.
  function PillX([string]$n) { return [double](@((Get-Status).boxes | Where-Object { $_.t -eq $n })[0].x) }
  function AnyPill {
    return @((Get-Status).boxes | Where-Object { $_.t -match '^b\d+$' -and [double]$_.x -gt 100 -and [double]$_.x -lt 300 } |
        Sort-Object { [Math]::Abs([double]$_.x - 200) })[0]
  }

  # Drag a pill in the middle of the pane by $dx. Another window can take the foreground in the
  # middle of a drag (the runner retries its activation for the same reason), so a drag that moved
  # nothing is tried again; one that never moves still fails every try.
  function DragMoves([int]$dx) {
    $name = ''
    $before = 0.0
    for ($try = 0; $try -lt 4; $try++) {
      $pill = AnyPill
      Assert-Ready ($null -ne $pill) "no branch pill in the middle of the pane: boxes=$(@((Get-Status).boxes | ForEach-Object { "$($_.t)@$($_.x)" }) -join ' ')"
      $name = [string]$pill.t
      $before = [double]$pill.x
      $p = Get-StatusBoxPoint (Get-Status) $pill
      Send-AhkKeys $App @("drag:$($p.X),$($p.Y),$($p.X + $dx),$($p.Y)")
      Wait-Idle 600
      $now = PillX $name
      if (($dx -lt 0 -and $now -lt $before - 50) -or ($dx -gt 0 -and $now -gt $before + 50)) {
        return @{ name = $name; before = $before; after = $now; tries = $try + 1 }
      }
    }
    return @{ name = $name; before = $before; after = (PillX $name); tries = 4 }
  }

  $left = DragMoves -200
  Assert-Check 'panned' ($left.after -lt $left.before - 50) "the pill $($left.name) moves left with the drag (was $($left.before))" "now $($left.after), $($left.tries) try(ies)"
  Save-Shot $App 'panned'

  $right = DragMoves 200
  Assert-Check 'back' ($right.after -gt $right.before + 50) "the pill $($right.name) moves right with the drag (was $($right.before))" "now $($right.after), $($right.tries) try(ies)"
}
