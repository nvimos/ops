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
- The mouse goes through the same window check: `Click-Uia`, `RightClick-Uia` and `Drag-Uia` find a
  control by one of its words in the probe's `boxes` (text and position; Flutter's UIA tree does not
  expose the labels), turn the box into client coordinates with `dpr`, and send `click:`, `rclick:`,
  `dclick:`, `move:` or `drag:` tokens to `ahk/keys.ahk`. No hard-coded screen positions. A UIA
  lookup is the fallback.
- The runner sets `OPS_INTERACTIVE=1`; `InteractiveProbe` writes `focus` + `mode` to a
  status JSON. Flutter's UIA tree alone is only `FLUTTERVIEW`, so cases assert on that file.
- One process runs every plain case. Before each, the runner does a **soft reset**: it writes
  `{"op":"reset","id":N}` to the command file (`OPS_INTERACTIVE_COMMAND`) and waits until the status
  says `done: N`, `mode: pullRequest`, `focus: shell`. The app closes dialogs and menus, empties
  the back trail and goes to Pull request; same folder, no restart. It does not undo changes to the
  repository or clear filter text.
- Timings measured before the reset existed: startup about 7-8 s once, `dirs-gi` about 10-13 s,
  `escape-alt-bracket` about 3 s.

## Verify checks

`cases/verify-*.ps1` work through `## Verify` boxes (TASK-298). Each has its own window, throwaway
repository, `APPDATA` and git global config, and writes a line to `results/verify/<tag>/report-<n>.md`
with screenshots beside it, and the same results for a program in
`results/verify/<tag>/result-<commit>-<n>.json` (`-dirty` when the checkout has uncommitted changes).
`results/` is tracked by git, unlike `out/`. The run ticks no box: the user reads the report and does
that.

`<tag>` is the branch without its `PR-` prefix (`ti5-sonnet-task-303`; `main`; `detached`), or
`$env:VERIFY_TAG`, or `run.ps1 -Tag <name>` (an agent's name, a task). Each branch or agent writes
only into its own folder, so results from parallel branches merge without conflicts; the files
directly under `results/verify/` are from before 2026-12-10.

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

| case                            | task     | box                                         |
|---------------------------------|----------|---------------------------------------------|
| verify-commit-question-mark     | TASK-242 | a commit message accepts `?`                |
| verify-switch-ignored           | TASK-290 | losing work, case 6: ignored file, switch   |
| verify-help-keys                | TASK-242 | `?` and `/` in the modes with a search      |
| verify-discard-modal            | TASK-142 | Esc, Cancel and Discard in the dialog       |
| verify-142-copy                 | TASK-142 | drag the modal's words and copy them        |
| verify-tooltip-hover            | TASK-210 | a tooltip appears on hover                  |
| verify-tasks-facets-reload      | TASK-236 | facets and a file edit move the Tasks list  |
| verify-connect-error            | TASK-241 | a dead address says so; Recent reopens      |
| verify-settings-search          | TASK-258 | `/` filters Settings; Esc restores the tab  |
| verify-settings-pdf-click       | TASK-258 | the PDF result works in place               |
| verify-remote-detached-checkout | TASK-260 | a remote-only branch detaches               |
| verify-remote-checkout-dirty    | TASK-260 | a remote checkout asks before overwriting   |
| verify-remote-fast-forward      | TASK-260 | a fast-forward asks and stashes             |
| verify-due-set-clear            | TASK-293 | set and clear a due date; the file says so  |
| verify-deadlines-facet          | TASK-294 | Deadlines lists the dated task only         |
| verify-change-due-menu          | TASK-295 | the Due menu writes a proposal's Due: line  |
| verify-key-tokens               | TASK-303 | left, right, home, end, delete in a field   |
| verify-planning-follows         | TASK-266 | Ops follows planning files changing on disk |
| verify-no-console-window        | TASK-159 | no console window opening a local folder    |
| verify-local-editor-open        | TASK-160 | Tasks: `o` opens the file in the editor     |
| verify-local-editor-missing     | TASK-160 | an editor that cannot start: a message      |
| verify-history-dirty-map        | TASK-299 | a dirty worktree's merged branch on the map |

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
  (`lib/ui/interactive_snapshot.dart`), and `notice` (the notice bar's message, a failed action)
- Shared, window-free parts are in `verify.ps1`

Temporary: `make test-maintain` stays until after release26, then drop it in favour of
narrower packs + this suite + `make test-widgets`.

## CI: a self-hosted interactive runner

GitHub-hosted `windows-latest` jobs have no interactive desktop, so they cannot type into `ops.exe`
or move a real pointer. The real-window cases run in `.github/workflows/interactive.yml`, on a
**self-hosted Windows runner with an interactive desktop**. They run nowhere else automatically.

- **No runner, no test.** The lane is off unless the repository variable
  `INTERACTIVE_RUNNER_READY` is `true`. Unset or `false`: the `ready` job prints a notice and the
  interactive job is skipped, so the checks do not run (and nothing waits in the queue).
- The runner is a Windows 10/11 Pro or Enterprise machine or VM, registered with the labels
  `self-hosted,Windows,X64,interactive`, and started **interactively**: `run.cmd` at logon (Task
  Scheduler or a Startup shortcut), never `--runasservice`. A service runs in Session 0 and has no
  desktop; the workflow checks for `explorer.exe` and fails early if the session is wrong.
- Use a dedicated local account with autologon (Sysinternals Autologon), no sleep lock and no
  screen lock, on a machine you can rebuild. Autologon stores the password in the registry; do not
  use an administrator or personal account.
- On the runner: AutoHotkey v2 under `C:\Program Files\AutoHotkey\v2`, Git, and a live desktop.
  Flutter comes from `subosito/flutter-action` at the version `test.yml` uses.
- Register once, from the runner machine:
  ```
  .\config.cmd --url https://github.com/nvimos/ops --token <token> `
    --labels self-hosted,Windows,X64,interactive --name ops-interactive --work _work
  ```
  Then start `run.cmd` in the logged-in desktop at every logon. Check that the runner shows
  **Idle** under Settings, Actions, Runners.
- Enable the lane only while that runner is online:
  ```
  gh variable set INTERACTIVE_RUNNER_READY --repo nvimos/ops --body true
  gh variable set INTERACTIVE_RUNNER_READY --repo nvimos/ops --body false
  ```
  If the runner goes away while the variable is `true`, a run queues instead of running; set it
  back to `false` when the machine is off.
- Triggers: pushes to `main` and `workflow_dispatch` (by hand:
  `gh workflow run interactive.yml`). Deliberately **not** `pull_request`: `nvimos/ops` is public,
  and a self-hosted runner must never accept jobs from forks. Keep it on a dedicated,
  low-privilege machine.
- The run uploads `results/verify/` (the run's `<tag>/report-<n>.md`, result JSON and screenshots) as the
  `interactive-results` artifact.
- This machine's own desktop: a runner in your logged-in session still takes the keyboard and puts
  the window in front. For quiet runs, put the runner in its own VM or Windows session (see
  `ops-interactive-own-session`), not in the session you are working in.

