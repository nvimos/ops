# Interactive tests (real window)

Drive the built `ops.exe` with real Win32 focus and key events. These catch bugs that
widget tests miss (Directories `gi`, Escape then Alt+[/]).

- **Not** part of `make test`, `make test-maintain`, or CI for now.
- Run: `make test-interactive` (needs `make dev` first, or pass `exe=`).
  - `case=dirs-gi` runs one file, `case=verify-*` only the verify checks (a wildcard)
  - with no exe or a build older than `lib/`, `packages/`, `windows/runner/` or `pubspec.yaml` it
    stops before any window and says `make dev`; `exe=` runs a build anyway (the report says it is
    stale)
- Per-case timeout: **20s** default (`interactive_timeout=30` to raise). Startup wait is separate (45s).
- Takes the keyboard for a few minutes; run from a console you can leave alone. Keys are sent only
  while the app's window is the active one.
- One run at a time on a machine (`run_lock.ps1`, a named mutex): a second run says who holds the
  desktop and waits up to `-LockWaitSeconds` (600), then stops with exit 2. A killed run frees the
  lock by itself. An older runner without the lock still collides; a failed case then says another
  run is on the machine.
- Add a case: drop `cases/<name>.ps1` that defines `Run-Case` (see existing cases).
- Keys go through AutoHotkey v2 (`ahk/keys.ahk`) so WinActivate can take the foreground.
  - the tokens a case can send (`Send-AhkKeys $App @(...)`): `type:<text>` (each character on its
    own), `enter`, `escape`, `tab`, `space`, `down`, `up`, `left`, `right`, `home`, `end`, `pageup`,
    `pagedown`, `delete`, `ctrl+enter`, `shift+i`, `shift+c`, `shift+p`, `gi`, `alt+]`, `alt+[`,
    `alt+<digit>`, and any single letter or digit; anything else stops the run with `unknown token`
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
repository, `APPDATA` and git global config, and writes a line to `results/verify/report-<n>.md` with
screenshots beside it, and the same results for a program in `results/verify/result-<commit>-<n>.json`
(`-dirty` when the checkout has uncommitted changes). `results/` is tracked by git, unlike `out/`.
The run ticks no box: the user reads the report and does that.

Nothing is overwritten, for now (the user, 2026-12-09: the point is to gather evidence of how the
checks prove things; how to keep results without piling them up comes later). Each run has a number,
one above the highest in the folder, and its files end in it: `report-<n>.md`,
`result-<commit>[-dirty]-<n>.json` and `<case>-<label>-<n>.png`. The report of a run holds only
the cases that run ran. Files from before the numbering (`report.md`, `result-<commit>.json`,
pictures without a number) stay as they are.

On the console each case is one line that splits on whitespace into six fields: verdict, time,
task, proposal, case, and the rest of the line as the detail (`-` for a missing field).

A run takes the keyboard and shows the window. A run that leaves the desktop alone is proposal
`ops-interactive-own-session` (nvimos-meta).

| case                        | task     | box                                       |
|-----------------------------|----------|-------------------------------------------|
| verify-commit-question-mark | TASK-242 | a commit message accepts `?`              |
| verify-switch-ignored       | TASK-290 | losing work, case 6: ignored file, switch |
| verify-help-keys            | TASK-242 | `?` and `/` in the modes with a search    |
| verify-key-tokens           | TASK-303 | left, right, home, end, delete in a field |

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
  (the dialog button with the keyboard), `input` (the focused field), `branch`, `statusRead` and
  `files` (`lib/ui/interactive_snapshot.dart`)
- Shared, window-free parts are in `verify.ps1`

Temporary: `make test-maintain` stays until after release26, then drop it in favour of
narrower packs + this suite + `make test-widgets`.
