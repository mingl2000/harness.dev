# 0001. Adopt the Claude Code dev harness

- Status: accepted
- Date: 2026-12-09

## Context
We want AI-assisted development that is fast but still verifiable and safe for a team.

## Decision
Use Claude Code with a committed `.claude/` configuration: a short CLAUDE.md, path-scoped
rules, skills for team procedures, read-only reviewer subagents, and hooks for the few rules
that have no exceptions (protected paths, auto-format, a Stop-hook quality gate). CI runs the
same `.\make.ps1 check` plus a Claude review on every PR. A human approves every merge.

## Consequences
- "Done" means `.\make.ps1 check` passes, enforced by the Stop hook and CI, not by a prompt.
- The enforced set (hooks, deny rules) must stay small; preferences go in CLAUDE.md.
- Model IDs live in harness/models.py and the agent files; upgrading models is a small PR.

## Alternatives considered
- Prompt-only conventions: cheaper to set up but not enforceable.
- Heavy hook sets for every preference: brittle, noisy, and hard to maintain.
