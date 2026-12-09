# One entry point for humans, Claude Code hooks, and CI.
PY ?= python3

.PHONY: install install-ai test lint format typecheck check review clean

install:            ## Install the app plus dev tools
	$(PY) -m pip install -e ".[dev]"

install-ai:         ## Also install the Anthropic SDK (for harness/review.py)
	$(PY) -m pip install -e ".[dev,ai]"

test:               ## Run the test suite
	$(PY) -m pytest

lint:               ## Lint without changing files
	ruff check .
	ruff format --check .

format:             ## Auto-fix lint issues and format
	ruff check --fix .
	ruff format .

typecheck:          ## Static type check
	mypy

check: lint typecheck test   ## Everything CI runs (the "quality gate")

review:             ## AI review of your local diff vs main (needs ANTHROPIC_API_KEY or `ant auth login`)
	$(PY) -m harness.review --base origin/main

clean:
	rm -rf .pytest_cache .ruff_cache .mypy_cache build dist *.egg-info src/*.egg-info .coverage
