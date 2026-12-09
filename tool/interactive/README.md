# Interactive tests (real window)

Drive the built `ops.exe` with real Win32 focus and key events. These catch bugs that
widget tests miss (Directories `gi`, Escape then Alt+[/]).

- **Not** part of `make test` or `make test-maintain`. It belongs in CI, on a runner with an
  interactive Windows desktop (GitHub's hosted Windows runners have none); on this machine only the
  user starts it, or asks an agent to in the request.
- **An agent never starts this on its own**: it takes the keyboard and puts the app in front, so a
  run while the user works interrupts them. Building or changing a case is not permission to run it.
- Run: `make test-interactive` (needs `make dev` first, or pass `exe=`).
  - `case=dirs-gi` runs one file, `case=verify-*` only the verify checks (a wildcard)
  - with no exe or a build older than `lib/`, `packages/`, `windows/runner/` or `pubspec.yaml` it
    stops before any window and says `make dev`; `exe=` runs a build anyway (the report says it is
    stale)
- Per-case timeout: **20s** default (`interactive_timeout=30` to raise). Startup wait is separate (45s).
- Takes the keyboard for a few minutes; run from a console you can leave alone. Keys are sent only
  while the app's window is the active one.
- Add a case: drop `cases/<name>.ps1` that defines `Run-Case` (see existing cases).
- Keys go through AutoHotkey v2 (`ahk/keys.ahk`) so WinActivate can take the foreground.
- The mouse goes through the same window check: `Click-Uia`, `RightClick-Uia` and `Drag-Uia` find a
  control by one of its words in the probe's `boxes` (text and position; Flutter's UIA tree does not
  expose the labels), turn the box into client coordinates with `dpr`, and send `click:`, `rclick:`,
  `dclick:`, `move:` or `drag:` tokens to `ahk/keys.ahk`. No hard-coded screen positions. A UIA
  lookup is the fallback.
- The runner sets `OPS_INTERACTIVE=1`; `InteractiveProbe` writes `focus` + `mode` to a
  status JSON. Flutter’s UIA tree alone is only `FLUTTERVIEW`, so cases assert on that file.
- One process runs every plain case. Before each, the runner does a **soft reset**: it writes
  `{"op":"reset","id":N}` to the command file (`OPS_INTERACTIVE_COMMAND`) and waits until the status
  says `done: N`, `mode: pullRequest`, `focus: shell`. The app closes dialogs and menus, empties
  the back trail and goes to Pull request; same folder, no restart. It does not undo changes to the
  repository or clear filter text.
- Timings measured before the reset existed: startup about 7–8 s once, `dirs-gi` about 10–13 s,
  `escape-alt-bracket` about 3 s.

## Verify checks

`cases/verify-*.ps1` work through `## Verify` boxes (TASK-298). Each has its own window, throwaway
repository, `APPDATA` and git global config, and writes a line to `results/verify/report.md` with
screenshots beside it, and the same results for a program in `results/verify/result-<commit>.json`
(`-dirty` when the checkout has uncommitted changes). `results/` is tracked by git, unlike `out/`.
The run ticks no box: the user reads the report and does that.

On the console each case is one line that splits on whitespace into six fields: verdict, time,
task, proposal, case, and the rest of the line as the detail (`-` for a missing field).

A run takes the keyboard and shows the window. A run that leaves the desktop alone is proposal
`ops-interactive-own-session` (nvimos-meta).

| case                        | task     | box                                       |
|-----------------------------|----------|-------------------------------------------|
| verify-commit-question-mark | TASK-242 | a commit message accepts `?`              |
| verify-switch-ignored       | TASK-290 | losing work, case 6: ignored file, switch |
| verify-help-keys            | TASK-242 | `?` and `/` in the modes with a search    |

A one-off case moves to `archive/` once its result is recorded in its task. The first run, of all five, is
`results/verify/result-2464a78.json`.

- Verdicts
  - `verified`: every check the case declares ran and held, and nothing else went wrong
  - `failed`: a check did not hold
  - `could not run`: anything else (no window, keys that did nothing visible, a timeout)
- Not picked: losing work case 1 (merge again after a restart), because Merge has no key
- A case file
  - `$CaseInfo`: `task`, `box`, `did`, `expected`, `checks` (the ids that must all hold),
    `notCovered`, `keep`, `timeout` (seconds; `interactive_timeout=` can only raise it)
  - `Setup-Case -Repo <path>` makes the repository; no window needed
  - `Run-Case -App <process> -Repo <path>`: `Assert-Ready` for what must be so before judging,
    `Assert-Check` for what the app must do
- The status file also has `probe` (its version), `dialogOpen`, `dialog` (the words), `focusLabel`
  (the dialog button with the keyboard), `input` (the focused field), `texts` (the words on
  screen, deduplicated: `Text` and `SelectableText`), `boxes` (the same words with their position
  and size, for the pointer), `dpr` (logical to client pixels), `branch`, `statusRead` and `files`
  (`lib/ui/interactive_snapshot.dart`)
- Shared, window-free parts are in `verify.ps1`

Temporary: `make test-maintain` stays until after release26, then drop it in favour of
narrower packs + this suite + `make test-widgets`.
