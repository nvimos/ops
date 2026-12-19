##@ away

# The resume contract of the `away` tool (nvimos-away-team): away runs `make away-resume` while
# `make away-remaining` prints `remaining work = yes`. The logic is in tool/away/*.sh (run with
# sh, so it does not depend on the pwsh shell of this Makefile).
# Multi-agent flow as in nvimos-away-team: a cheap model simulates the run (subq-savant), the
# builder works (deepseek flash) and has each branch reviewed by a rotating free model
# (subq-savant, iceman-contributor, beam-contributor); all opencode-go/*.

.PHONY: help-away away-resume away-remaining away-status remaining

# Not help: a second help target would override the Makefile's. `make help` shows only this line.
help-away: ## unattended agent runs: away-resume, away-remaining, away-status
	@Get-Content mk/away.mk | Where-Object { $$_ -notmatch '^help-' } | $(help_format)

# model for the builder (away add away-resume model=<provider>/<model>); only opencode-go/* models
model ?= opencode-go/deepseek-v4.1-flash
# effort level named in the prompt; wall-clock budget named in the prompt (hard cap: away add --timeout)
effort ?= default
max-runtime ?= 3h

# Without wet=1 it prints the command and the prompt and runs nothing. Only wet=1 works the agent.
away-resume: ## one agent session over away-tasks.md (wet=1 to run; model= effort=)
	@sh tool/away/resume.sh '$(wet)' '$(model)' '$(effort)' '$(max-runtime)'
	@sh tool/away/remaining.sh away-tasks.md

# Open boxes at column 0 that are not blocked: `(blocked: ...)` on the box's first line.
away-remaining: ## open, unblocked boxes in away-tasks.md, as away reads them
	@sh tool/away/remaining.sh away-tasks.md

away-status: ## away scheduler state, this folder's jobs, and remaining work
	@away status; away list . -v; sh tool/away/remaining.sh away-tasks.md

# alias so `away add away-resume` seeds its count (away scans for a column-0 `remaining:` rule)
remaining: away-remaining
