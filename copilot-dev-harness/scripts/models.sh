# Copilot model IDs used by the scripts and workflows. Source this file; don't execute it.
# IDs are Copilot runtime IDs as `copilot help config` lists them under `model`.
# Override per run with the environment variables, e.g. HARNESS_MODEL=claude-opus-5.5 make loop
# Also update: .github/copilot/settings.json (repo default) and `model:` in .github/agents/*.agent.md
HARNESS_MODEL="${HARNESS_MODEL:-claude-sonnet-5.5}"         # everyday coding, unattended loop
HARNESS_REVIEW_MODEL="${HARNESS_REVIEW_MODEL:-claude-opus-5.5}"  # reviews, planning, hard problems
HARNESS_FAST_MODEL="${HARNESS_FAST_MODEL:-claude-haiku-5.5}"     # cheap lookups and triage
