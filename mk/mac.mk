##@ mac

# The Mac runner (tool/mac.ps1, tool/mac/*.sh): ~/tools for Flutter and Neovim, ~/$(mac_dir) for the
# bare ops.git (origin: GitHub over HTTPS; the remote m1 here), its worktree ops and the relay.
# Included by the Makefile; uses its test_timeout and test_concurrency.

.PHONY: help-mac mac-bootstrap mac-ollama mac-ngrok mac-ngrok-url mac-snappy mac-test mac-prune

# Not help: a second help target would override the Makefile's. `make help` shows only this line.
help-mac: ## the Mac runner: tests and snappy there, bootstrap, ngrok
	@Get-Content mk/mac.mk | Where-Object { $$_ -notmatch '^help-' } | $(help_format)

mac_host ?= m1
mac_dir  ?= ts
dirty    ?=
mac_args = -MacHost '$(mac_host)' -Dir '$(mac_dir)'

# Idempotent: a second run prints nothing. Also adds the remote m1 here.
mac-bootstrap: ## set up the Mac runner from nothing (mac_host=m1)
	pwsh -NoProfile -File tool/mac.ps1 -What bootstrap $(mac_args)

ollama_user ?=

# tool/mac/ollama.sh: Ollama as a boot service (as ollama_user=, default: the account it runs as
# now), the models, their context variants, the names cli and code, OpenCode on them. Idempotent.
mac-ollama: ## local models and OpenCode on the Mac (ollama_user=)
	pwsh -NoProfile -File tool/mac.ps1 -What ollama $(mac_args) $(if $(ollama_user),-OllamaUser '$(ollama_user)',)

# tool/mac/ngrok.sh: an ngrok TCP endpoint to the Mac's sshd as a boot service (com.ngrok.ssh).
# First run: set $env:NGROK_AUTHTOKEN. Idempotent; prints the ssh command for the current address.
mac-ngrok: ## ssh into the Mac from anywhere through ngrok (NGROK_AUTHTOKEN once)
	pwsh -NoProfile -File tool/mac.ps1 -What ngrok $(mac_args)

mac-ngrok-url: ## the ssh command for the Mac's current ngrok address
	pwsh -NoProfile -File tool/mac.ps1 -What ngrok-url $(mac_args)

# A run pushes HEAD to m1 (refs/heads/mac-run/<branch>) and ../nvimos-relay to the Mac's relay clone,
# then tests there in the branch's own place (main: ~/ts/ops; other branches: ~/ts/wt/<branch>), so
# runs from several worktrees here go side by side. Output printed and saved in out/mac.
files ?=
# relay=<path>: a relay checkout other than ../nvimos-relay (a relay worktree of the same work).
relay ?=
mac_run = $(mac_args) $(if $(dirty),-Dirty,) -Timeout '$(test_timeout)' $(if $(test_concurrency),-Concurrency $(test_concurrency))$(if $(relay),-Relay '$(relay)',)

mac-test: ## tests on the Mac, the whole suite or files="test/a_test.dart ..." (dirty=1: uncommitted too)
	pwsh -NoProfile -File tool/mac.ps1 -What test $(mac_run) -Files '$(files)'

mac-snappy: ## snappy checks on the Mac (dirty=1: uncommitted too)
	pwsh -NoProfile -File tool/mac.ps1 -What snappy $(mac_run)

mac-prune: ## remove the Mac's places and mac-run refs of branches deleted here
	pwsh -NoProfile -File tool/mac.ps1 -What prune $(mac_args)
