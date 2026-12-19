# Verify run

- run: 2026-12-19 14:08
- exe: C:\Users\jazzo\ws\nvimos-ops-verify-remote-branches\build\windows\x64\runner\Debug\ops.exe
- checkout: 77e69af tests: record the clean remote verify run
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-262 | ops-remote-branches |    4/4 | History with no filter set looks as today; tick `origin/main` and `m1/mac-run/main`: two lines and where they part; an `m1/.` branch name shows on its commit |

## verify-history-remote-filter: verified

- task and box: TASK-262, "History with no filter set looks as today; tick `origin/main` and `m1/mac-run/main`: two lines and where they part; an `m1/.` branch name shows on its commit"
- proposal: ops-remote-branches
- run: 2026-12-19 14:08:18
- done: History default; `b`, Down Down Right, Down Space (origin/main), Down Right, Down Space (m1/mac-run/main), Escape x3
- expected: default graph shows local only and first, not mac work; the ticked graph shows 2 refs, mac work, origin/main and m1/mac-run/main, without local only
- happened:
  - default, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-966eef17/verify-history-remote-filter/repo \| main \| Graph \| Unmerged \| Lanes \| Worktrees \| Unified \| Split \| Merge \| History · 2 commits \| fetching… \| 7 days \| Message, author or hash (/) \| Path (p) \| Labels \| Subject \| Author \| Date \| Hash \| local only \| Verify Run \| 0m \| 8ecb0c6 \| origin/main \| first \| e7d43c5 \| branch \| Author  Verify Run   2026-12-19 14:08 · 0m ago \| Commit   \| 8ecb0c6af79c24fb9304ebf5474175251e5306d8 \| Parent \| No files changed \| local (expected the default graph shows local only and first, not mac work)
  - dialog, held: focus=history refs texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-966eef17/verify-history-remote-filter/repo \| main \| Graph \| Unmerged \| Lanes \| Worktrees \| Unified \| Split \| Merge \| History · 2 commits \| fetched 14:08 \| 7 days \| Message, author or hash (/) \| Path (p) \| Labels \| Subject \| Author \| Date \| Hash \| local only \| Verify Run \| 0m \| 8ecb0c6 \| origin/main \| first \| e7d43c5 \| branch \| Author  Verify Run <verify@test.local>   2026-12-19 14:08 · 0m ago \| Commit   \| 8ecb0c6af79c24fb9304ebf5474175251e5306d8 \| Parent \| FILES CHANGED · 1 \| A \| local.txt \| +1 \| −0 \| + \| Line 1   +1 \| 1 \| local \| Branches to draw \| Tick refs, local or remote. None ticked draws the default branches. \| branch, tag or sha \| Fetch all (expected b opens the ref filter dialog with the picker focused)
  - ticked-only, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-966eef17/verify-history-remote-filter/repo \| main \| Graph \| Unmerged \| Lanes \| Worktrees \| Unified \| Split \| Merge \| History · 2 commits \| fetched 14:08 \| 7 days \| 2 refs \| Message, author or hash (/) \| Path (p) \| Labels \| Subject \| Author \| Date \| Hash \| m1/mac-run/main \| mac work \| Verify Run \| 0m \| 1adc641 \| origin/main \| first \| e7d43c5 \| remote branch \| Author  Verify Run <verify@test.local>   2026-12-19 14:08 · 0m ago \| Commit   \| e7d43c5564f9b3c9eabbff2ab3b674bb991e75ad \| FILES CHANGED · 1 \| A \| README.md \| +1 \| −0 \| + \| Line 1   +1 \| 1 \| base \| local (expected the ticked graph shows 2 refs and mac work, without local only (and still first))
  - m1-label, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-966eef17/verify-history-remote-filter/repo \| main \| Graph \| Unmerged \| Lanes \| Worktrees \| Unified \| Split \| Merge \| History · 2 commits \| fetched 14:08 \| 7 days \| 2 refs \| Message, author or hash (/) \| Path (p) \| Labels \| Subject \| Author \| Date \| Hash \| m1/mac-run/main \| mac work \| Verify Run \| 0m \| 1adc641 \| origin/main \| first \| e7d43c5 \| remote branch \| Author  Verify Run <verify@test.local>   2026-12-19 14:08 · 0m ago \| Commit   \| e7d43c5564f9b3c9eabbff2ab3b674bb991e75ad \| FILES CHANGED · 1 \| A \| README.md \| +1 \| −0 \| + \| Line 1   +1 \| 1 \| base \| local (expected the graph labels m1/mac-run/main on its commit and origin/main)
- log:
  - 14:08:17 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-966eef17/verify-history-remote-filter/repo  277 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: reopening the repository (history_refs_test kept per repository); the two lines layout judged by eye; a Neovim backend
- keep or one-off: keep: the History filter now lists every remote, and a wrong tick hides commits the user expects to see
- time: 9337 ms
- screenshot: ![verify-history-remote-filter-default-9.png](verify-history-remote-filter-default-9.png)
- screenshot: ![verify-history-remote-filter-ticked-9.png](verify-history-remote-filter-ticked-9.png)
