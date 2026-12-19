# Verify run

- run: 2026-12-19 14:02
- exe: C:\Users\jazzo\ws\nvimos-ops-verify-remote-branches\build\windows\x64\runner\Debug\ops.exe
- checkout: b21d490 tests: harden the remote verify waits after review
- repositories, APPDATA and git global config: throwaway, under %TEMP%
- a box is ticked by hand, after reading this; the run ticks nothing

| verdict       | task     | proposal | checks | box |
|---------------|----------|----------|--------|-----|
| verified      | TASK-261 | ops-remote-branches |    3/3 | base `main` behind `origin/main`: the bar asks; Fast-forward moves `main`, the list updates |
| verified      | TASK-261 | ops-remote-branches |    4/4 | base `origin/main`, head `m1/mac-run/main`: the file list is the comparison; Merge and Rebase dimmed with a clear tooltip |
| verified      | TASK-260 | ops-remote-branches |    3/3 | with an edited file: the switch asks stash or discard first |
| verified      | TASK-260 | ops-remote-branches |    3/3 | pick `origin/<branch>` with no local twin: detached checkout, the header says so at once |
| verified      | TASK-260 | ops-remote-branches |    3/3 | checked-out branch behind its upstream: the bar asks; Fast-forward updates the working tree |
| verified      | TASK-259 | ops-remote-branches |    4/4 | typing a remote branch's name opens its section; F5 on m1 fetches the Mac |
| verified      | TASK-259 | ops-remote-branches |    6/6 | Changes and Pull request show origin and m1 as collapsed sections; Right opens one; Changes main shows its marks and no origin/main row; Pull request lists origin/main |

## verify-pr-remote-fast-forward: verified

- task and box: TASK-261, "base `main` behind `origin/main`: the bar asks; Fast-forward moves `main`, the list updates"
- proposal: ops-remote-branches
- run: 2026-12-19 14:02:23
- done: Pull request on main..topic with main 1 behind origin/main; clicked Fast-forward
- expected: the bar reads "main is 1 behind origin/main" and the list shows upstream.txt; after the click main is at origin/main, the bar goes and upstream.txt leaves the comparison
- happened:
  - bar, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-pr-remote-fast-forward/repo \| main \| Unified \| Split \| Merge \| Tags \| main is 1 behind origin/main \| Fast-forward \| base \| branch, tag or sha \| merge \| rebase \| head \| FILES CHANGED \| 2 \| +2 −0 \| + \| topic.txt \| 1 \| upstream.txt \| COMMITS \| b387e65 \| topic work \| 0c9e4d5 \| upstream change \| +1 \| −0 \| Line 1   +1 \| on topic \| local (expected the bar reads "main is 1 behind origin/main" and the file list shows topic.txt and upstream.txt)
  - moved, held: main=0c9e4d5 origin/main=0c9e4d5 branch='main' (expected Fast-forward moves main to origin/main and leaves it checked out)
  - list-updates, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-pr-remote-fast-forward/repo \| main \| Unified \| Split \| Merge \| Tags \| base \| branch, tag or sha \| merge \| rebase \| head \| FILES CHANGED \| 1 \| +1 −0 \| + \| topic.txt \| COMMITS \| b387e65 \| topic work \| +1 \| −0 \| Line 1   +1 \| on topic \| local (expected the bar goes and the comparison reloads without upstream.txt)
- log:
  - 14:02:22 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-pr-remote-fast-forward/repo  323 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: Cancel and the close button (widget test); a dirty base (widget and verify-remote-fast-forward); a Neovim backend
- keep or one-off: keep: the bar is offered from a local base, and a fast-forward of a base not on screen would leave the file list stale
- time: 5464 ms
- screenshot: ![verify-pr-remote-fast-forward-bar-8.png](verify-pr-remote-fast-forward-bar-8.png)
- screenshot: ![verify-pr-remote-fast-forward-forwarded-8.png](verify-pr-remote-fast-forward-forwarded-8.png)

## verify-pr-remote-refs: verified

- task and box: TASK-261, "base `origin/main`, head `m1/mac-run/main`: the file list is the comparison; Merge and Rebase dimmed with a clear tooltip"
- proposal: ops-remote-branches
- run: 2026-12-19 14:02:36
- done: Pull request: i, Down, Escape, typed origin/main, Enter; typed m1/mac-run/main, Enter; hovered merge and rebase; clicked both
- expected: FILES CHANGED lists from-mac.txt; hovering merge and rebase shows "head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops doesn't update it"; clicking either changes nothing
- happened:
  - files, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-pr-remote-refs/repo \| main \| Unified \| Split \| Merge \| Tags \| base \| branch, tag or sha \| merge \| rebase \| head \| FILES CHANGED \| 1 \| +1 −0 \| + \| from-mac.txt \| COMMITS \| 357dedc \| from mac \| +1 \| −0 \| Line 1   +1 \| only on m1 \| local (expected the file list is origin/main..m1/mac-run/main (from-mac.txt))
  - tooltip-merge, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-pr-remote-refs/repo \| main \| Unified \| Split \| Merge \| Tags \| base \| branch, tag or sha \| merge \| head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops doesn't update it \| rebase \| head \| FILES CHANGED \| 1 \| +1 −0 \| + \| from-mac.txt \| COMMITS \| 357dedc \| from mac \| +1 \| −0 \| Line 1   +1 \| only on m1 \| local (expected hovering merge shows the blocking tooltip: head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops doesn't update it)
  - tooltip-rebase, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-pr-remote-refs/repo \| main \| Unified \| Split \| Merge \| Tags \| base \| branch, tag or sha \| merge \| rebase \| head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops doesn't update it \| head \| FILES CHANGED \| 1 \| +1 −0 \| + \| from-mac.txt \| COMMITS \| 357dedc \| from mac \| +1 \| −0 \| Line 1   +1 \| only on m1 \| local (expected hovering rebase shows the blocking tooltip: head m1/mac-run/main is a remote branch and base origin/main is a remote branch: Ops doesn't update it)
  - inert, held: head c61ed72 -> c61ed72 branches='main' dialogOpen=False notice='' (expected clicking the dimmed merge and rebase changes nothing (no commit, branch, dialog or notice))
- log:
  - 14:02:36 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-pr-remote-refs/repo  258 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: picking the remote rows with the mouse; a local branch named like a remote one (widget test); a Neovim backend
- keep or one-off: keep: a remote base or head is new, and a dimmed Merge that still ran would write to the remote
- time: 16780 ms
- screenshot: ![verify-pr-remote-refs-files-8.png](verify-pr-remote-refs-files-8.png)
- screenshot: ![verify-pr-remote-refs-merge-tooltip-8.png](verify-pr-remote-refs-merge-tooltip-8.png)

## verify-remote-checkout-dirty: verified

- task and box: TASK-260, "with an edited file: the switch asks stash or discard first"
- proposal: ops-remote-branches
- run: 2026-12-19 14:02:59
- done: Changes, Shift+C, typed origin/feature, Enter; Enter on the question as it opened
- expected: a question "Switch to origin/feature?" listing a.txt, Cancel as the default; Enter keeps branch and edit
- happened:
  - asked, held: dialog='Switch to origin/feature? / 1 file has uncommitted changes that the checkout would overwrite: / ~ / a.txt / Cancel / Stash and checkout / Checkout and discard' branch='main' a.txt='my change' (expected the question "Switch to origin/feature?" naming a.txt, nothing changed yet)
  - cancel-is-default, held: the button with the keyboard: 'Cancel' (expected Cancel has the keyboard)
  - kept, held: branch='main' a.txt='my change' (expected branch='main' a.txt='my change')
- log:
  - 14:02:58 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-checkout-dirty/repo  202 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: Stash and checkout; Checkout and discard; a file that changes while the question is open; a Neovim backend
- keep or one-off: keep: a remote checkout is a switch through a new path, and the quiet loss is the same one the branch switch guards against
- time: 8108 ms
- screenshot: ![verify-remote-checkout-dirty-question-8.png](verify-remote-checkout-dirty-question-8.png)

## verify-remote-detached-checkout: verified

- task and box: TASK-260, "pick `origin/<branch>` with no local twin: detached checkout, the header says so at once"
- proposal: ops-remote-branches
- run: 2026-12-19 14:03:14
- done: Changes, Shift+C, typed origin/feature, Enter
- expected: HEAD is the remote commit, no local feature branch, a clean tree, and the header reads "detached at origin/feature"
- happened:
  - detached, held: HEAD='94f74da2673af0dc55828d0adac62de524038a3e' branch='' status='' (expected HEAD is the remote commit 94f74da2673af0dc55828d0adac62de524038a3e, no branch is checked out, the tree is clean)
  - no-local-branch, held: local='' (expected no local feature branch was made)
  - header, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-detached-checkout/repo \| detached at origin/feature \| Unified \| Split \| Merge \| branch, tag or sha \| STAGED \| 0 \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local (expected the header reads "detached at origin/feature")
- log:
  - 14:03:14 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-detached-checkout/repo  316 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
  - 14:03:20 checkout: done (origin: checkout)
- not covered: Track it and Ask (the settings and the naming dialog); a remote that is unreachable; a Neovim backend
- keep or one-off: keep: the remote branch path is new and a detach is the default that every pick takes
- time: 6239 ms
- screenshot: ![verify-remote-detached-checkout-detached-8.png](verify-remote-detached-checkout-detached-8.png)

## verify-remote-fast-forward: verified

- task and box: TASK-260, "checked-out branch behind its upstream: the bar asks; Fast-forward updates the working tree"
- proposal: ops-remote-branches
- run: 2026-12-19 14:03:28
- done: Changes with a.txt edited, clicked Fast-forward, then Stash and fast-forward
- expected: the question names a.txt; after it, HEAD is origin/main and a.txt is the upstream text, with the edit stashed
- happened:
  - asked, held: dialog='Fast-forward main? / 1 file has uncommitted changes that the fast-forward would overwrite: / ~ / a.txt / Cancel / Stash and fast-forward / Fast-forward and discard' branch='main' head='3d76630' origin='288bfa3' a.txt='mine' stashes='' (expected the question "Fast-forward main?" names a.txt before the working tree is touched)
  - forwarded, held: branch='main' head='288bfa3' origin='288bfa3' a.txt='upstream' stashes='stash@{0}: On main: nvimos: before fast-forwarding main' seen: head=288bfa36221d9c26613c6dc397478e748fd6abe1 upstream=288bfa36221d9c26613c6dc397478e748fd6abe1 a.txt='upstream' (expected HEAD is origin/main and a.txt is the upstream text)
  - kept-work, held: branch='main' head='288bfa3' origin='288bfa3' a.txt='upstream' stashes='stash@{0}: On main: nvimos: before fast-forwarding main' (expected the edit is in a stash)
- log:
  - 14:03:27 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-fast-forward/repo  251 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
  - 14:03:33 fastForward: done (origin: fastForward)
  - 14:03:33 Fast-forwarded main. Your changes clash with it in a.txt; they are kept in the stash as stash@{0} "nvimos: before fast-forwarding main" (git stash pop, after a commit or in a worktree).
- not covered: Fast-forward and discard; a remote that cannot be fetched; a Neovim backend
- keep or one-off: keep: a fast-forward writes the working tree, and the stash is the only copy of the edit
- time: 5903 ms
- screenshot: ![verify-remote-fast-forward-question-8.png](verify-remote-fast-forward-question-8.png)
- screenshot: ![verify-remote-fast-forward-forwarded-8.png](verify-remote-fast-forward-forwarded-8.png)

## verify-remote-picker-fetch: verified

- task and box: TASK-259, "typing a remote branch's name opens its section; F5 on m1 fetches the Mac"
- proposal: ops-remote-branches
- run: 2026-12-19 14:03:42
- done: Changes, Shift+C, Escape, typed fix-login; then Pull request and back, Shift+C, Down Down Down Right on m1, F5
- expected: typing fix-login shows the origin section and its row; F5 on the m1 header fetches mac-run/new from m1 into refs/remotes/m1, while origin/origin-only stays unfetched
- happened:
  - typing-opens, held: input='fix-login' texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-fetch/repo \| main \| Unified \| Split \| Merge \| branch, tag or sha \| Fetch all \| origin \| 1 \| fix-login \| m1 \| 0 \| STAGED \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local (expected typing fix-login opens the origin section with its row)
  - m1-header, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-fetch/repo \| main \| Unified \| Split \| Merge \| branch, tag or sha \| Fetch all \| origin \| 1 \| m1 \| 2 \| mac-run/main \| STAGED \| 0 \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local (expected the cursor reached the m1 header and Right opened its section)
  - f5-fetches-m1, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-fetch/repo \| main \| Unified \| Split \| Merge \| branch, tag or sha \| Fetch all \| origin \| 1 \| m1 \| 3 \| mac-run/main \| mac-run/new \| Check out m1/mac-run/new \| STAGED \| 0 \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local ref=True (expected F5 on m1 fetches mac-run/new into refs/remotes/m1 and the list reloads)
  - fetch-only-m1, held: origin-only=False (expected only m1 was fetched: origin/origin-only is still absent)
- log:
  - 14:03:41 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-fetch/repo  261 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: the Mac itself (m1 is a local bare repository here; the real remote is gone); a fetch that fails; the Fetch all button; a Neovim backend
- keep or one-off: keep: filtering a collapsed remote and fetching one named remote are the two picker paths that do not touch local branches
- time: 14530 ms
- screenshot: ![verify-remote-picker-fetch-fetched-8.png](verify-remote-picker-fetch-fetched-8.png)

## verify-remote-picker-sections: verified

- task and box: TASK-259, "Changes and Pull request show origin and m1 as collapsed sections; Right opens one; Changes main shows its marks and no origin/main row; Pull request lists origin/main"
- proposal: ops-remote-branches
- run: 2026-12-19 14:04:05
- done: Changes, Shift+C; Down Down Right on origin; then Pull request, Shift+P; Down Right on origin
- expected: Changes: origin then m1 collapsed, main has the behind mark and no upstream-of row; Right opens origin (fix-login). Pull request: origin and m1 collapsed; Right opens origin and lists origin/main as upstream of main
- happened:
  - changes-sections, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| main is 1 behind origin/main \| Fast-forward \| branch, tag or sha \| Fetch all \| ↓1 \| origin \| 1 \| m1 \| 2 \| STAGED \| 0 \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local (expected Changes shows origin then m1 as collapsed headers, no remote rows)
  - changes-fold, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| main is 1 behind origin/main \| Fast-forward \| branch, tag or sha \| Fetch all \| ↓1 \| origin \| 1 \| m1 \| 2 \| STAGED \| 0 \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local (expected Changes shows main's behind mark (↓1) and no origin/main row)
  - changes-right-opens, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| main is 1 behind origin/main \| Fast-forward \| branch, tag or sha \| Fetch all \| ↓1 \| origin \| 1 \| fix-login \| m1 \| 2 \| STAGED \| 0 \| CHANGES \| Working tree clean \| Commit message  (cc, Ctrl+Enter commits) \| Commit 0 files to main \| No changes. Edit in Neovim; files show up here as you save. \| local (expected Right on the origin header opens its section (fix-login shows))
  - pr-sections, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| Tags \| main is 1 behind origin/main \| Fast-forward \| base \| branch, tag or sha \| merge \| rebase \| head \| Fetch all \| origin \| 2 \| m1 \| FILES CHANGED \| 0 \| COMMITS \| Pick two different revisions. \| local (expected Pull request shows origin and m1 as collapsed headers, no remote rows)
  - pr-right-opens, held: texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| Tags \| main is 1 behind origin/main \| Fast-forward \| base \| branch, tag or sha \| merge \| rebase \| head \| Fetch all \| origin \| 2 \| fix-login \| m1 \| FILES CHANGED \| 0 \| COMMITS \| Pick two different revisions. \| local (expected Right on the origin header opens it (fix-login and origin/main rows show))
  - pr-lists-origin-main, held: main boxes=1 -> 2 texts=C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-sections/repo \| main \| Unified \| Split \| Merge \| Tags \| main is 1 behind origin/main \| Fast-forward \| base \| branch, tag or sha \| merge \| rebase \| head \| Fetch all \| origin \| 2 \| fix-login \| m1 \| FILES CHANGED \| 0 \| COMMITS \| Pick two different revisions. \| local (expected Pull request lists origin/main as a main row inside the opened origin section)
- log:
  - 14:04:04 scanned C:/Users/jazzo/AppData/Local/Temp/nvimos-interactive-a3192c67/verify-remote-picker-sections/repo  248 ms  depth 7  1 dir(s), 1 repo(s), 1 skipped (origin: RepoBrowser.scan -> Directory.list)
- not covered: click on a header (covered by widget test); m1 section content; a Neovim backend
- keep or one-off: keep: the picker replaced the flat list, and the two uses fold differently; a regression would hide a remote or double its tracked row
- time: 7707 ms
- screenshot: ![verify-remote-picker-sections-changes-open-8.png](verify-remote-picker-sections-changes-open-8.png)
- screenshot: ![verify-remote-picker-sections-pr-open-8.png](verify-remote-picker-sections-pr-open-8.png)
