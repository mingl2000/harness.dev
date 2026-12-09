# Commands
- Dev environment is Windows + PowerShell. Use `python` (not `python3`, which is often the
  Microsoft Store stub). The task runner is `make.ps1`; there is no `make`.
- Install: `.\make.ps1 install`. Fresh checkout or worktree to a working state: `.\init.ps1`
- All checks (what CI and the agentStop hook run): `.\make.ps1 check`
- One test file: `python -m pytest tests/test_store.py -q`; one test: add `-k <name>`
- Lint/format: `.\make.ps1 lint` / `.\make.ps1 format`. Typecheck: `.\make.ps1 typecheck` (mypy strict)

# Conventions
- src/taskapp is a sample app. models.py is pure (no I/O); all file access goes through store.py.
- New behaviour needs a test. When fixing a bug, write the failing test first.
- Copilot model IDs live only in scripts/models.ps1, .github/copilot/settings.json and the
  `model:` lines in .github/agents/*.agent.md.

# Workflow
- Non-trivial work: plan first (Plan agent or `/plan`), then build. Specs go in SPEC.md or
  specs/; architecture decisions in docs/adr/.
- Multi-session work uses feature_list.json + copilot-progress.txt (see the next-feature skill).
  Only flip `passes`; never delete features or edit their steps. Only the plan-features skill,
  run by a person, changes features.
- Before opening a PR, have the `reviewer` agent check the diff against the spec.
- Report evidence: the commands you ran and their output, not just "tests pass".

# Gotchas
- An agentStop hook runs `.\make.ps1 check` when the working tree has changes and sends failures back
  to you. Set `$env:HARNESS_STOP_GATE = '0'` to turn it off for exploratory sessions.
- TASKAPP_DB overrides the default tasks.json path; tests must use the tmp_path fixtures.
