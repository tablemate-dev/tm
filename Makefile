# Build, test and run everything from the repository root. Run `make help`.
SHELL := /bin/bash

PY ?= .venv/bin/python
VSCODE := tools/vscode-tablemate
VSIX_VERSION := $(shell node -p 'require("./$(VSCODE)/package.json").version' 2>/dev/null)
NPM_DIRS := web web/vendor-src $(VSCODE)

.PHONY: all help deps tools vendor site vsix playground serve-site test test-prolog test-python test-js clean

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

vendor: ## Rebuild the editor's CodeMirror bundle (web/static/vendor/codemirror.js)
	cd web/vendor-src && { [ -d node_modules ] || npm install; } && npm run build

site: ## Build the static playground (web/dist), with SWI-Prolog in the browser
	{ [ -d web/node_modules ] || npm install --prefix web; } && $(PY) -m web.build

vsix: ## Package the VS Code extension as tools/vscode-tablemate/tablemate-<version>.vsix (install it manually)
	rm -f $(VSCODE)/tablemate-*.vsix
	cp LICENSE $(VSCODE)/LICENSE
	cd $(VSCODE) && { [ -d node_modules ] || npm install; } && \
	    npx vsce package -o tablemate-$(VSIX_VERSION).vsix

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

test-python: $(PY) ## The judge's and the server's tests
	$(PY) -m unittest bench.test_judge web.test_server

test-js: ## The playground's and the VS Code extension's Node tests
	node --test web/test_web.mjs $(VSCODE)/extension.test.js

clean: ## Remove the static site and the packaged VSIX
	rm -rf web/dist
	rm -f $(VSCODE)/tablemate-*.vsix
