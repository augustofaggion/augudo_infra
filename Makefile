# augudo-infra — command surface.
# Just type `make` to see everything. Most of the time you only need `make test`.

.DEFAULT_GOAL := help

.PHONY: help test test-build lint clean

help: ## Show this help
	@echo "augudo-infra — available commands:"
	@echo
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'
	@echo

test: ## Run ALL local checks (actionlint + build-push). Exit 0 = safe to tag.
	@./tests/run.sh

test-build: ## Run only the build-push behavior test (skips actionlint)
	@./tests/build-push.test.sh

lint: ## Lint the workflow YAML only (fast)
	@if command -v actionlint >/dev/null 2>&1; then \
		actionlint; \
	else \
		docker run --rm -v "$(CURDIR)":/repo -w /repo rhysd/actionlint:latest -color; \
	fi
	@echo "✓ workflows valid"

clean: ## Remove any leftover test registry container / fixture images
	@docker rm -f augudo-test-registry >/dev/null 2>&1 || true
	@docker images --filter=reference='localhost:5001/*/*' -q | xargs -r docker rmi >/dev/null 2>&1 || true
	@echo "✓ cleaned"
