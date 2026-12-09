# Copilot model IDs used by the scripts and workflows. Dot-source this file; don't execute it:
#   . "$PSScriptRoot\models.ps1"
# IDs are Copilot runtime IDs as `copilot help config` lists them under `model`.
# Override per run with environment variables, e.g.
#   $env:HARNESS_MODEL = 'claude-opus-5.5'; .\make.ps1 loop
# Also update: .github/copilot/settings.json (repo default) and `model:` in .github/agents/*.agent.md
$HARNESS_MODEL = if ($env:HARNESS_MODEL) { $env:HARNESS_MODEL } else { 'claude-sonnet-5.5' }                      # everyday coding, unattended loop
$HARNESS_REVIEW_MODEL = if ($env:HARNESS_REVIEW_MODEL) { $env:HARNESS_REVIEW_MODEL } else { 'claude-opus-5.5' }   # reviews, planning, hard problems
$HARNESS_FAST_MODEL = if ($env:HARNESS_FAST_MODEL) { $env:HARNESS_FAST_MODEL } else { 'claude-haiku-5.5' }        # cheap lookups and triage
