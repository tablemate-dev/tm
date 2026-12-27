# Build, test and run everything from the repository root. Run `make help`.
SHELL := /bin/bash

PY ?= .venv/bin/python
VSCODE := tools/vscode-tablemate
# VERSION (NUMBER DATE) is the single source of truth; `make release VERSION=x.y.z` sets it
VERSION_NUMBER := $(word 1,$(file < VERSION))
NPM_DIRS := web web/vendor-src $(VSCODE)

.PHONY: all help deps tools generate check vendor site vsix playground serve-site test test-prolog test-python test-js clean release

all: ## Install missing dependencies and build the editor bundle, the static site and the VS Code extension
	$(MAKE) deps
	$(MAKE) vendor site vsix

help: ## List the targets
	@grep -hE '^[a-zA-Z_-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  make %-12s %s\n", $$1, $$2}'

deps: tools ## Check and install the Python and npm dependencies if needed
	$(MAKE) $(PY)
	@if uv pip install --check --offline --python $(PY) -r pyproject.toml >/dev/null 2>&1; then \
	    echo "Python dependencies already installed"; \
	else \
	    echo "Installing Python dependencies"; \
	    uv pip install --python $(PY) -r pyproject.toml || exit $$?; \
	fi
	@for dir in $(NPM_DIRS); do \
	    if npm ls --all --silent --prefix "$$dir" >/dev/null 2>&1; then \
	        echo "$$dir dependencies already installed"; \
	    else \
	        echo "Installing $$dir dependencies"; \
	        npm install --prefix "$$dir" || exit $$?; \
	    fi; \
	done

tools:
	@missing=; for tool in swipl python3 node npm uv; do \
	    command -v $$tool >/dev/null 2>&1 || missing="$$missing $$tool"; done; \
	    [ -z "$$missing" ] || { \
	        echo "Missing system tools:$$missing. Install them using your system package manager." >&2; \
	        echo "SWI-Prolog: https://www.swi-prolog.org/download/  Node.js: https://nodejs.org/  uv: https://docs.astral.sh/uv/getting-started/installation/" >&2; \
	        exit 1; \
	    }

$(PY):
	uv venv .venv

generate: ## Copy the version in VERSION into the VS Code extension's package files
	python3 tools/sync_version.py

check: ## Verify that the package versions match VERSION
	python3 tools/sync_version.py --check

vendor: ## Rebuild the editor's CodeMirror bundle (web/static/vendor/codemirror.js)
	cd web/vendor-src && { [ -d node_modules ] || npm install; } && npm run build

site: ## Build the static playground (web/dist), with SWI-Prolog in the browser
	{ [ -d web/node_modules ] || npm install --prefix web; } && $(PY) -m web.build

vsix: generate ## Package the VS Code extension as tools/vscode-tablemate/tablemate-<VERSION>.vsix (install it manually)
	rm -f $(VSCODE)/tablemate-*.vsix
	cp LICENSE $(VSCODE)/LICENSE
	cd $(VSCODE) && { [ -d node_modules ] || npm install; } && \
	    npx vsce package -o tablemate-$(VERSION_NUMBER).vsix

# PORT=n picks another port; OPEN=0 does not open a browser
PORT ?=
OPEN ?= 1

playground: $(PY) ## Run the playground's server (with the assistant, when Ollama runs) and open it (PORT=n, OPEN=0)
	$(PY) -m web.server $(if $(PORT),--port $(PORT)) $(if $(filter 0,$(OPEN)),,--open)

serve-site: $(PY) ## Build the static playground and serve it, as it would be online, and open it (PORT=n, OPEN=0)
	{ [ -d web/node_modules ] || npm install --prefix web; } && \
	    $(PY) -m web.build --serve $(if $(PORT),--port $(PORT)) $(if $(filter 0,$(OPEN)),--no-open)

test: ## Run every test suite
	$(MAKE) test-prolog test-python test-js

test-prolog: ## The library's and the translator's tests (SWI-Prolog)
	swipl -g run_tests -t halt tests/tablemate_tests.pl

test-python: $(PY) ## The judge's, the grammar's, the server's and the release script's tests
	$(PY) -m unittest bench.test_judge bench.test_grammar bench.test_comparison web.test_server tests.test_release

test-js: ## The playground's, the MiniZinc command line's and the VS Code extension's Node tests
	node --test web/test_web.mjs tests/test_answer_minizinc.mjs $(VSCODE)/extension.test.js

clean: ## Remove the static site and the packaged VSIX
	rm -rf web/dist
	rm -f $(VSCODE)/tablemate-*.vsix

# VERSION=x.y.z is required; the rest is optional
release: ## Release: make release VERSION=x.y.z [SUMMARY="..."] [DATE=] [SKIP_TESTS=1] [ALLOW_DIRTY=1]
	@[ -n "$(VERSION)" ] || { echo 'usage: make release VERSION=x.y.z [SUMMARY="title"]' >&2; exit 1; }
	python3 tools/release.py "$(VERSION)" $(if $(SUMMARY),--summary "$(SUMMARY)") \
	    $(if $(DATE),--date "$(DATE)") $(if $(SKIP_TESTS),--skip-tests) $(if $(ALLOW_DIRTY),--allow-dirty)
