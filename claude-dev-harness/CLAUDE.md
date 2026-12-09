# Commands
- Dev environment is Windows + PowerShell. Use `python` (not `python3`, which is often the
  Microsoft Store stub). Task runner is `make.ps1` (there is no `make`).
- Install: `.\make.ps1 install` (add the Anthropic SDK with `.\make.ps1 install-ai`)
- All checks (what CI runs): `.\make.ps1 check`
- One test file: `python -m pytest tests/test_store.py -q`; one test: add `-k <name>`
- Lint/format: `.\make.ps1 lint` / `.\make.ps1 format`. Typecheck: `.\make.ps1 typecheck` (mypy strict on src/ and harness/)
- Fresh checkout or worktree to a working state: `.\init.ps1`

# Conventions
- src/taskapp is a sample app. models.py is pure (no I/O); all file access goes through store.py.
- New behaviour needs a test. Write the failing test first when fixing a bug.
- Claude model IDs are defined only in harness/models.py and .claude/agents/*.md.

# Workflow
- Non-trivial work: plan first, then build. Specs live in SPEC.md or specs/; ADRs in docs/adr/.
- Multi-session work uses feature_list.json + claude-progress.txt (see /next-feature). Only flip
  `passes`; never delete features or edit their steps. Only /plan-features, run by a person,
  changes features.
- Before opening a PR, have the `reviewer` subagent check the diff against the spec.

# Gotchas
- The Stop hook runs ruff, mypy and pytest whenever the working tree has changes; set
  `$env:HARNESS_STOP_GATE = '0'` to turn it off for exploratory sessions.
- TASKAPP_DB overrides the default tasks.json path; tests must use the tmp_path fixtures.
