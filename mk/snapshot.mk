##@ snapshot

# The fixtures the snappy checks (make snappy, make snappy-app) run on. Both read a repository and
# write a JSON file under test/fixtures; the source repository is only read.

.PHONY: help-snapshot snapshot snapshot-files

# Not help: a second help target would override the Makefile's. `make help` shows only this line.
help-snapshot: ## the fixtures of the snappy checks
	@Get-Content mk/snapshot.mk | Where-Object { $$_ -notmatch '^help-' } | $(help_format)

from ?= ../nvimos-meta

# test/fixtures/tasks_snappy.json from a planning repo (from=<path>, default ../nvimos-meta): the
# backlog tasks, OpenSpec changes and branch list, structure verbatim, prose cut short. Refresh it
# when the planning repo's shape has moved on; review the JSON diff before committing.
snapshot: ## Tasks fixture for the snappy checks from a planning repo (from=)
	$(flutter_root)/bin/dart.bat run tool/snappy_fixture.dart '$(from)'

# test/fixtures/files_snappy.json from any repository's file list (from=<path>, e.g. a home folder).
# One-off capture (TASK-253): do not re-run to "refresh" in ordinary work; rebuild only on purpose.
# Rules: %APPDATA%/nvimos/files-fixture.rules (private; never commit). Audit the JSON before a push.
snapshot-files: ## file-modes fixture from a repo's files (from=); one-off, needs the private rules
	$(flutter_root)/bin/dart.bat run tool/files_fixture.dart '$(from)'
