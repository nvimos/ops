# Verify run

- run: 2026-12-19 14:11
- exe: C:\Users\jazzo\ws\nvimos-ops-verify-remote-branches\build\windows\x64\runner\Debug\ops.exe
- checkout: b0c0def tests: verify History remote filter and auto-fetch in the window
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-258 | ops-settings-search |    8/8 | `/` then `pdf` shows only the PDF setting; unticking it there works; a word only in a description finds the setting; Escape brings back the tab; `remote` finds the two remote-branch settings; a no-match query says so |

## verify-settings-search: verified

- task and box: TASK-258, "`/` then `pdf` shows only the PDF setting; unticking it there works; a word only in a description finds the setting; Escape brings back the tab; `remote` finds the two remote-branch settings; a no-match query says so"
- proposal: ops-settings-search
- run: 2026-12-19 14:12:02
- done: Settings: `l` to the Files tab, `/`, typed pdf, clicked the PDF control, Esc; `/`, typed recycle, Esc; `/`, typed remote, Esc; `/`, typed zzz, Esc
- expected: the field has the keys; only Preview shows for pdf and clicking the PDF row turns renderPdf on; Delete shows for recycle; Picking a remote branch and Fetch remotes automatically in History show for remote; "No setting matches zzz"; Esc brings the Files tab back
- happened:
  - search-field, held: focus='settings search' (expected / puts the keyboard in the settings search field)
  - pdf-only, held: texts=Settings \| Search settings \| FILES \| PREVIEW \| The preview of the highlighted files in Add and Ignore (v). \| Draw the first pages of a PDF \| off: a sentence and an Open button \| local (expected only the Preview (PDF) setting shows)
  - pdf-toggle, held: state='{   "modeOrder": [     "pullRequest",     "changes",     "addIgnore",     "history",     "tasks",     "repos",     "settings",     "log",     "help"   ],   "recent": [     {       "kind": "local",       "target": "C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-e22aa9fd/verify-settings-search/repo"     }   ],   "lastSeen": {     "C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-e22aa9fd/verify-settings-search/repo": 1797685921982   },   "settings": {     "settingsTab": "files"   },   "flags": {     "previewPdf": true   } }' (expected clicking the PDF setting in the results turns previewPdf on)
  - tab-restored, held: texts=Settings \| Search settings \| Opening \| Files \| Git \| Window \| DELETE \| Where the Delete action of Add and Ignore puts a file. \| To the trash \| the Recycle Bin, the Trash \| For good \| no way back \| CONFIRM \| Whether Delete asks before it acts. \| Ask first \| a dialog names what goes \| At once \| no question \| PREVIEW \| The preview of the highlighted files in Add and Ignore (v). \| Draw the first pages of a PDF \| on \| local (expected Escape clears the query and the Files tab comes back)
  - description-word, held: texts=Settings \| Search settings \| FILES \| DELETE \| Where the Delete action of Add and Ignore puts a file. \| To the trash \| the Recycle Bin, the Trash \| For good \| no way back \| local (expected recycle (only in the Delete description) finds Delete and its choices)
  - remote-settings, held: texts=Settings \| Search settings \| GIT \| PICKING A REMOTE BRANCH \| What picking a remote branch that no local branch tracks does (Changes). \| Detach \| Check out the commit, detached; nothing is created \| Track it \| Make a local branch of the same name that tracks it \| Ask \| A question each time: a name for the new branch, or detach \| for this repository only \| FETCH REMOTES AUTOMATICALLY IN HISTORY \| Fetch every remote by itself while History is shown. \| On \| remotes are fetched in the background \| Off \| only the fetch button fetches \| local (expected remote finds the two remote-branch settings only)
  - no-match, held: texts=Settings \| Search settings \| No setting matches zzz \| local (expected a query with no match says "No setting matches zzz")
  - no-match-cleared, held: texts=Settings \| Search settings \| Opening \| Files \| Git \| Window \| DELETE \| Where the Delete action of Add and Ignore puts a file. \| To the trash \| the Recycle Bin, the Trash \| For good \| no way back \| CONFIRM \| Whether Delete asks before it acts. \| Ask first \| a dialog names what goes \| At once \| no question \| PREVIEW \| The preview of the highlighted files in Add and Ignore (v). \| Draw the first pages of a PDF \| on \| local (expected Escape clears the no-match query and the tabs come back)
- log:
  - 14:12:01 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-e22aa9fd/verify-settings-search/repo  378 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: the highlight of a matched word (judged by eye in the screenshots); a Neovim backend
- keep or one-off: keep: a search that leaves a setting out hides it from the only screen that sets it, and a tab that does not come back is easy to miss
- time: 23167 ms
- screenshot: ![verify-settings-search-pdf-13.png](verify-settings-search-pdf-13.png)
- screenshot: ![verify-settings-search-pdf-on-13.png](verify-settings-search-pdf-on-13.png)
- screenshot: ![verify-settings-search-recycle-13.png](verify-settings-search-recycle-13.png)
- screenshot: ![verify-settings-search-remote-13.png](verify-settings-search-remote-13.png)
- screenshot: ![verify-settings-search-no-match-13.png](verify-settings-search-no-match-13.png)
