# Copilot Dev Harness: project template

A starter repository for building software with **GitHub Copilot**, mainly in **VS Code**, with
the **Copilot CLI** for scripts and **Copilot on GitHub** for cloud tasks and PR review.
Clone it, swap the sample app for your own code, and you get a working AI-assisted workflow on
day one: short repository instructions, path-scoped rules, custom agents, skills for repeatable
procedures, hooks that enforce the few non-negotiable rules, CI that runs the same checks, and
Copilot code review on every pull request.

Everything lives under `.github/`, in the locations VS Code's Copilot harness, the Copilot CLI
and Copilot cloud agent share. The layout follows GitHub's and Microsoft's **published** Copilot
documentation (listed in [docs/USAGE.md#sources](docs/USAGE.md#sources)).

## What's inside

| Path | What it does |
| --- | --- |
| `.github/copilot-instructions.md` | Short repository instructions: commands, conventions, gotchas. Used by every Copilot surface. |
| `.github/instructions/*.instructions.md` | Rules that apply only to matching paths (`applyTo`), plus review-only guidance for Copilot code review (`excludeAgent`). |
| `.github/agents/*.agent.md` | `planner` (Opus, hands off to build), `reviewer` and `security-reviewer` (Opus, no edit tool), `codebase-scout` (Haiku, lookups). |
| `.github/skills/*/SKILL.md` | `/spec`, `/plan-features`, `/next-feature`, `/release`, `/write-adr`. |
| `.github/hooks/harness.json` + `scripts/` | `protect_paths` (deny edits to protected files and any `.env` access), `format_on_edit` (ruff after edits), `quality_gate` (agentStop: `.\make.ps1 check` must pass), `session_context` (repo state at start). |
| `.github/copilot/settings.json` | Repo default model for the Copilot CLI (`claude-sonnet-5.5`). |
| `.mcp.json` | Workspace MCP servers (read by VS Code's Copilot harness and the CLI). Empty to start. |
| `feature_list.json`, `copilot-progress.txt`, `init.ps1` | Long-running, multi-session harness (one feature per session). |
| `scripts/` | `models.ps1` (model IDs), `copilot_review.ps1` (CLI review), `run_unattended.ps1` (CLI feature loop). |
| `.github/workflows/` | `ci.yml` (`make.ps1 check` on Windows), `copilot-setup-steps.yml` (cloud agent environment), `copilot-cli-review.yml` (optional scripted review). |
| `.github/ISSUE_TEMPLATE/copilot-task.yml` | A well-scoped issue form you can assign to Copilot cloud agent. |
| `src/taskapp/`, `tests/` | A tiny sample app (task tracker CLI) with tests, to show the loop working. Replace it. |

## Models

Copilot lets you pick the model in VS Code, the CLI and custom agents. This template assumes Claude:

| Copilot model | Runtime ID | Used for |
| --- | --- | --- |
| Claude Sonnet 5.5 | `claude-sonnet-5.5` | Everyday coding, repo default, unattended loop |
| Claude Opus 5.5 | `claude-opus-5.5` | Planner, reviewer, security reviewer, hard problems |
| Claude Haiku 5.5 | `claude-haiku-5.5` | codebase-scout lookups |

Change them in `scripts/models.ps1`, `.github/copilot/settings.json` and the `model:` line of each agent.

## Quick start

This template targets **Windows + PowerShell**: `make.ps1` replaces a Makefile, and `init.ps1`
and `scripts/*.ps1` replace shell scripts (they also run under `pwsh` on Linux, which the cloud
agent setup and CI review workflows use).

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned   # once per machine, if scripts are blocked
git clone <this-template> my-project; cd my-project
Remove-Item -Recurse -Force .git; git init; git add -A; git commit -m "Start from Copilot dev harness"
.\make.ps1 install    # app + pytest, ruff, mypy
.\make.ps1 check      # lint + typecheck + tests (what CI and the agentStop hook run)
code .                # trust the workspace so repo hooks and MCP servers load
```

In VS Code, open Chat, start a new **Copilot** session, pick **Claude Sonnet 5.5**, and type:

```text
/next-feature
```

Copilot reads `copilot-progress.txt`, picks F-001 from `feature_list.json`, writes a failing
test, implements it, verifies it from the CLI, runs `.\make.ps1 check` (the agentStop hook sends
failures back), flips `passes`, logs progress and commits.

On GitHub: add a ruleset that turns on **Automatically request Copilot code review**, and
require the `CI` check. See [docs/USAGE.md#5-ci-and-pull-requests](docs/USAGE.md#5-ci-and-pull-requests).

**Read [docs/USAGE.md](docs/USAGE.md)** for the full guide.
