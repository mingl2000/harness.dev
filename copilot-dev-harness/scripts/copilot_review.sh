#!/usr/bin/env bash
# Read-only Copilot CLI review of this branch against a base, using the `reviewer` agent.
# Writes the review to review.md (gitignored). Works locally and in CI.
#
# Usage: scripts/copilot_review.sh [base-ref]   (default: origin/main)
# Auth: your `copilot login`, or COPILOT_GITHUB_TOKEN / GITHUB_TOKEN (see docs/USAGE.md).
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/models.sh

BASE="${1:-origin/main}"
MAX_CREDITS="${MAX_CREDITS:-60}"
SPEC_HINT="${SPEC_HINT:-SPEC.md or feature_list.json if relevant}"

command -v copilot >/dev/null || { echo "Install the Copilot CLI: npm install -g @github/copilot" >&2; exit 1; }

copilot -p "Review the changes in \`git diff ${BASE}...HEAD\` against ${SPEC_HINT}. Follow your reviewer instructions and output only the findings as Markdown." \
  --agent reviewer \
  --model "$HARNESS_REVIEW_MODEL" \
  --no-ask-user \
  --silent \
  --trust-folder \
  --allow-tool='read' \
  --allow-tool='shell(git diff)' \
  --allow-tool='shell(git log)' \
  --allow-tool='shell(git show)' \
  --allow-tool='shell(git status)' \
  --deny-tool='write' \
  --deny-tool='shell(git push)' \
  --max-ai-credits "$MAX_CREDITS" > review.md

echo "Review written to review.md ($(wc -l < review.md) lines)."
