# Verify run

- run: 2026-12-19 13:38
- exe: C:\Users\jazzo\ws\nvimos-ops\build\windows\x64\runner\Debug\ops.exe
- checkout: c84632b away: fix the skip check, fail loudly when every model fails, name the permission
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-259 | ops-remote-branches |    6/6 | Changes and Pull request show origin and m1 as collapsed sections; Right opens one; Changes main shows its marks and no origin/main row; Pull request lists origin/main |

## verify-remote-picker-sections: verified

- task and box: TASK-259, "Changes and Pull request show origin and m1 as collapsed sections; Right opens one; Changes main shows its marks and no origin/main row; Pull request lists origin/main"
- proposal: ops-remote-branches
- run: 2026-12-19 13:39:12
- done: Changes, Shift+C; Down Down Right on origin; then Pull request, Shift+P; Down Right on origin
- expected: Changes: origin then m1 collapsed, main has the behind mark and no upstream-of row; Right opens origin (fix-login). Pull request: origin and m1 collapsed; Right opens origin and lists origin/main as upstream of main
- happened:
  - changes-sections, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-9c002305/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| main is 1 behind origin/main \| Fast-forward \| Move main forward to origin/main, no merge commit \| branch, tag or sha \| Fetch all \| ↓1 \| origin \| 1 \| m1 \| 2 \| STAGED \| 0 \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local (expected Changes shows origin then m1 as collapsed headers, no remote rows)
  - changes-fold, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-9c002305/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| main is 1 behind origin/main \| Fast-forward \| Move main forward to origin/main, no merge commit \| branch, tag or sha \| Fetch all \| ↓1 \| origin \| 1 \| m1 \| 2 \| STAGED \| 0 \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local (expected Changes shows main's behind mark (↓1) and no origin/main row)
  - changes-right-opens, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-9c002305/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| main is 1 behind origin/main \| Fast-forward \| Move main forward to origin/main, no merge commit \| branch, tag or sha \| Fetch all \| ↓1 \| origin \| 1 \| fix-login \| m1 \| 2 \| STAGED \| 0 \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local (expected Right on the origin header opens its section (fix-login shows))
  - pr-sections, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-9c002305/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| Tags \| main is 1 behind origin/main \| Fast-forward \| Move main forward to origin/main, no merge commit \| base \| branch, tag or sha \| merge \| rebase \| head \| Fetch all \| origin \| 2 \| m1 \| FILES CHANGED \| 0 \| COMMITS \| Pick two different revisions. \| local (expected Pull request shows origin and m1 as collapsed headers, no remote rows)
  - pr-right-opens, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-9c002305/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| Tags \| main is 1 behind origin/main \| Fast-forward \| Move main forward to origin/main, no merge commit \| base \| branch, tag or sha \| merge \| rebase \| head \| Fetch all \| origin \| 2 \| fix-login \| m1 \| FILES CHANGED \| 0 \| COMMITS \| Pick two different revisions. \| local (expected Right on the origin header opens it (fix-login and origin/main rows show))
  - pr-lists-origin-main, held: main boxes=1 -> 2 texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-9c002305/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| Tags \| main is 1 behind origin/main \| Fast-forward \| Move main forward to origin/main, no merge commit \| base \| branch, tag or sha \| merge \| rebase \| head \| Fetch all \| origin \| 2 \| fix-login \| m1 \| FILES CHANGED \| 0 \| COMMITS \| Pick two different revisions. \| local (expected Pull request lists origin/main (a new main row under the opened origin section))
- log:
  - 13:39:11 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-9c002305/verify-remote-picker-sections/repo  458 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: click on a header (covered by widget test); m1 section content; a Neovim backend
- keep or one-off: keep: the picker replaced the flat list, and the two uses fold differently; a regression would hide a remote or double its tracked row
- time: 9791 ms
- screenshot: ![verify-remote-picker-sections-changes-open-4.png](verify-remote-picker-sections-changes-open-4.png)
- screenshot: ![verify-remote-picker-sections-pr-open-4.png](verify-remote-picker-sections-pr-open-4.png)
