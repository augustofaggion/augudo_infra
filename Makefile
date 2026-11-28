# augudo-infra — command surface.
# Just type `make` to see everything. Most of the time you only need `make test`.

.DEFAULT_GOAL := help

# Version for `make release`, e.g. make release VERSION=v0.2.0
VERSION ?=

.PHONY: help test test-build test-deploy lint clean tags release promote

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

test-deploy: ## Real deploy smoke test via deploy.sh (DEPLOY_TEST_HOST=<host>, default localhost)
	@./tests/deploy.test.sh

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

tags: ## List released version tags
	@git tag -l --sort=-v:refname | sed 's/^/  /' || true

release: ## Tag a version and push it (make release VERSION=v0.2.0). Runs tests first.
	@test -n "$(VERSION)" || { echo "Usage: make release VERSION=v0.2.0"; exit 1; }
	@echo "$(VERSION)" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$$' \
		|| { echo "✗ VERSION must look like v1.2.3 (got '$(VERSION)')"; exit 1; }
	@test -z "$$(git status --porcelain)" \
		|| { echo "✗ Working tree is dirty — commit everything first, then release."; exit 1; }
	@git rev-parse "$(VERSION)" >/dev/null 2>&1 \
		&& { echo "✗ Tag $(VERSION) already exists."; exit 1; } || true
	@echo "→ Running tests before tagging (a tag must point at green code)…"
	@$(MAKE) --no-print-directory test
	@git tag -a "$(VERSION)" -m "Release $(VERSION)"
	@git push origin "$(VERSION)"
	@# Move the floating major tag (e.g. v0) to this release so @v0 == newest.
	@# -f is required because we are deliberately re-pointing a tag that already exists.
	@MAJOR="$$(echo '$(VERSION)' | cut -d. -f1)"; \
		echo "→ Moving floating major tag $$MAJOR -> $(VERSION)…"; \
		git tag -f "$$MAJOR" "$(VERSION)" >/dev/null; \
		git push -f origin "$$MAJOR"; \
		echo; \
		echo "✓ Released $(VERSION) and moved $$MAJOR."; \
		echo "  Exact pin (clients — frozen, safe):   @$(VERSION)"; \
		echo "  Moving major (your blog — newest):    @$$MAJOR"; \
		echo "  Optional GitHub Release: gh release create $(VERSION) --generate-notes"

promote: ## Point the floating major tag at an EXISTING release (make promote VERSION=v0.1.2)
	@test -n "$(VERSION)" || { echo "Usage: make promote VERSION=v0.1.2"; exit 1; }
	@git rev-parse "$(VERSION)" >/dev/null 2>&1 \
		|| { echo "✗ Tag $(VERSION) does not exist — release it first."; exit 1; }
	@# -f re-points a tag that already exists; here we move the major alias on purpose.
	@MAJOR="$$(echo '$(VERSION)' | cut -d. -f1)"; \
		git tag -f "$$MAJOR" "$(VERSION)" >/dev/null; \
		git push -f origin "$$MAJOR"; \
		echo "✓ Moved $$MAJOR -> $(VERSION). Consumers on @$$MAJOR now get $(VERSION)."
