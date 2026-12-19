# Verify: TASK-258, the Settings search. `/` takes the keyboard to the field; while it has text
# every tab's matches show and nothing else; a word only a description carries finds its setting;
# no match says so; Esc clears the search and brings back the tab that was open.

$CaseInfo = @{
  task       = 'TASK-258'
  proposal   = 'ops-settings-search'
  label      = '`/` filters Settings; Esc restores the tab'
  box        = '`/` then `pdf` shows only the PDF setting; unticking it there works; a word only in a description finds the setting; Escape brings back the tab; `remote` finds the two remote-branch settings; a no-match query says so'
  did        = 'Settings: `l` to the Files tab, `/`, typed pdf, clicked the PDF control, Esc; `/`, typed recycle, Esc; `/`, typed remote, Esc; `/`, typed zzz, Esc'
  expected   = 'the field has the keys; only Preview shows for pdf and clicking the PDF row turns renderPdf on; Delete shows for recycle; Picking a remote branch and Fetch remotes automatically in History show for remote; "No setting matches zzz"; Esc brings the Files tab back'
  checks     = @('search-field', 'pdf-only', 'pdf-toggle', 'description-word', 'remote-settings', 'no-match', 'tab-restored', 'no-match-cleared')
  notCovered = 'the highlight of a matched word (judged by eye in the screenshots); a Neovim backend'
  keep       = 'keep: a search that leaves a setting out hides it from the only screen that sets it, and a tab that does not come back is easy to miss'
  timeout    = 90
}

function Setup-Case {
  param([string]$Repo)
  New-FixtureRepo $Repo
  Set-FixtureFile $Repo 'README.md' 'settings search'
  Invoke-Git $Repo add README.md | Out-Null
  Invoke-Git $Repo commit -q -m 'start' | Out-Null
}

function Test-Text($Status, [string]$text) {
  return @($Status.texts) -contains $text
}

function Test-TextLike($Status, [string]$pattern) {
  return @($Status.texts | Where-Object { $_ -like $pattern }).Count -gt 0
}

function Run-Case {
  param([System.Diagnostics.Process]$App, [string]$Repo)
  $root = Get-UiaRoot $App.MainWindowHandle
  Send-AhkKeys $App @('alt+7')
  Wait-InteractiveMode 'settings'
  Wait-Idle 600
  # The mode opens with the tab row as its first stop, but Alt+7 can land on the page instead;
  # Shift+Tab there is the page's own way back to the tab row, Enter is the rail's way in.
  for ($try = 0; $try -lt 4 -and (Get-Status).focus -ne 'settings tabs'; $try++) {
    if ((Get-Status).focus -eq 'settings') { Send-AhkKeys $App @('shift+tab') } else { Send-AhkKeys $App @('enter') }
    Wait-Idle 400
  }
  Assert-Ready ((Get-Status).focus -eq 'settings tabs') "the tab row never got the keyboard (focus '$((Get-Status).focus)')"
  Assert-Ready ($null -ne (Wait-Status { param($s) Test-Text $s 'EDITOR' } 8000)) 'the Opening tab never showed'

  # The tab to come back to: Files (Confirm and Delete), not Opening (Crawl limit).
  Send-AhkKeys $App @('l')
  Assert-Ready ($null -ne (Wait-Status { param($s) Test-Text $s 'CONFIRM' } 4000)) 'the Files tab never showed'
  Wait-Idle 400

  Send-AhkKeys $App @('type:/')
  $s = Wait-Status { param($s) $s.focus -eq 'settings search' } 4000
  Assert-Check 'search-field' ($null -ne $s) '/ puts the keyboard in the settings search field' "focus='$((Get-Status).focus)'"

  Send-AhkKeys $App @('type:pdf')
  $s = Wait-Status { param($s) Test-Text $s 'DRAW THE FIRST PAGES OF A PDF' } 5000
  Assert-Ready ($null -ne $s) 'the PDF setting never showed for pdf'
  $s = Get-Status
  $only = (Test-Text $s 'PREVIEW') -and -not (Test-Text $s 'CRAWL LIMIT') -and -not (Test-Text $s 'CONFIRM') -and -not (Test-Text $s 'DELETE')
  Assert-Check 'pdf-only' $only 'only the Preview (PDF) setting shows' "texts=$(@($s.texts) -join ' | ')"
  Save-Shot $App 'pdf'

  # The control works in place while the search is active: clicking the PDF row writes the flag.
  $statePath = Join-Path $env:APPDATA 'nvimos\state.json'
  Click-Uia $App $root 'Draw the first pages of a PDF'
  $on = $false
  for ($try = 0; $try -lt 20 -and -not $on; $try++) {
    Start-Sleep -Milliseconds 150
    if (Test-Path -LiteralPath $statePath) {
      try { $on = ((Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json).flags.previewPdf -eq $true) } catch {}
    }
  }
  Assert-Check 'pdf-toggle' $on 'clicking the PDF setting in the results turns previewPdf on' `
    "state='$(if (Test-Path -LiteralPath $statePath) { Get-Content -LiteralPath $statePath -Raw } else { '<no state file>' })'"
  Save-Shot $App 'pdf-on'

  # Clicking a result unfocuses the search field (desktop tap-outside); click it again before Escape.
  if ((Get-Status).focus -ne 'settings search') {
    Click-Uia $App $root 'Search settings'
    Assert-Ready ($null -ne (Wait-Status { param($s) $s.focus -eq 'settings search' } 4000)) 'the search field did not take the keyboard after clicking the result'
  }
  Send-AhkKeys $App @('escape')
  $s = Wait-Status { param($s) (Test-Text $s 'CONFIRM') -and (Test-Text $s 'Opening') } 4000
  # The tab row is back (Opening, Files, ...), and the page under it is Files: Confirm and Delete
  # show, Crawl limit (Opening) does not.
  $restored = ($null -ne $s) -and (Test-Text (Get-Status) 'DELETE') -and -not (Test-Text (Get-Status) 'CRAWL LIMIT')
  Assert-Check 'tab-restored' $restored 'Escape clears the query and the Files tab comes back' "texts=$((Get-Status).texts -join ' | ')"
  Wait-Idle 400

  Send-AhkKeys $App @('type:/')
  [void](Wait-Status { param($s) $s.focus -eq 'settings search' } 4000)
  Send-AhkKeys $App @('type:recycle')
  $s = Wait-Status { param($s) Test-Text $s 'TO THE TRASH' } 5000
  $found = ($null -ne $s) -and (Test-Text (Get-Status) 'DELETE') -and -not (Test-Text (Get-Status) 'PREVIEW')
  Assert-Check 'description-word' $found 'recycle (only in the Delete description) finds Delete and its choices' "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'recycle'
  Send-AhkKeys $App @('escape')
  Wait-Idle 500

  Send-AhkKeys $App @('type:/')
  [void](Wait-Status { param($s) $s.focus -eq 'settings search' } 4000)
  Send-AhkKeys $App @('type:remote')
  $s = Wait-Status { param($s) (Test-Text $s 'PICKING A REMOTE BRANCH') -and (Test-Text $s 'FETCH REMOTES AUTOMATICALLY IN HISTORY') } 5000
  $remoteOk = ($null -ne $s) -and -not (Test-Text (Get-Status) 'DELETE') -and -not (Test-Text (Get-Status) 'PREVIEW')
  Assert-Check 'remote-settings' $remoteOk 'remote finds the two remote-branch settings only' "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'remote'
  Send-AhkKeys $App @('escape')
  Wait-Idle 500

  Send-AhkKeys $App @('type:/')
  [void](Wait-Status { param($s) $s.focus -eq 'settings search' } 4000)
  Send-AhkKeys $App @('type:zzz')
  $s = Wait-Status { param($s) @($s.texts | Where-Object { $_ -like 'No setting matches*' }).Count -gt 0 } 5000
  Assert-Check 'no-match' ($null -ne $s) 'a query with no match says "No setting matches zzz"' "texts=$((Get-Status).texts -join ' | ')"
  Save-Shot $App 'no-match'
  Send-AhkKeys $App @('escape')
  $s = Wait-Status { param($s) (Test-Text $s 'CONFIRM') -and (Test-Text $s 'DELETE') -and -not (Test-Text $s 'No setting matches zzz') } 4000
  Assert-Check 'no-match-cleared' ($null -ne $s) 'Escape clears the no-match query and the tabs come back' "texts=$((Get-Status).texts -join ' | ')"
  Wait-Idle 400
}
