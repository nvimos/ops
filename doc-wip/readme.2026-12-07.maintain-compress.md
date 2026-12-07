# Maintainability session: what we did, and how to compress before release26

## What this session responded to

The ask started as: make a **pragmatic plan** to improve the codebase for **human maintainability and readability**, with correctness secondary but real; split into small steps; then **do some of them in parallel**.

That grew into:

- Formulate as an **OpenSpec proposal** and backlog tasks.
- Run several workstreams at once (more than two).
- Merge, tag branch tips, commit planning files.
- Prove work with **deterministic checks** (claude27), not computer-use or ad-hoc live clicking.
- Add **`make test-interactive`** for real-window focus bugs; rename **`make shots` → `make test-widgets`**.
- Research a proper interactive prove-behavior path (reset between cases, no screenshots).

Emphases that steered decisions:

- **Extract, don’t rewrite** — public APIs stay; private widgets/helpers move beside them.
- **Small, reviewable units** — one concern per `PR-maintain-*` branch, then one integration merge.
- **Done means proven** — Make targets you can re-run; corrections become waits/checks in the suite.
- **No cold start per interactive case** — one process, sequence, timeouts; reset is the missing piece (proposal only so far).
- **Avoid bloat** — `test-maintain` is explicitly temporary until after release26.

## What was formulated

**Proposal:** `ops-maintainability` in nvimos-meta (TASK-269…278).

**Problem statement in that proposal:** the tree grew by shipping modes; a few files passed ~1,000 lines; keys lived in three places; backends drifted; flakes taught “rerun until green.” None of that blocked the app; it slowed the next change.

**Not in scope then:** new product features, merging dual backends, dart-format churn, Phase 5 bets.

## What landed (ops `main`)

### Guardrails and correctness

- File-budget note in `CLAUDE.md`; `bugs.md` Status lines; one catch that hid ignore-pane load errors.
- Help `keyTable` vs PLAN Keys drift test (`make key-drift`).
- Wider `local_backend_parity` (stage/unstage, planning, staged diff).
- Archive rename Access-denied retries; status_store quarantine (timeout + retry).

### File splits (same behavior, thinner entry files)

| Area | Shape after |
|------|-------------|
| Add and Ignore view | `lib/ui/add_ignore/*`; page kept keys |
| Changes view | `lib/ui/changes/*` |
| Changes state | `changes_actions` / `diffs` / `panes` / `remotes` beside `changes.dart` |
| Shell | `shell_keys` / `shell_modes` / `shell_chrome` parts |
| Workspace | part-file mixins (reload, edits, archive, git, milestones) |
| LocalBackend | domain libs + `rename_path` (retry lives here after merge) |

### Focus / live bugs

- `restoreModeFocus`; Escape after Shift+P/C; dirs `gi` hardening; pane-nav notes.

### Verification tooling

- `make test-maintain` / `verify-maintain` / `test-focus` / `test-parity` (maintain pack **temporary post–release26**).
- `make test-widgets` (was `shots`): scripted Shell keys/clicks + PNGs.
- `make test-interactive`: real `ops.exe`, AHK keys, `InteractiveProbe` status JSON, 20 s per-case timeout; cases sequenced on **one** process.
- Research proposal (uncommitted in meta): `ops-test-interactive-prove-behavior` — reset between cases, command/status protocol, no screenshot oracles.

### Integration hygiene

- Merged via `PR-maintain-test`; conflict folds (rename retry into `rename_path`; `paneFocus` into `shell_modes`).
- Feature branches removed; tips kept as local tags `PR-maintain-*`.

## What this session emphasized (for later readers)

1. Human-sized files beat clever frameworks.
2. Dual backends stay; parity and drift detectors catch silence.
3. Proof is Make + structured status, not agents staring at pixels.
4. Parallel worktrees are fine when paths don’t fight; merge order matters (backend extract before rename retry; shell thin before focus wiring).
5. Interactive tests exist to catch **OS focus**, which widget/`integration_test` layers do not prove.

---

## Next steps: compress before release26

Goal: **same product behavior**, less surface area — fewer functions, fewer parallel representations of the same fact, fewer lines an agent or human must hold. Release26 is the junction: compress knowledge now so the tree does not bloat through the next feature wave.

### A. Delete temporary scaffolding on purpose

- After release26: **remove `make test-maintain`** and the long file list; keep `test-focus`, `test-parity`, `key-drift`, `test-widgets`, `test-interactive`.
- Fold or archive one-off allowlists in key-drift once PLAN Keys and Help share one generator (single write path for chords).
- Close or verify `bugs.md` fixed-unverified items so the file stays short.

### B. One fact, one home (biggest compression)

These are the bloat engines: the same idea typed in two or three places.

| Fact today | Compress toward |
|------------|-----------------|
| Key chords (handler + Help `keyTable` + PLAN) | One Dart catalog → Help table generated; PLAN Keys synced by `/update-plan` or a check only |
| Git op on LocalBackend + Nvim/relay | Thin `RepoBackend` methods; shared pure helpers for shapes; parity only where drift is likely |
| Pane motion rules restated per mode | One nav helper / shared list-pane mixin; modes pass layout, not reimplement Up-past-end |
| Path row / hover / tooltip conventions | Already partly shared — finish pushing Changes/PR/Add-Ignore onto the same atoms |
| Status / focus for interactive + debug bar | One probe/status shape; debug bar reads it; interactive runner reads it |

### C. Shrink by deletion and inlining, not by new layers

Prefer:

- **Delete** dead experiments, unused wrappers, “just in case” adapters.
- **Inline** one-call helpers that only rename a call.
- **Merge** tiny files that always change together (if a “split” produced a 40-line file that is only used from one parent, consider folding back or keeping as `part` only).
- **Avoid** new abstraction packages for a single call site.

The maintain splits were correct for *navigation*; the next pass should ask per file: “does this earn its import tax?” If not, collapse.

### D. Data and model compression

- Derived lists: keep identity-keyed caches; kill getters that re-filter on every read (already a project rule — audit new code for regressions).
- Prefs / rail / branch links: one repair path (`_repair`-style); don’t add parallel “migrate” functions per field.
- Planning parsers: `late final` derived fields only; no RegExp built inside sorts.
- Fixtures: one snappy/files story; don’t grow parallel JSON dumps for every mode.

### E. Interactive prove-behavior (small, sharp)

From `ops-test-interactive-prove-behavior`:

- Command file / VM extension **`reset`** between cases (clear nav, overlays, known mode/focus) — **no** per-case cold start.
- Status fields only as cases need them; never PNG oracles.
- Mac key sender later; same status/command protocol.

That keeps the interactive suite from growing into a second app.

### F. Docs compression (agents bloat too)

- `CLAUDE.md`: keep always-on rules short; war stories and “for future Flutter projects” already partly separated — finish the split so the always-loaded blob stops growing.
- `PLAN.md`: TASK-268 (split) + Keys as the only normative key list once generated from code.
- One map at the top of PLAN: mode → state class → view file (orientation without archaeology).

### G. Suggested order (cheap → structural)

1. Key catalog + drift becomes “generate or fail” (removes triple edits).
2. Interactive `reset` + document that `test-maintain` dies after release26.
3. Pass over `lib/ui/changes_*` / `add_ignore/` / `shell_*`: fold files that did not earn independence; delete unused private widgets.
4. Pane-nav shared path: delete duplicated motion methods in Changes/PR/Dirs where identical.
5. CLAUDE/PLAN trim so agents stop re-teaching the same essay every session.

### Success metric

Not “more files.” **Fewer lines an expert must open to change one behavior**, and **one authoritative place** for keys, git shapes, and session status — with tests that fail when those places drift.

Functionality stays; the knowledge graph of the repo gets smaller.

---

## Review of part 1: bird's-eye view

Reviewed 2026-12-07, commits `3ba4349` to `27f423c` on `main`, not pushed.

Part 1 did three things:

1. **Cut six large files into smaller ones.** Mostly moved code. This is the bulk of the diff.
2. **Fixed a few real problems.** Focus lost after Escape, `gi` in Directories (hardened, cause
   unknown), a hidden ignore-load error, a Windows rename that failed now and then.
3. **Added ways to prove behavior.** New tests, new make targets, a real-window harness.

It made the files easier to find your way in. It did not make the code smaller or less coupled:
`lib/` grew by about 600 lines net, and `test/` plus `tool/` by about 1,150.

Verdict: sound and worth keeping, with one broken proof target and a few weak checks (below).

## Review of part 1: the changes in more detail

### File splits

Line counts from `wc -l`, before and now.

| File | Before | Now | Moved to | How |
|------|-------:|----:|----------|-----|
| `ui/add_ignore_view.dart` | 1408 | 905 | `ui/add_ignore/` (5) | separate libraries |
| `ui/changes_view.dart` | 1157 | 563 | `ui/changes/` (6) | separate libraries |
| `local/local_backend.dart` | 1212 | 844 | `local/` (4 + `files.dart`) | delegate classes |
| `tasks/workspace.dart` | 1146 | 331 | `workspace_*` (5) | parts, mixins |
| `state/changes.dart` | 1030 | 301 | `changes_*` (4) | parts, mixins |
| `ui/shell.dart` | 877 | 269 | `shell_*` (3) | parts, mixins |

### Behavior changes

- Escape in a closed branch or head picker goes to a named pane, not to an unnamed scope where
  Alt+[ and Alt+] were dead (`ui/focus_restore.dart`).
- Directories: a half-typed `g` is cleared when the filter takes focus; a letter without a
  `character` is read from its logical key.
- The Ignore dialog shows a load error instead of "needs a local repository".
- A rename retries up to 5 times on Windows "Access is denied" (`local/rename_path.dart`).
- `OPS_INTERACTIVE=1` makes the app write its focus and mode to a status file.

### Checks and tooling

| What | Proves |
|------|--------|
| `make key-drift` | Help and the Keys table in `PLAN.md` name the same chords |
| `make test-parity` | local and Neovim backends agree (stage, planning, staged diff) |
| `make test-focus` | the Escape, `gi` and key tests |
| `make test-maintain` | the 19 test files around the splits |
| `make verify-maintain` | `analyze`, then `test-maintain` |
| `make test-widgets` | was `make shots`; scripted walk with PNGs |
| `make test-interactive` | two cases in the real `ops.exe`, 20 s each |

`status_store_test` "two mode states" got `retry: 2` and a 30 s timeout.

## Review of part 1: findings

### Checked in this review

- `make test-maintain`: 126 tests, all passed.
- `make verify-maintain`: **fails**.
- Splits: I compared removed and added lines per commit. The two view splits, Changes state and
  Shell match apart from small differences. `LocalBackend` and `Workspace` have more new lines, as
  delegates and abstract declarations would need. This is a rough comparison, not a proof.
- Not run: the whole suite, `test-widgets`, `test-interactive` (takes the keyboard), the Mac.

### Problems, most important first

1. **`make verify-maintain` cannot pass.** `flutter analyze` exits 1 on the three infos we accept,
   so make stops and the test pack never starts. It was named as the "done" proof in `CLAUDE27.md`
   and in the `ops-maintainability` tasks. An agent added it (`4abe93e`, `e7b675a`). Decided
   2026-12-07: keep it and `test-maintain` for now; remove both once release26 is pushed and its
   release is built.
2. **The file budget in `CLAUDE.md` was stale** (fixed after this review): it listed the sizes
   from before the splits.
3. **The part-file splits are not decoupling.** Changes state is a chain
   (fields → diffs → panes → actions → remotes), Shell is a similar chain, and all share private
   state. You still have to hold the whole class in your head. The `Workspace*` mixins also have
   public names.
4. **Key drift is weaker than it sounds.** It compares one flat set of chords for the whole app, so
   a key removed from one mode but present in another goes unseen. It does not look at the
   handlers. It is a 386-line parser with allowlists, one of which hides a real gap: `Shift+P` is
   missing from Help.
5. **The planning parity test can pass without comparing.** On a Neovim error whose text contains
   "tracking" it returns early and shows as passed, not skipped.
6. **The `gi` fix is unproven.** The cause is still unknown, and nothing shows the interactive case
   failed before the fix.
7. **A retry hides a flake.** `status_store_test` still races under concurrency.
8. **Nothing is closed.** TASK-269 to 278 are `Needs Test`, `bugs.md` says `fixed-unverified`, and
   the `ops-test-interactive-prove-behavior` proposal is untracked in `nvimos-meta`.
9. Small: `CLAUDE.md` and the Makefile said `claude27.md` (fixed after this review).
10. Small: the pack left one empty `nvimos_repo_*` folder in `%TEMP%` (removed). Which test made
    it was not traced.

## Opinion: what part 2 should be

A recommendation, nothing decided.

### Do, in this order

1. **Make the proofs true** (small): make `verify-maintain` able to pass while it is kept, and fix
   the early return in the parity test.
2. **Close part 1** before changing more: run the whole suite and `test-interactive`, try `gi` and
   Escape by hand once, move the tasks on.
3. **One key catalog** (A and B above): Help is generated from it, and the drift parser and its
   allowlists go away. This is the clearest real compression.
4. **Shared pane motion**, only where the code is the same today. Measure the duplication first.
5. **Trim `CLAUDE.md`**: history and war stories out of the always-loaded file.

### Do later, or not as written

- **Interactive `reset`** (E): wait until a third or fourth case needs it. It adds code, so it is
  not compression.
- **Folding small files back** (C): low value, and it undoes work just reviewed.
- **One status shape for debug bar and probe** (B): the probe is 49 lines. Leave it.
- **Data and model audit** (D): no known problem; the existing rules cover it.

### Change the success metric

"Fewer lines to open" cannot be checked as written. Take two or three typical changes (add a key,
add a git query, change a list motion) and count the files each one touches, before and after.
