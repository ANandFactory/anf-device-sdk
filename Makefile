# anf-device-sdk
#
#   make test        Build + test all platforms
#   make check       Check drift against platform SDK
#   make mirror      Push to GitHub mirror
#   make help        Show all targets

SWIFT_BUILD_DIR ?= /tmp/swift-build-$(shell whoami)

.DEFAULT_GOAL := help

.PHONY: help test test-c test-swift check mirror

help: ## Show all targets
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

test: test-c test-swift ## Run all tests
	@echo ""
	@echo "═══ All tests passed ═══"

test-c: ## Run C SDK tests
	@echo "── C tests ──"
	@cc -Wall -Wextra -Werror -std=c99 \
		-Icore/include -Icore/src \
		core/src/frame.c core/src/session.c core/src/hello.c \
		core/src/ack.c core/src/json_util.c \
		tests/test_frame.c \
		-o /tmp/anf_test_frame && /tmp/anf_test_frame
	@cc -Wall -Wextra -Werror -std=c99 \
		-Icore/include -Icore/src \
		core/src/frame.c core/src/session.c core/src/hello.c \
		core/src/ack.c core/src/json_util.c \
		tests/test_conformance.c \
		-o /tmp/anf_test_conform && /tmp/anf_test_conform

test-swift: ## Run Swift SDK build
	@echo "── Swift build ──"
	@swift build --scratch-path $(SWIFT_BUILD_DIR) 2>&1 | tail -5

check: ## Check drift against platform SDK (anandfactory-sdk)
	@if [ ! -d "../anandfactory-sdk/.git" ]; then \
		echo "⚠ ../anandfactory-sdk not found — clone it next to this repo for drift checks"; \
		exit 1; \
	fi
	@bash tools/check-sdk-drift.sh . ../anandfactory-sdk

mirror: ## Push to GitHub mirror
	ssh vps 'cd ~/git/anf-device-sdk.git && git push github main --tags' 2>&1
	@echo "✓ Mirrored to github.com/ANandFactory/anf-device-sdk"
