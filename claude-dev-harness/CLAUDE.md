# Commands
- Install: `make install` (add the Anthropic SDK with `make install-ai`)
- All checks (what CI runs): `make check`
- One test file: `python3 -m pytest tests/test_store.py -q`; one test: add `-k <name>`
- Lint/format: `make lint` / `make format`. Typecheck: `make typecheck` (mypy strict on src/ and harness/)
- Fresh checkout or worktree to a working state: `./init.sh`

# Conventions
- src/taskapp is a sample app. models.py is pure (no I/O); all file access goes through store.py.
- New behaviour needs a test. Write the failing test first when fixing a bug.
- Claude model IDs are defined only in harness/models.py and .claude/agents/*.md.

# Workflow
- Non-trivial work: plan first, then build. Specs live in SPEC.md or specs/; ADRs in docs/adr/.
- Multi-session work uses feature_list.json + claude-progress.txt (see /next-feature). Only flip
  `passes`; never delete features or edit their steps.
- Before opening a PR, have the `reviewer` subagent check the diff against the spec.

# Gotchas
- The Stop hook runs ruff, mypy and pytest whenever the working tree has changes; set
  HARNESS_STOP_GATE=0 to turn it off for exploratory sessions.
- TASKAPP_DB overrides the default tasks.json path; tests must use the tmp_path fixtures.
