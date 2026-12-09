# Claude Dev Harness: project template

A starter repository for teams building software with **Claude Code** and the **Claude API**.
Clone it, swap the sample app for your own code, and you get a working AI-assisted workflow on
day one: a short `CLAUDE.md`, team settings, reviewer subagents, skills for repeatable
procedures, hooks that enforce the few non-negotiable rules, CI that runs the same checks, and
a Claude review on every pull request.

The layout follows Anthropic's **published** Claude Code guidance and engineering posts (listed in
[docs/USAGE.md#sources](docs/USAGE.md#sources)). It is not a copy of any internal Anthropic setup.

## What's inside

| Path | What it does |
| --- | --- |
| `CLAUDE.md` | Short project memory: commands, conventions, gotchas. Loaded every session. |
| `.claude/settings.json` | Team permissions (allow / ask / deny) and hooks. Committed. |
| `.claude/hooks/` | `protect_paths.py` (block edits to protected files), `format_on_edit.py` (ruff after every edit), `quality_gate.py` (Stop hook: lint + types + tests must pass), `session_context.ps1` (repo state at start). |
| `.claude/agents/` | `reviewer` (read-only, checks diff against spec), `security-reviewer` (Opus), `codebase-scout` (Haiku, cheap lookups). |
| `.claude/skills/` | `/spec`, `/plan-features`, `/next-feature`, `/release`, `/write-adr`. |
| `.claude/rules/` | Rules that load only for matching paths (tests, harness scripts). |
| `feature_list.json`, `claude-progress.txt`, `init.ps1` | Long-running, multi-session harness (one feature per session). |
| `scripts/run_unattended.ps1` | Runs `/next-feature` headlessly, session after session, on a branch. |
| `harness/` | `models.py` (model IDs in one place) and `review.py` (Claude API diff review). |
| `.github/workflows/` | `ci.yml` (`make.ps1 check` on Windows), `claude.yml` (@claude mentions), `claude-code-review.yml` (PR review), `sdk-review.yml` (optional API-based review). |
| `src/taskapp/`, `tests/` | A tiny sample app (task tracker CLI) with tests, to show the loop working. Replace it. |

## Models

| Model | ID | Used for |
| --- | --- | --- |
| Claude Opus 5.5 | `claude-opus-5-5` | Claude Code default, CI review, security reviewer, hard problems |
| Claude Sonnet 5.5 | `claude-sonnet-5-5` | Cheaper everyday coding (`/model sonnet`) |
| Claude Haiku 5.5 | `claude-haiku-5-5` | Simple subagents (codebase-scout), triage |

Change them in `harness/models.py`, the `model:` line of each agent file, and `claude_args` in the workflows.

## Quick start

This template targets **Windows + PowerShell** (7+ recommended; Windows PowerShell 5.1 works).
`make.ps1` replaces a Makefile, and `init.ps1` / `scripts/run_unattended.ps1` replace shell scripts.

```powershell
# 0. Once per machine, if local scripts are blocked
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned

# 1. Make it yours
git clone <this-template> my-project; cd my-project
Remove-Item -Recurse -Force .git; git init; git add -A; git commit -m "Start from Claude dev harness"

# 2. Install and check everything works (optionally in a venv: python -m venv .venv; .venv\Scripts\Activate.ps1)
.\make.ps1 install    # app + pytest, ruff, mypy
.\make.ps1 check      # lint + typecheck + tests (what CI and the Stop hook run)

# 3. Start Claude Code in the repo (accept the trust prompt so team settings apply)
claude
```

Then try the loop on the sample app:

```text
> /next-feature
```

Claude reads `claude-progress.txt`, picks F-001 from `feature_list.json`, writes a failing test,
implements it, verifies it from the CLI, runs `.\make.ps1 check` (the Stop hook won't let it finish
otherwise), flips `passes`, logs progress and commits.

For GitHub: run `/install-github-app` inside Claude Code (or see
[docs/USAGE.md#5-ci-and-pull-requests](docs/USAGE.md#5-ci-and-pull-requests)) and add the
`ANTHROPIC_API_KEY` secret.

**Read [docs/USAGE.md](docs/USAGE.md)** for the full guide: daily workflow, each component,
running Claude unattended, adapting the template to another language, and sources.
