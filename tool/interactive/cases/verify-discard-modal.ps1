# Verify: TASK-142, the discard modal. Esc closes it, and Cancel and Discard both act as before:
# the file keeps its change until Discard is the button that is pressed.
#
# The selectable-and-copyable box is not judged here: it needs a mouse drag and the clipboard, which
# this harness does not send. The dialog's words are read from the probe.

$CaseInfo = @{
  task       = 'TASK-142'
  proposal   = ''
  label      = 'Esc, Cancel and Discard in the dialog'
  box        = 'the discard modal: Esc closes it; Cancel then Discard both work as before'
  did        = 'Changes: `X` on a.txt, Esc; `X` again, Tab to Cancel, Enter; `X` again, Tab to Discard, Enter'
  expected   = 'the question names a.txt and changes nothing; Esc and Cancel keep the edit; Discard reverts it'
  checks     = @('asked', 'esc-closes', 'cancel-keeps', 'discard-does')
  notCovered = 'dragging over the dialog text and copying it with Ctrl+C; the merge and archive modals; a real mouse click on the buttons; a Neovim backend'
  keep       = 'keep: an Esc that closes a question and a Cancel that keeps work are cheap to break, and a Discard that does not discard is quiet'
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

function Get-DiscardState([string]$Repo) {
  return "changed='$(Invoke-Git $Repo diff --name-only)' a.txt='$(Get-FixtureFile $Repo 'a.txt')'"
}

function Get-DialogWords {
  $s = Get-Status
  return @($s.dialog) -join ' / '
}

# Tab until the named button has the keyboard (the shared dialog focuses none of them by itself).
function Focus-DialogButton([System.Diagnostics.Process]$App, [string]$label) {
  $seen = @()
  for ($try = 0; $try -lt 6; $try++) {
    $focus = (Get-Status).focusLabel
    if ($focus -eq $label) { return }
    $seen += "'$focus'"
    Send-AhkKeys $App @('tab')
  }
  throw "no '$label' button got the keyboard (seen $($seen -join ', '))"
}

function Open-Discard([System.Diagnostics.Process]$App) {
  Send-AhkKeys $App @('shift+x')
  $s = Wait-Status { param($s) $s.dialogOpen } 5000
  Assert-Ready ($null -ne $s) '`X` did not open the discard question'
  return $s
}

function Close-And-Wait([System.Diagnostics.Process]$App) {
  Assert-Ready ($null -ne (Wait-Status { param($s) -not $s.dialogOpen } 5000)) 'the dialog did not close'
  Wait-Idle 1200
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $edited = "changed='a.txt' a.txt='my change'"
  Assert-Ready ((Get-DiscardState $Repo) -eq $edited) "the fixture is not one edited file: $(Get-DiscardState $Repo)"

  Enter-Mode $App 2 'changes' 'changes'
  Assert-Ready ($null -ne (Wait-Status { param($s) @($s.files | Where-Object { $_.path -eq 'a.txt' -and $_.unstaged }).Count })) 'a.txt never showed as changed'
  Wait-Idle 800

  $s = Open-Discard $App
  $words = Get-DialogWords
  Assert-Check 'asked' ($words.Contains('Discard changes?') -and $words.Contains('a.txt') -and $words.Contains("This can't be undone.")) `
    "the question \"Discard changes?\" naming a.txt and that it can't be undone, nothing changed yet" "dialog='$words' $(Get-DiscardState $Repo)"
  Save-Shot $App 'question'

  Send-AhkKeys $App @('escape')
  Close-And-Wait $App
  Assert-Check 'esc-closes' ((Get-DiscardState $Repo) -eq $edited) 'after Esc the edit is still there' (Get-DiscardState $Repo)

  [void](Open-Discard $App)
  Focus-DialogButton $App 'Cancel'
  Save-Shot $App 'cancel-focused'
  Send-AhkKeys $App @('enter')
  Close-And-Wait $App
  Assert-Check 'cancel-keeps' ((Get-DiscardState $Repo) -eq $edited) 'after Cancel the edit is still there' (Get-DiscardState $Repo)

  [void](Open-Discard $App)
  Focus-DialogButton $App 'Discard'
  Save-Shot $App 'discard-focused'
  Send-AhkKeys $App @('enter')
  Close-And-Wait $App
  $done = "changed='' a.txt='committed'"
  Assert-Check 'discard-does' ((Get-DiscardState $Repo) -eq $done) $done (Get-DiscardState $Repo)
  Save-Shot $App 'discarded'
}
