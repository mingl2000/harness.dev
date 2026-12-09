#!/usr/bin/env bash
# Work through feature_list.json unattended, one feature per fresh Copilot CLI session.
# Each session follows the next-feature skill: read copilot-progress.txt and git log, build one
# feature, verify it, record progress and commit. The agentStop hook runs make check.
#
# Before you run this, answer the five questions in docs/USAGE.md ("Running Copilot unattended"):
# done = feature_list.json all passing; checks = make check + agentStop hook; scope = this
# branch, explicit --allow-tool list, no push; limits = --max-ai-credits per session and
# MAX_SESSIONS; sign-off = you review the branch and open the PR.
#
# Usage: scripts/run_unattended.sh [max_sessions]   (on a feature branch or in a worktree)
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/models.sh

MAX_SESSIONS="${1:-5}"
MAX_CREDITS="${MAX_CREDITS:-150}"   # soft cap per session (minimum 30)

command -v copilot >/dev/null || { echo "Install the Copilot CLI: npm install -g @github/copilot" >&2; exit 1; }
branch="$(git branch --show-current)"
if [[ "$branch" == "main" || "$branch" == "master" ]]; then
  echo "Refusing to run on $branch. Create a branch or a worktree first." >&2
  exit 1
fi

remaining() { python3 -c 'import json;print(sum(not f["passes"] for f in json.load(open("feature_list.json"))))'; }
mkdir -p .copilot-run

for ((i = 1; i <= MAX_SESSIONS; i++)); do
  left="$(remaining)"
  if [[ "$left" == "0" ]]; then
    echo "All features pass."
    break
  fi
  echo "=== Session $i/$MAX_SESSIONS ($left features left, model $HARNESS_MODEL) ==="
  copilot -p "Use the next-feature skill (.github/skills/next-feature/SKILL.md): implement the next unfinished feature in feature_list.json, following every step of the skill. Stop after one feature." \
    --model "$HARNESS_MODEL" \
    --no-ask-user \
    --trust-folder \
    --allow-tool='read' \
    --allow-tool='write' \
    --allow-tool='shell(./init.sh)' \
    --allow-tool='shell(make:*)' \
    --allow-tool='shell(python3:*)' \
    --allow-tool='shell(taskapp:*)' \
    --allow-tool='shell(git add)' \
    --allow-tool='shell(git commit)' \
    --allow-tool='shell(git log)' \
    --allow-tool='shell(git diff)' \
    --allow-tool='shell(git status)' \
    --deny-tool='shell(git push)' \
    --deny-tool='shell(rm)' \
    --deny-tool='write(.env)' \
    --max-ai-credits "$MAX_CREDITS" \
    --share ".copilot-run/session-$i.md" \
    --usage-output-file ".copilot-run/usage-$i.json" \
    || echo "Session $i ended with an error; see .copilot-run/session-$i.md"
done

echo "Done. Review: git log --oneline, copilot-progress.txt, .copilot-run/, then open a PR."
