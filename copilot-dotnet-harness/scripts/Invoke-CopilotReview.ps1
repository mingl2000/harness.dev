#Requires -Version 7.4
<#
.SYNOPSIS
    Read-only Copilot CLI review of this branch against a base, using the `reviewer` agent.
.DESCRIPTION
    Writes the review to review.md (gitignored). Works locally and in CI.
    Auth: your `copilot login`, or COPILOT_GITHUB_TOKEN / GITHUB_TOKEN (see docs/USAGE.md).
.EXAMPLE
    ./scripts/Invoke-CopilotReview.ps1 -Base origin/main
#>
[CmdletBinding()]
param(
    [string] $Base = 'origin/main',
    [int] $MaxCredits = $(if ($env:MAX_CREDITS) { [int] $env:MAX_CREDITS } else { 60 }),
    [string] $SpecHint = $(if ($env:SPEC_HINT) { $env:SPEC_HINT } else { 'SPEC.md or feature_list.json if relevant' })
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')
. ./scripts/Models.ps1

if (-not (Get-Command copilot -ErrorAction SilentlyContinue)) {
    throw 'Install the Copilot CLI: npm install -g @github/copilot'
}

$prompt = "Review the changes in ``git diff $Base...HEAD`` against $SpecHint. Follow your reviewer instructions and output only the findings as Markdown."
$copilotArgs = @(
    '-p', $prompt
    '--agent', 'reviewer'
    '--model', $HarnessReviewModel
    '--no-ask-user'
    '--silent'
    '--trust-folder'
    '--allow-tool=read'
    '--allow-tool=shell(git diff)'
    '--allow-tool=shell(git log)'
    '--allow-tool=shell(git show)'
    '--allow-tool=shell(git status)'
    '--deny-tool=write'
    '--deny-tool=shell(git push)'
    '--max-ai-credits', "$MaxCredits"
)
copilot @copilotArgs | Set-Content -LiteralPath review.md -Encoding utf8NoBOM
if ($LASTEXITCODE -ne 0) { throw "copilot exited with code $LASTEXITCODE" }
Write-Information "Review written to review.md ($((Get-Content review.md).Count) lines)." -InformationAction Continue
