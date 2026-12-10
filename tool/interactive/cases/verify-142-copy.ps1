# Verify: TASK-142, the text of a modal is selectable. A drag across the discard question's title
# and text, then Ctrl+C, puts both on the clipboard. The drag is a real pointer path.

$CaseInfo = @{
  task       = 'TASK-142'
  proposal   = ''
  label      = 'drag the modal''s words and copy them'
  box        = 'Changes, discard a hunk; drag over "Discard changes?" and the text below it; Ctrl+C'
  did        = 'Changes: `X` on a.txt, dragged from the title through the text, Ctrl+C'
  expected   = 'the clipboard holds both the title and the warning text'
  checks     = @('copied')
  notCovered = 'the merge and archive modals; New task and New change; pasting elsewhere; a Neovim backend'
  keep       = 'keep: the title and text are one drag, and a SelectionArea that only covers one of them is easy to break'
  timeout    = 60
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'a.txt' 'committed'
  Invoke-Git $Repo add a.txt | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
  Set-FixtureFile $Repo 'a.txt' 'my change'
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $root = Get-UiaRoot $App.MainWindowHandle
  Enter-Mode $App 2 'changes' 'changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.files | Where-Object { $_.path -eq 'a.txt' -and $_.unstaged }).Count })) 'a.txt never showed as changed'
  Wait-Idle 600
  Send-AhkKeys $App @('shift+x')
  Assert-Ready ($null -ne (Wait-Status { param($s) $s.dialogOpen } 5000)) 'the discard question never opened'

  Drag-Uia $App $root 'Discard changes?' "This can't be undone."
  Save-Shot $App 'selected'
  Send-AhkKeys $App @('ctrl+c')
  Wait-Idle 500
  $clip = Get-Clipboard
  Assert-Check 'copied' ($clip.Contains('Discard changes?') -and $clip.Contains("can't be undone")) `
    'the clipboard holds the title and the warning' "clipboard='$clip'"
}
