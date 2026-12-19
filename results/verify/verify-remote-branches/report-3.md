# Verify run

- run: 2026-12-19 13:38
- exe: C:\Users\jazzo\ws\nvimos-ops\build\windows\x64\runner\Debug\ops.exe
- checkout: c84632b away: fix the skip check, fail loudly when every model fails, name the permission
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-261 | ops-remote-branches |    3/3 | base `main` behind `origin/main`: the bar asks; Fast-forward moves `main`, the list updates |

## verify-pr-remote-fast-forward: verified

- task and box: TASK-261, "base `main` behind `origin/main`: the bar asks; Fast-forward moves `main`, the list updates"
- proposal: ops-remote-branches
- run: 2026-12-19 13:38:44
- done: Pull request on main..topic with main 1 behind origin/main; clicked Fast-forward
- expected: the bar reads "main is 1 behind origin/main" and the list shows upstream.txt; after the click main is at origin/main, the bar goes and upstream.txt leaves the comparison
- happened:
  - bar, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-b9058f44/verify-pr-remote-fast-forward/repo \| main \| Unified \| Split \| Merge \| Tags \| main is 1 behind origin/main \| Fast-forward \| base \| branch, tag or sha \| merge \| rebase \| head \| FILES CHANGED \| 2 \| +2 −0 \| + \| topic.txt \| 1 \| upstream.txt \| COMMITS \| b77fa2f \| topic work \| 76176d2 \| upstream change \| +1 \| −0 \| Line 1   +1 \| on topic \| local (expected the bar reads "main is 1 behind origin/main" and the file list shows topic.txt and upstream.txt)
  - moved, held: main=76176d2 origin/main=76176d2 branch='main' (expected Fast-forward moves main to origin/main and leaves it checked out)
  - list-updates, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-b9058f44/verify-pr-remote-fast-forward/repo \| main \| Unified \| Split \| Merge \| Tags \| base \| branch, tag or sha \| merge \| rebase \| head \| FILES CHANGED \| 1 \| +1 −0 \| + \| topic.txt \| COMMITS \| b77fa2f \| topic work \| +1 \| −0 \| Line 1   +1 \| on topic \| local (expected the bar goes and the comparison reloads without upstream.txt)
- log:
  - 13:38:42 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-b9058f44/verify-pr-remote-fast-forward/repo  496 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: Cancel and the close button (widget test); a dirty base (widget and verify-remote-fast-forward); a Neovim backend
- keep or one-off: keep: the bar is offered from a local base, and a fast-forward of a base not on screen would leave the file list stale
- time: 8645 ms
- screenshot: ![verify-pr-remote-fast-forward-bar-3.png](verify-pr-remote-fast-forward-bar-3.png)
- screenshot: ![verify-pr-remote-fast-forward-forwarded-3.png](verify-pr-remote-fast-forward-forwarded-3.png)
