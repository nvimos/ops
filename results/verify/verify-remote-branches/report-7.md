# Verify run

- run: 2026-12-19 13:50
- exe: C:\Users\jazzo\ws\nvimos-ops-verify-remote-branches\build\windows\x64\runner\Debug\ops.exe
- checkout: bdf1119 tests: prove per-repository Track it end to end
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-261 | ops-remote-branches |    4/4 | base `origin/main`, head `m1/mac-run/main`: the file list is the comparison; Merge and Rebase dimmed with a clear tooltip |

## verify-pr-remote-refs: verified

- task and box: TASK-261, "base `origin/main`, head `m1/mac-run/main`: the file list is the comparison; Merge and Rebase dimmed with a clear tooltip"
- proposal: ops-remote-branches
- run: 2026-12-19 13:50:31
- done: Pull request: i, Down, Escape, typed origin/main, Enter; typed m1/mac-run/main, Enter; hovered merge and rebase; clicked both
- expected: FILES CHANGED lists from-mac.txt; hovering merge and rebase shows "head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops does not update it"; clicking either changes nothing
- happened:
  - files, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-c9fcc14d/verify-pr-remote-refs/repo \| main \| Unified \| Split \| Merge \| Tags \| base \| branch, tag or sha \| merge \| rebase \| head \| FILES CHANGED \| 1 \| +1 −0 \| + \| from-mac.txt \| COMMITS \| 99f5fcd \| from mac \| +1 \| −0 \| Line 1   +1 \| only on m1 \| local (expected the file list is origin/main..m1/mac-run/main (from-mac.txt))
  - tooltip-merge, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-c9fcc14d/verify-pr-remote-refs/repo \| main \| Unified \| Split \| Merge \| Tags \| base \| branch, tag or sha \| merge \| head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops doesn't update it \| rebase \| head \| FILES CHANGED \| 1 \| +1 −0 \| + \| from-mac.txt \| COMMITS \| 99f5fcd \| from mac \| +1 \| −0 \| Line 1   +1 \| only on m1 \| local (expected hovering merge shows the blocking tooltip: head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops doesn't update it)
  - tooltip-rebase, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-c9fcc14d/verify-pr-remote-refs/repo \| main \| Unified \| Split \| Merge \| Tags \| base \| branch, tag or sha \| merge \| rebase \| head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops doesn't update it \| head \| FILES CHANGED \| 1 \| +1 −0 \| + \| from-mac.txt \| COMMITS \| 99f5fcd \| from mac \| +1 \| −0 \| Line 1   +1 \| only on m1 \| local (expected hovering rebase shows the blocking tooltip: head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops doesn't update it)
  - inert, held: head cc8448e -> cc8448e branches='main' dialogOpen=False notice='' (expected clicking the dimmed merge and rebase changes nothing (no commit, branch, dialog or notice))
- log:
  - 13:50:30 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-c9fcc14d/verify-pr-remote-refs/repo  232 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: picking the remote rows with the mouse; a local branch named like a remote one (widget test); a Neovim backend
- keep or one-off: keep: a remote base or head is new, and a dimmed Merge that still ran would write to the remote
- time: 17261 ms
- screenshot: ![verify-pr-remote-refs-files-7.png](verify-pr-remote-refs-files-7.png)
- screenshot: ![verify-pr-remote-refs-merge-tooltip-7.png](verify-pr-remote-refs-merge-tooltip-7.png)
