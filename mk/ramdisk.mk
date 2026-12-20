##@ ramdisk (Windows, on demand)

.PHONY: ramdisk ramdisk-remove ramdisk-status test-integration-ram

size ?= 2g
letter ?= R

# Create an on-demand RAM disk (default 1g) and point the tests at it.
# Usage: make ramdisk size=1g
ramdisk: ## create on-demand RAM disk (size=2g, letter=R)
	pwsh -NoProfile -File tool/ramdisk.ps1 -Mode create -Size '$(size)' -Letter '$(letter)'

ramdisk-remove: ## remove the on-demand RAM disk
	pwsh -NoProfile -File tool/ramdisk.ps1 -Mode remove -Letter '$(letter)'

ramdisk-status: ## show whether the RAM disk is present
	pwsh -NoProfile -File tool/ramdisk.ps1 -Mode status -Letter '$(letter)'

# Run the suite with TEMP/TMP/TMPDIR on the RAM disk.
test-integration-ram: ## run tests on the RAM disk (ramdisk must exist)
	pwsh -NoProfile -File tool/test.ps1 -Flutter '$(flutter)' -Reporter '$(reporter)' -TestTemp '$(letter):/nvimos-tmp' --timeout $(test_timeout) $(concurrency_flag) --exclude-tags=verify,integration