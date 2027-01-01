PWD := $(shell pwd)

# Detect Python and pip commands
PYTHON := $(shell command -v python3 2>/dev/null || command -v python 2>/dev/null)
PIP := $(shell command -v pip3 2>/dev/null || command -v pip 2>/dev/null)

# Validate Python and pip are available
.PHONY: check-python
check-python:
	@if [ -z "$(PYTHON)" ]; then \
		echo "Error: Python is not installed. Please install Python (Python 3 recommended)."; \
		exit 1; \
	fi
	@if [ -z "$(PIP)" ]; then \
		echo "Error: pip is not installed. Please install pip."; \
		exit 1; \
	fi

# see https://github.com/open-telemetry/build-tools/releases for semconvgen updates
# Keep links in semantic_conventions/README.md and .vscode/settings.json in sync!
SEMCONVGEN_VERSION=0.17.0

# TODO: add `yamllint` step to `all` after making sure it works on Mac.
.PHONY: all
all: install-tools markdownlint textlint markdown-link-check cspell

# Perform an analysis of language used which includes spell checking and linting.
.PHONY: language-analysis
language-analysis: textlint cspell
 
.PHONY: cspell
cspell:
	@if ! npm ls cspell; then npm ci --ignore-scripts; fi
	npx cspell . --no-progress

.PHONY: textlint
textlint:
	@if ! npm ls textlint; then npm ci --ignore-scripts; fi

	@if [ "$(format)" = "github" ]; then \
		npx textlint --format github .; \
	else \
		npx textlint .; \
	fi

.PHONY: textlint-correction
textlint-correction:
	@if ! npm ls textlint; then npm ci --ignore-scripts; fi
	npx textlint --fix .

.PHONY: check-spec-links
check-spec-links:
	@matches=$$(find specification -type f -name '*.md' -exec grep -niE \
		'\]\([[:space:]]*<?/specification(/|[)#>[:space:]]|$$)|^[[:space:]]*\[[^]]+\]:[[:space:]]*<?/specification(/|[#[:space:]>]|$$)|href=["'\'']/specification(/|[#"'\''])|https?://github\.com/open-telemetry/opentelemetry-specification/(blob|tree)/[^[:space:])>"'\'']+/specification(/|[)#>"'\''[:space:]]|$$)' \
		/dev/null {} + 2>&1 || true); \
	if [ -n "$$matches" ]; then \
		echo "Error: Use relative Markdown links instead of root-relative /specification/ or absolute GitHub specification/ links inside specification/:"; \
		printf '%s\n' "$$matches"; \
		exit 1; \
	fi

.PHONY: markdown-link-check
markdown-link-check: check-spec-links
	docker run --rm \
		--mount 'type=bind,source=$(PWD),target=/home/repo' \
		lycheeverse/lychee:sha-8222559@sha256:6f49010cc46543af3b765f19d5319c0cdd4e8415d7596e1b401d5b4cec29c799 \
		--config home/repo/.lychee.toml \
		--root-dir /home/repo \
		--include-fragments \
		-v \
		home/repo

    # check that all links to opentelemetry.io are canonical (no redirects)
    # see https://github.com/open-telemetry/opentelemetry-specification/pull/4554
	docker run --rm \
		--mount 'type=bind,source=$(PWD),target=/home/repo' \
		lycheeverse/lychee:sha-8222559@sha256:6f49010cc46543af3b765f19d5319c0cdd4e8415d7596e1b401d5b4cec29c799 \
		--config home/repo/.lychee.toml \
		--root-dir /home/repo \
		--max-redirects 0 \
		--include '^https://opentelemetry.io/.*' \
		--exclude '' \
		-v \
		home/repo

.PHONY: markdown-toc
markdown-toc:
	@if ! npm ls doctoc; then npm ci --ignore-scripts; fi
	npx --no -- doctoc . --update-only --mintocitems 1 --toc-pragma-style compact --notitle --entryprefix='-,*,+' || exit 1;

.PHONY: markdown-toc-check
markdown-toc-check:
	@if ! npm ls doctoc; then npm ci --ignore-scripts; fi
	npx --no -- doctoc . --update-only --mintocitems 1 --toc-pragma-style compact --notitle --entryprefix='-,*,+' --dryrun || exit 1;

.PHONY: markdownlint
markdownlint:
	@if ! npm ls markdownlint; then npm ci --ignore-scripts; fi
	@for f in $(ALL_DOCS); do \
		echo $$f; \
		npx --no -p markdownlint-cli markdownlint -c .markdownlint.yaml $$f \
			|| exit 1; \
	done

.PHONY: install-yamllint
install-yamllint: check-python
    # Using a venv is recommended
	$(PIP) install -U yamllint~=1.26.1

.PHONY: yamllint
yamllint:
	yamllint .

# Run all checks in order of speed / likely failure.
.PHONY: check
check: cspell textlint markdownlint markdown-link-check
	@echo "All checks complete"

# Attempt to fix issues / regenerate tables.
.PHONY: fix
fix: textlint-correction
	@echo "All autofixes complete"

# Generate spec compliance matrix from YAML source
.PHONY: compliance-matrix
compliance-matrix: check-python
	$(PIP) install -U PyYAML
	$(PYTHON) .github/scripts/compliance_matrix.py
	@echo "Compliance matrix generation complete"

.PHONY: install-tools
install-tools:
	npm ci --ignore-scripts
	@echo "All tools installed"
