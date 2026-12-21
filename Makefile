# nvimos frontend: Flutter Windows app for reviewing branches, staging, and OpenSpec/Backlog tasks.
# Recipes run in pwsh (native Windows GNU make). Start with:  make help
# Variables are lowercase (make test test_timeout=30s); only the ones exported for other tools keep
# the names those tools read (PUB_CACHE, CMAKE_BUILD_PARALLEL_LEVEL).

SHELL       := pwsh.exe
.SHELLFLAGS := -NoProfile -NoLogo -Command

# This machine's own settings (git-ignored, optional). `:=` there also beats an environment
# variable; a value on the command line beats both.
-include mk/local.mk

flutter_root ?= C:/tools/flutter
export PUB_CACHE ?= C:/tools/pub-cache
flutter := $(flutter_root)/bin/flutter.bat
port    ?= 6666
# Per-test timeout of make test; a bare `flutter test` uses dart_test.yaml's shorter one (11s).
test_timeout ?= 55s
# Test files at a time; empty: one per physical core, counted by the machine that runs them.
test_concurrency ?=
concurrency_flag = $(if $(test_concurrency),--concurrency=$(test_concurrency))
# Parallel jobs of the native build (CMake / MSBuild); `cmake --build` reads CMAKE_BUILD_PARALLEL_LEVEL.
build_concurrency ?= 4
export CMAKE_BUILD_PARALLEL_LEVEL := $(build_concurrency)

.PHONY: help run live build all dev single releasepromote test test-fast analyze key-drift test-parity test-focus test-maintain verify-maintain test-interactive test-widgets shots-live pdf-check icon nvim timings test-times measure configure snappy snappy-app snappy-baseline planning-churn show-files

# `make help` prints the `##@` lines as section headers and `target: ## text` as entries: one short
# line each. Paths, options and why go in plain comments above the target.
.DEFAULT_GOAL := help

##@ run

# Neovim listens on 127.0.0.1:$(port) with the relay plugin from ../nvimos-relay, put on the rtp after
# the config (which may reset rtp).
nvim: ## Neovim with the relay plugin (port=6666)
	nvim --listen 127.0.0.1:$(port) -c 'set rtp^=$(CURDIR)/../nvimos-relay | runtime plugin/nvimos.lua'

run: ## run the app (debug)
	$(flutter) run -d windows

# restart=1: a hot restart on save instead of a hot reload.
live: ## run the app, hot-reload on save (restart=1)
	pwsh -NoProfile -File tool/live.ps1 -Flutter "$(flutter)" $(if $(restart),-Restart,)

# Unpacks test/fixtures/files_snappy.json the same way snappy does (out/files-snappy-repo), then
# opens the debug app on that folder so you can browse Changes / Add and Ignore / Pull request.
# unpack=1: only materialize the repo (no flutter run). Same as: dart run tool/show_files_fixture.dart
show-files: ## open the app on the unpacked files_snappy fixture (unpack=1)
	$(flutter_root)/bin/dart.bat run tool/show_files_fixture.dart $(if $(unpack),--unpack-only,)

# The Repos crawl without the window: matches, skips per reason, the slowest and widest folders.
# ops.exe is a GUI program, so the shell would not wait for it: Start-Process -Wait does, and passes
# its exit code on. dir=C:/ depth=7 limit=20000 skips=1 (every skipped folder); exe= another build.
ops_exe ?= build/windows/x64/runner/Debug/ops.exe
crawl_args = --crawl $(if $(dir),"$(dir)") $(if $(depth),--depth $(depth)) $(if $(limit),--limit $(limit)) $(if $(skips),--skips)
crawl: ## the Repos crawl in the terminal (dir= depth= limit= skips=1)
	$$p = Start-Process -FilePath '$(ops_exe)' -ArgumentList '$(crawl_args)' -Wait -NoNewWindow -PassThru; exit $$p.ExitCode

##@ build

# Everyday builds have PDF off (fast); single and release turn every option on and switch PDF back
# off when done, including when a later step fails (tool/release_steps.ps1). The release workflow
# does the same configure step; its runner is thrown away, so a failed job there leaves nothing on.

# A running copy of the exe a build writes is moved aside, or, when Windows refuses that, closed
# after a prompt; kill=1 kills it without asking. Only processes of that very file (tool/free_exe.ps1).
kill ?=
kill_flag = $(if $(kill),-Kill)

# build/windows/x64/runner/Debug, the exe run and live use.
dev: ## debug exe (fast, PDF off; kill=1)
	pwsh -NoProfile -File tool/dev_build.ps1 -Flutter '$(flutter)' $(kill_flag)

version ?= $(shell pwsh -NoProfile -Command "Get-Date -Format yyyy-MM-dd")

# dist/ops-windows-x64-<version>-single.exe (version= defaults to today), copied to
# ~/.local/bin/ops.exe; needs Enigma Virtual Box. A bare Release ops.exe would need its dll and data/.
single: ## one-file exe, all options, installed to ~/.local/bin (kill=1)
	pwsh -NoProfile -File tool/release_steps.ps1 -Mode single -Version '$(version)' -Flutter '$(flutter)' $(kill_flag)

# The zip and the one-file exe from one build, uploaded as a GitHub *prerelease* v<version> of
# nvimos/ops. Promote it to Latest with `make promote tag=v…` or the Promote workflow after a try-out.
release: ## GitHub prerelease: zip + one-file exe, all options
	pwsh -NoProfile -File tool/release_steps.ps1 -Mode release -Version '$(version)' -Flutter '$(flutter)' -Prerelease

# single first: it turns every option on and back off, so dev then builds with PDF off as usual.
all: single dev ## both builds: single, then dev

# tag=vYYYY-MM-DD (required). Refuses a tag that is not a prerelease; marks it Latest.
promote: ## turn a prerelease into Latest (tag=v…)
	pwsh -NoProfile -File tool/promote.ps1 -Tag '$(tag)'

# The Release folder (build/windows/x64/runner/Release), with whatever options are configured now.
# Not a step of single or release: those turn every option on themselves.
build:
	$(flutter) build windows --release

##@ test

# test_timeout=Ns per test (dart_test.yaml holds the shorter default), test_concurrency=N files at a time.
# tool/test.ps1 shortens suite paths to basename without .dart (local and the same script in CI).
# reporter ?= silent
reporter ?= compact

test: ## all tests but the verify and integration suites (headless Neovim)
	pwsh -NoProfile -File tool/test.ps1 -Flutter '$(flutter)' -Reporter '$(reporter)' --timeout $(test_timeout) $(concurrency_flag) --exclude-tags=verify,integration

test-fast: ## all tests but the verify and integration suites, stop at the first failure
	pwsh -NoProfile -File tool/test.ps1 -Flutter '$(flutter)' -Reporter '$(reporter)' --timeout $(test_timeout) $(concurrency_flag) --exclude-tags=verify,integration --fail-fast

test-integration: ## integration tests only (real git/files, slower)
	$$temp = if (Test-Path '$(letter):') { '$(letter):/nvimos-tmp' } else { '' }; if ($$temp) { New-Item -ItemType Directory -Force $$temp | Out-Null }; $$testArgs = @('-Flutter','$(flutter)','-Reporter','$(reporter)','--timeout','160s','$(concurrency_flag)','--tags=integration'); if ($$temp) { $$testArgs += @('-TestTemp', $$temp) }; pwsh -NoProfile -File tool/test.ps1 @testArgs; exit $$LASTEXITCODE

# The tests of test/verify (TASK-414): they prove a task's Verify boxes; run between releases or to
# check a feature. oneoff=0 leaves the one-offs out, task=<n> runs test/verify/verify_task_<n>_test.dart.
test-verify: ## the verify suite only (oneoff=0, task=<n>)
	pwsh -NoProfile -File tool/test.ps1 -Flutter '$(flutter)' -Reporter '$(reporter)' --timeout $(test_timeout) $(concurrency_flag) --tags=verify $(verify_args)
	@Write-Output 'real-window cases: make test-interactive case=verify-*'

verify_args = $(strip $(if $(filter 0,$(oneoff)),--exclude-tags=oneoff) $(if $(task),test/verify/verify_task_$(task)_test.dart))

analyze: ## static analysis
	$(flutter_root)/bin/dart.bat tool/analyze_baseline.dart --flutter '$(flutter)'

##@ focused

# Narrow packs of the suite for one concern, headless like make test.
# ops-maintainability / CLAUDE27.md: proof is these targets, not computer-use or a one-off live click. "Done" for the
# maintain splits means `make verify-maintain` green; "used like a user" means
# `make test-widgets` (keys/clicks + PNGs). Every flake we hit becomes a wait or a test.

# Help's key catalog (lib/ui/key_catalog.dart) vs plan-md/keys.md, table by table.
key-drift: ## Help keys vs PLAN Keys
	$(flutter) test test/key_drift_test.dart

# LocalBackend vs NvimBackend on high-traffic ops (status, ignore, stage/unstage, planning, staged
# diff). Needs a working Neovim on PATH; soft-skips only a missing-relay NvimError for planning.
test-parity: ## LocalBackend vs NvimBackend parity
	pwsh -NoProfile -File tool/test.ps1 -Flutter '$(flutter)' --timeout $(test_timeout) --concurrency=1 test/local_backend_parity_test.dart

# Escape after Shift+P/C, dirs gi, key sequences, Help/PLAN drift (ops-maintainability focus pack).
maintain_focus_tests := \
	test/key_drift_test.dart \
	test/branch_picker_test.dart \
	test/branch_keys_test.dart \
	test/key_sequence_test.dart \
	test/dirs_view_test.dart

test-focus: ## Escape restore, dirs gi, key drift
	pwsh -NoProfile -File tool/test.ps1 -Flutter '$(flutter)' --timeout $(test_timeout) --concurrency=1 $(maintain_focus_tests)

# Smoke after the ops-maintainability extracts (TASK-269…278): focus + Add/Ignore + Changes +
# shell + Workspace + LocalBackend + archive rename + status_store. concurrency=1 so status_store's
# two-mode case is not fighting other files. Not part of `make test` (narrower, intentional).
maintain_tests := \
	$(maintain_focus_tests) \
	test/add_ignore_view_test.dart \
	test/add_ignore_state_test.dart \
	test/changes_view_test.dart \
	test/changes_state_test.dart \
	test/changes_diff_cache_test.dart \
	test/shell_modes_test.dart \
	test/shell_resize_test.dart \
	test/workspace_test.dart \
	test/workspace_reload_test.dart \
	test/workspace_load_test.dart \
	test/local_backend_test.dart \
	test/local_backend_parity_test.dart \
	test/archive_fallback_test.dart \
	test/status_store_test.dart

# Temporary: once release26 is pushed and its release is built, remove test-maintain, verify-maintain
# and the maintain_tests list. Keep the narrower targets, test-interactive and test-widgets.
test-maintain: ## maintainability pack (focus, UI extracts, backends; remove after release26)
	pwsh -NoProfile -File tool/test.ps1 -Flutter '$(flutter)' --timeout $(test_timeout) --concurrency=1 $(maintain_tests)

# Deterministic "done" proof for ops-maintainability (claude27: done means proven). analyze +
# test-maintain. For the user-like walk with evidence, run `make test-widgets` after this (or alone).
# analyze checks the shrink-only infos in tool/analyze_baseline.txt; warnings and errors still fail.
verify-maintain: analyze test-maintain ## analyze + maintainability pack (remove after release26)

##@ window

# These open a real app window and may take the keyboard: not while you are typing elsewhere.

# Real ops.exe + Win32 focus/keys (tool/interactive/). Not in make test / CI. Needs make dev
# (or exe=). Takes the keyboard for a few minutes. case=dirs-gi to run one file, case=verify-* the
# verify checks (results/verify/report.md and result-<commit>.json, tracked by git).
# Per-case timeout default 20s (dirs-gi ~10s, escape-alt-bracket ~3s after startup).
exe ?=
case ?=
interactive_timeout ?= 20
test-interactive: ## real-window cases and verify checks (make dev first)
	pwsh -NoProfile -File tool/interactive/run.ps1 $(if $(exe),-Exe '$(exe)',) $(if $(case),-Case '$(case)',) -CaseTimeoutSeconds $(interactive_timeout)

# The release workflow's PDF check: PDF on (PDFium builds, slow), the sample's pages drawn in the
# Windows app (a window opens), PDF off again, also on a failure.
pdf-check: ## PDF build draws the sample's pages
	pwsh -NoProfile -File tool/pdf_check.ps1 -Flutter "$(flutter)"

##@ visual

# Evidence for a person to look at: PNGs of the app, few or no assertions.

# Widget-test visual pass (Phase 1 of `working WIP continue.md`): real Shell over a throwaway
# local repo, real keys and clicks, a check after each step and a PNG in out/visual with shots.md.
# Not part of `make test`: writes files and waits in real time for the backend (own timeout).
test-widgets: ## visual pass as widget tests (keys/clicks + PNGs in out/visual)
	$(flutter) test tool/visual_pass_test.dart --timeout 180s

# Print-true twin: Debug build (make dev first), PrintWindow capture, optional Alt+<n> walk.
# Takes the keyboard briefly; evidence only, no assertions.
modes ?=
shots-live: ## built-app window PNGs (modes= to walk some)
	pwsh -NoProfile -File tool/shots_live.ps1 $(if $(modes),-Modes '$(modes)',)

##@ timing

which  ?= last
filter ?=

# Milliseconds per action the app recorded; which=last|totals|<n sessions back>, filter=tasks.
timings: ## UI timings the app recorded
	@pwsh -NoProfile -File tool/timings.ps1 -Which '$(which)' -Filter '$(filter)'

show    ?=
history ?=
n       ?=

# What tool/test.ps1 recorded of the test runs (%APPDATA%/nvimos/test-times), read only: no test
# runs. show=files (default)|cases|failed, history=<test file>, filter=<text>, n=<rows> (10; 0 all).
test-times: ## recorded test times (show=cases|failed, history=, filter=)
	@$(flutter_root)/bin/dart.bat tool/test_times.dart 'show=$(show)' 'history=$(history)' 'filter=$(filter)' 'n=$(n)'

# Tasks checkbox clicks in a 300-task repo with a headless Neovim.
measure: ## time Tasks checkbox clicks
	pwsh -NoProfile -File tool/test.ps1 -Flutter '$(flutter)' test/timing_measure_test.dart

# The widget test on the snapshot, a table per view; also part of make test. The memory of each
# file's run (flutter_tester, with the Dart heap: --enable-vmservice) is printed and logged in
# %APPDATA%/nvimos/snappy (memory.tsv and one .memory.json per run); make test logs none.
snappy: ## responsiveness checks (Tasks, file modes), memory logged
	$$env:SNAPPY_MEMORY_LOG = (Join-Path $$env:APPDATA 'nvimos/snappy'); pwsh -NoProfile -File tool/test.ps1 -Flutter '$(flutter)' --enable-vmservice test/snappy_tasks_test.dart test/snappy_files_test.dart

strict ?=
churn  ?= 1

# The profile app on Windows (a window opens for a few minutes): frame timings per view, recorded in
# %APPDATA%/nvimos/snappy-app (local state, not git) and compared with
# test/fixtures/snappy_app_baseline.json; strict=1: drift fails too. The Tasks part runs with the
# planning churn ticking boxes in its fixture (TASK-266); churn=0 turns it off.
snappy-app: ## frame timings in the profile app (strict=1, churn=0)
	pwsh -NoProfile -File tool/snappy_app.ps1 -Flutter "$(flutter)" -Churn '$(churn)' $(if $(strict),-Strict,)

dir     ?=
seconds ?= 60

# Ticks and unticks checkboxes at random in a planning folder (dir=, a temp copy: anything outside
# the temp folder is refused), every 200-800 ms for seconds= (default 60), one line per write.
planning-churn: ## churn checkboxes in a temp planning copy (dir=, seconds=)
	$(flutter_root)/bin/dart.bat run tool/planning_churn.dart '$(dir)' --seconds=$(seconds)

# The slowest of the last 3 snappy-app runs per key (from %APPDATA%/nvimos/snappy-app); commit the
# baseline fixture by hand.
snappy-baseline: ## new snappy-app baseline
	$(flutter_root)/bin/dart.bat run tool/snappy_baseline.dart

##@ away

# The resume contract of the `away` tool (nvimos-away-team): away runs `make away-resume` while
# `make away-remaining` prints `remaining work = yes`; it wants both as literal rules in this
# Makefile. The logic is in tool/away/*.sh, run with sh. Multi-agent flow as in nvimos-away-team:
# a cheap model simulates the run (subq-savant), the builder works (the oc3 models, rotated per run), each branch
# is reviewed by a rotating free model (subq-savant, iceman-contributor, beam-contributor); all
# opencode-go/*. Only wet=1 works the agent; without it the target prints the command and prompt.
.PHONY: away-resume away-remaining away-status remaining

# last-resort model (away add away-resume model=...): the builders are the oc3 models, rotated per run
# (tool/away/resume-rotate.sh). Effort and budget are named in the prompt, the
# hard cap is `away add --timeout`
model ?= opencode-go/deepseek-v4.1-flash
effort ?= default
max-runtime ?= 3h

away-resume: ## one agent session over away-tasks.md (wet=1 to run; model= effort=)
	@sh tool/away/resume-rotate.sh '$(wet)' '$(model)' '$(effort)' '$(max-runtime)'
	@sh tool/away/remaining.sh away-tasks.md

# open boxes at column 0 that are not blocked: `(blocked: ...)` on the box's first line
away-remaining: ## open, unblocked boxes in away-tasks.md, as away reads them
	@sh tool/away/remaining.sh away-tasks.md

away-status: ## away scheduler state, this folder's jobs, and remaining work
	@away status; away list . -v; sh tool/away/remaining.sh away-tasks.md

# alias so `away add away-resume` seeds its count (away scans for a column-0 `remaining:` rule)
remaining: away-remaining

##@ other

# The snapshot- and mac- targets. `make help` lists only each file's help-<name> target, here under
# other; that target lists the file's own section.
include mk/snapshot.mk
include mk/mac.mk
-include mk/ramdisk.mk

# pdf=on|off (pdfrx + PDFium, slow; default off), markdown=on|off, html=on|off, asciidoc=on|off
# (default on); kept until changed; none given: prints them.
configure: ## build options: pdf, markdown, html, asciidoc = on|off
	pwsh -NoProfile -File tool/configure.ps1 $(configure_args) -Flutter "$(flutter)"

# Only the options given on the command line; the rest keep what is configured.
configure_args = $(strip $(if $(pdf),-Pdf '$(pdf)') $(if $(markdown),-Markdown '$(markdown)') $(if $(html),-Html '$(html)') $(if $(asciidoc),-AsciiDoc '$(asciidoc)'))

# windows/runner/resources/app_icon.ico from assets/icon/ops.svg, and app_icon_dev.ico (a wrench on
# the logo) from assets/icon/ops-dev.svg; Runner.rc picks the dev one under _DEBUG.
icon: ## redraw the app icons
	pwsh -NoProfile -File tool/icon.ps1
	pwsh -NoProfile -File tool/icon.ps1 -Svg assets/icon/ops-dev.svg -Out windows/runner/resources/app_icon_dev.ico

# The lines piped in, as the help list: `##@` lines as headers, `target: ## text` as entries. Also
# used by the help-<name> targets of mk/*.mk. (\# is a literal # in a make variable.)
help_format = Select-String -Pattern '^\#\#@ (.*)', '^([a-z-]+):.*\#\# (.*)' | ForEach-Object { $$g = $$_.Matches[0].Groups; if ($$_.Line.StartsWith('\#\#@')) { ''; $$g[1].Value } else { '  {0,-16} {1}' -f $$g[1].Value, $$g[2].Value } }

# An included file adds only its help-<name> line here.
help: ## this list
	@Get-Content Makefile | ForEach-Object { if ($$_ -match '^include (\S+)') { Get-Content $$Matches[1] | Where-Object { $$_ -match '^help-' } } else { $$_ } } | $(help_format)


