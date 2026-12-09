# 0001. Adopt the GitHub Copilot dev harness

- Status: accepted
- Date: 2026-12-09

## Context
We want AI-assisted development that is fast but still verifiable and safe for a team, using
GitHub Copilot in VS Code day to day, the Copilot CLI for scripts, and Copilot on GitHub for
cloud tasks and pull request review.

## Decision
Keep all Copilot configuration under `.github/`, in the locations that VS Code's Copilot
harness, the Copilot CLI and Copilot cloud agent all read: `copilot-instructions.md`,
path-scoped `instructions/`, `agents/`, `skills/` and `hooks/`. Use skills instead of prompt
files. Use hooks only for the few rules with no exceptions (protected paths, secrets, format on
edit, an agentStop quality gate). CI runs the same `.\make.ps1 check`; Copilot code review runs on
every PR through a ruleset. Claude models (Sonnet 5.5 everyday, Opus 5.5 for planning and
review, Haiku 5.5 for lookups) are pinned where Copilot lets us choose. A human approves every
merge.

## Consequences
- "Done" means `.\make.ps1 check` passes, enforced by the agentStop hook and CI, not by a prompt.
- One set of files serves VS Code, the CLI and the cloud agent; VS Code-only fields (handoffs)
  are ignored elsewhere.
- Model IDs live in scripts/models.ps1, .github/copilot/settings.json and agent files.

## Alternatives considered
- Prompt files (`.github/prompts`): not loaded by the Copilot harness or the CLI; replaced by skills.
- Prompt-only conventions: cheaper to set up but not enforceable.
