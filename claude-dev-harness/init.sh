#!/usr/bin/env bash
# Bring a fresh checkout (or a new worktree) to a runnable, tested state.
# Every /next-feature session runs this first; keep it fast and idempotent.
set -euo pipefail
cd "$(dirname "$0")"

python3 -m pip install --quiet -e ".[dev]"

# Smoke check: the app runs end to end against a throwaway database.
tmp_db="$(mktemp -d)/tasks.json"
taskapp --db "$tmp_db" add "smoke test" -p high >/dev/null
taskapp --db "$tmp_db" list | grep -q "smoke test"

python3 -m pytest -q --no-header
echo "init.sh: environment ready"
