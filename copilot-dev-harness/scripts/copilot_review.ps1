# Read-only Copilot CLI review of this branch against a base, using the `reviewer` agent.
# Writes the review to review.md (gitignored). Works locally and in CI (pwsh on any OS).
#
# Usage: .\scripts\copilot_review.ps1 [base-ref]   (default: origin/main)
# Auth: your `copilot login`, or COPILOT_GITHUB_TOKEN / GITHUB_TOKEN (see docs/USAGE.md).
param(
    [Parameter(Position = 0)]
    [string]$Base = 'origin/main'
)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
. (Join-Path $PSScriptRoot 'models.ps1')

$MaxCredits = if ($env:MAX_CREDITS) { $env:MAX_CREDITS } else { '60' }
$SpecHint = if ($env:SPEC_HINT) { $env:SPEC_HINT } else { 'SPEC.md or feature_list.json if relevant' }

if (-not (Get-Command copilot -ErrorAction SilentlyContinue)) {
    Write-Error 'Install the Copilot CLI: npm install -g @github/copilot'
    exit 1
}

$prompt = "Review the changes in ``git diff $Base...HEAD`` against $SpecHint. " +
    'Follow your reviewer instructions and output only the findings as Markdown.'

copilot -p $prompt `
    --agent reviewer `
    --model $HARNESS_REVIEW_MODEL `
    --no-ask-user `
    --silent `
    --trust-folder `
    --allow-tool='read' `
    --allow-tool='shell(git diff)' `
    --allow-tool='shell(git log)' `
    --allow-tool='shell(git show)' `
    --allow-tool='shell(git status)' `
    --deny-tool='write' `
    --deny-tool='shell(git push)' `
    --max-ai-credits $MaxCredits | Out-File -Encoding utf8 review.md
if ($LASTEXITCODE -ne 0) { throw "copilot exited with $LASTEXITCODE" }

$lines = (Get-Content review.md | Measure-Object -Line).Lines
Write-Host "Review written to review.md ($lines lines)."
