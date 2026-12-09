#!/usr/bin/env bash
# Work through feature_list.json unattended, one feature per fresh Claude Code session.
# Follows the long-running harness pattern: each session reads claude-progress.txt and git log,
# builds one feature, verifies it, records progress and commits.
#
# Before you run this, answer the five questions in docs/USAGE.md ("Running Claude unattended"):
# done = feature_list.json all passing; checks = make check + Stop hook; scope = this branch;
# limits = --max-turns and MAX_SESSIONS; sign-off = you review the branch and open the PR.
#
# Usage: scripts/run_unattended.sh [max_sessions]   (run it on a feature branch or in a worktree)
set -euo pipefail
cd "$(dirname "$0")/.."

MAX_SESSIONS="${1:-5}"
MAX_TURNS="${MAX_TURNS:-60}"

branch="$(git branch --show-current)"
if [[ "$branch" == "main" || "$branch" == "master" ]]; then
  echo "Refusing to run on $branch. Create a branch or a worktree first (claude -w <name>)." >&2
  exit 1
fi

remaining() { python3 -c 'import json;print(sum(not f["passes"] for f in json.load(open("feature_list.json"))))'; }

for ((i = 1; i <= MAX_SESSIONS; i++)); do
  left="$(remaining)"
  if [[ "$left" == "0" ]]; then
    echo "All features pass."
    break
  fi
  echo "=== Session $i/$MAX_SESSIONS ($left features left) ==="
  claude -p "/next-feature" \
    --permission-mode dontAsk \
    --allowedTools "Read,Edit,Write,Glob,Grep,Bash(./init.sh),Bash(make *),Bash(python3 -m pytest *),Bash(taskapp *),Bash(git add *),Bash(git commit *),Bash(git log *),Bash(git diff *),Bash(git status)" \
    --max-turns "$MAX_TURNS" \
    --output-format json > ".claude-run-$i.json" || echo "Session $i ended with an error; see .claude-run-$i.json"
done

echo "Done. Review: git log --oneline, claude-progress.txt, then open a PR for human review."
