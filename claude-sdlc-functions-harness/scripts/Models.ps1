# Claude model IDs used by the scripts and workflows. Dot-source this file: . ./scripts/Models.ps1
# Override per run with environment variables, e.g. $env:HARNESS_MODEL = 'claude-opus-5-5'
# Also update: the `model:` lines in .claude/agents/*.md and --model in .github/workflows/claude*.yml
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Dot-sourced by other scripts')]
param()
$HarnessModel = if ($env:HARNESS_MODEL) { $env:HARNESS_MODEL } else { 'claude-sonnet-5-5' }               # everyday coding, unattended loop
$HarnessReviewModel = if ($env:HARNESS_REVIEW_MODEL) { $env:HARNESS_REVIEW_MODEL } else { 'claude-opus-5-5' } # reviews, planning, hard problems
$HarnessFastModel = if ($env:HARNESS_FAST_MODEL) { $env:HARNESS_FAST_MODEL } else { 'claude-haiku-5-5' }     # cheap lookups and triage
