# Measurements before compressing (2026-12-07)

Taken on `main` at `e27f5a3`. Nothing was changed.

## CI is red on macOS and Linux

`test` run 47932717354: Windows passed; macOS and Linux each had 1113 passed, 1 failed,
22 skipped. The same one test failed on both.

| What | Finding |
|------|---------|
| Test | `local_browser_test`: "system folders are skipped at the root of any drive" |
| Output | expected `['D:/', 'D:/src']`, got `['D:']` |
| Since | `df741d2` (2026-12-06), which added the test; last green `344cb21` is older |
| Part 1 to blame? | no: the maintainability commits are not the cause |

Cause: `canonicalPath` (`lib/local/paths.dart`) normalizes with the **host's** path rules. On
macOS and Linux `D:/` becomes `D:`, so the fake lister's `D:/` entry is never found. The test's
`Env(isWindows: true)` steers the skip rules but not path handling. On Windows the slash stays.

Likely fix (not made): skip that case off Windows, or give the test a start folder that is not a
bare drive root. The second would no longer prove "at the root of a drive".

## Whole suite

CI stands in for the local run: 175 files; the one failure above is all. A local run was started
and stopped, so there is **no complete local result**. The Mac runner was unreachable (`ssh m1`
points at an ngrok address that refuses). `test-interactive` and `test-widgets` were not run.

## Slow tests

Estimated from CI log timestamps: the gap between two results of the same file. The first case of
each file is not counted, so file totals are low. CI runs 2 files at a time.

| Seconds              |  Win | Linux |  Mac |
|----------------------|-----:|------:|-----:|
| first to last result |  330 |   253 |  365 |
| `shell_resize_test`  | 24.5 |  25.7 | 27.6 |
| `remote_branches`    | 26.2 |   7.5 | 13.5 |
| `nvim_remote`        | 25.9 |   7.0 | 11.6 |
| `ignorefile`         | 20.8 |   9.6 | 11.8 |
| `history_view`       | 14.5 |  16.3 | 24.6 |
| `snappy_files`       | 11.2 |  12.7 | 16.8 |
| `session`            |    - |  11.1 |    - |
| `repo_watcher`       |    - |     - | 15.0 |

| Case or file | Why | How known |
|--------------|-----|-----------|
| resize lays out only the shown mode, ~25 s | `show()` sleeps 15 x 100 ms for each of 9 modes, plus 20 x 100 ms: about 15.5 s of fixed waiting | read in the test |
| session "Cancel ends a hanging attempt at once", 8.0 s | `await attempt` seems to return only at the 8 s default timeout, not at the cancel | 8.0 s on all three; cause inferred |
| watcher tests on macOS | fixed sleeps, made 4 times longer there by `fsMs` | read in the code |
| `history_view`, 15-25 s | many cases (64), none stands out | CI times |
| git-heavy files, 2-4 times slower on Windows | probably process start cost | inferred, not profiled |

Cheapest wins: replace the resize test's fixed sleeps with waits on a condition (up to ~15 s), and
look at why a cancelled connect still takes 8 s: the test's name says "at once".

Also seen: the per-test limit is 11 s in `dart_test.yaml` and `CLAUDE.md`, 55 s in the Makefile
and 45 s in the CI workflow, although they are meant to be equal.

## Duplicated pane motion

| Code | Changes vs Pull request | Verdict | Net lines saved |
|------|-------------------------|---------|----------------:|
| `movePane` (Right / Left) | same rule, remembers the last list | same | ~8 |
| Tab cycle (next, leaves) | same arithmetic, other stops and returns | mostly same | ~10 |
| view `_navigate`, `_left` | same shape, in the view and in the shell | same | ~8 |
| `page` | same switch over other panes | look alike | 0 |
| `moveCursor` | different hops past each end | look alike | 0 |
| `vertical` (Ctrl+Up/Down) | `bool` vs `FocusNode`, other pickers | look alike | 0 |
| `jump` | different inside-the-list rule | look alike | 0 |

| Elsewhere | Finding |
|-----------|---------|
| Add and Ignore, Repos, Connect | the shared part is one line, `(cursor + delta).clamp(0, n - 1)` |
| select by identity (5 places) | one line each; one of them starts from the end on Up |
| History, Tasks | their own pane models (index steps, three fixed panes) |

**Not worth it as compression:** about 25-35 lines, and it needs a shared interface over two
different pane enums. Only a shared key-motion behavior would justify it, and that is already
`navKey`.
