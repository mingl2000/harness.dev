# One entry point for humans, Copilot hooks, Copilot cloud agent, and CI.
PY ?= python3

.PHONY: install test lint format typecheck check review loop clean

install:            ## Install the app plus dev tools
	$(PY) -m pip install -e ".[dev]"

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

review:             ## Copilot CLI review of your branch vs main, read-only, written to review.md
	scripts/copilot_review.sh origin/main

loop:               ## Work through feature_list.json with the Copilot CLI (on a branch)
	scripts/run_unattended.sh 5

clean:
	rm -rf .pytest_cache .ruff_cache .mypy_cache build dist *.egg-info src/*.egg-info .coverage
