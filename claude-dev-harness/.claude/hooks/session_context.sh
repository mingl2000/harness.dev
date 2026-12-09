#!/usr/bin/env bash
# SessionStart hook: anything printed to stdout is added to Claude's context.
# Gives Claude a quick picture of the repo state without spending tool calls.
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
echo "## Repo state at session start"
echo "Branch: $(git branch --show-current 2>/dev/null || echo 'not a git repo')"
echo "Uncommitted changes:"
git status --short 2>/dev/null | head -20
echo "Recent commits:"
git log --oneline -5 2>/dev/null
exit 0
