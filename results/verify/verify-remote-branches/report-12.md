# Verify run

- run: 2026-12-19 14:10
- exe: C:\Users\jazzo\ws\nvimos-ops-verify-remote-branches\build\windows\x64\runner\Debug\ops.exe
- checkout: b0c0def tests: verify History remote filter and auto-fetch in the window
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| failed        | TASK-258 | ops-settings-search |    3/8 | `/` then `pdf` shows only the PDF setting; unticking it there works; a word only in a description finds the setting; Escape brings back the tab; `remote` finds the two remote-branch settings; a no-match query says so |

## verify-settings-search: failed

- task and box: TASK-258, "`/` then `pdf` shows only the PDF setting; unticking it there works; a word only in a description finds the setting; Escape brings back the tab; `remote` finds the two remote-branch settings; a no-match query says so"
- proposal: ops-settings-search
- run: 2026-12-19 14:10:57
- done: Settings: `l` to the Files tab, `/`, typed pdf, clicked the PDF control, Esc; `/`, typed recycle, Esc; `/`, typed remote, Esc; `/`, typed zzz, Esc
- expected: the field has the keys; only Preview shows for pdf and clicking the PDF row turns renderPdf on; Delete shows for recycle; Picking a remote branch and Fetch remotes automatically in History show for remote; "No setting matches zzz"; Esc brings the Files tab back
- happened:
  - search-field, held: focus='settings search' (expected / puts the keyboard in the settings search field)
  - pdf-only, held: texts=Settings \| Search settings \| FILES \| PREVIEW \| The preview of the highlighted files in Add and Ignore (v). \| Draw the first pages of a PDF \| off: a sentence and an Open button \| local (expected only the Preview (PDF) setting shows)
  - pdf-toggle, held: state='{   "modeOrder": [     "pullRequest",     "changes",     "addIgnore",     "history",     "tasks",     "repos",     "settings",     "log",     "help"   ],   "recent": [     {       "kind": "local",       "target": "C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-3e20516a/verify-settings-search/repo"     }   ],   "lastSeen": {     "C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-3e20516a/verify-settings-search/repo": 1797685856572   },   "settings": {     "settingsTab": "files"   },   "flags": {     "previewPdf": true   } }' (expected clicking the PDF setting in the results turns previewPdf on)
  - tab-restored, DID NOT HOLD: texts=Settings \| Search settings \| FILES \| PREVIEW \| The preview of the highlighted files in Add and Ignore (v). \| Draw the first pages of a PDF \| on \| local (expected Escape clears the query and the Files tab comes back)
  - stopped: check 'tab-restored' did not hold: expected Escape clears the query and the Files tab comes back; texts=Settings \| Search settings \| FILES \| PREVIEW \| The preview of the highlighted files in Add and Ignore (v). \| Draw the first pages of a PDF \| on \| local (another interactive run is on this machine, pid 23852: without the lock it shares the keyboard)
- log:
  - 14:10:56 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-3e20516a/verify-settings-search/repo  248 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: the highlight of a matched word (judged by eye in the screenshots); a Neovim backend
- keep or one-off: keep: a search that leaves a setting out hides it from the only screen that sets it, and a tab that does not come back is easy to miss
- time: 14724 ms
- screenshot: ![verify-settings-search-pdf-12.png](verify-settings-search-pdf-12.png)
- screenshot: ![verify-settings-search-pdf-on-12.png](verify-settings-search-pdf-on-12.png)
- screenshot: ![verify-settings-search-stopped-12.png](verify-settings-search-stopped-12.png)
