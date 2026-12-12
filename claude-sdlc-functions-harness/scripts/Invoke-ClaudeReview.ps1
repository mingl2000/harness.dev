#Requires -Version 7.4
<#
.SYNOPSIS
    Read-only headless Claude Code review of this branch against a base: the three REVIEW.md
    passes (reviewer, security-reviewer, conformance-reviewer agents).
.DESCRIPTION
    Writes the review to review.md (gitignored). Works locally (your Claude login) and in CI
    (ANTHROPIC_API_KEY). Only read tools and read-only git commands are allowed.
.EXAMPLE
    ./scripts/Invoke-ClaudeReview.ps1 -Base origin/main
#>
[CmdletBinding()]
param(
    [string] $Base = 'origin/main',
    [int] $MaxTurns = $(if ($env:MAX_TURNS) { [int] $env:MAX_TURNS } else { 30 }),
    [string] $SpecHint = $(if ($env:SPEC_HINT) { $env:SPEC_HINT } else { "the change's spec.md and plan.md under changes/ (id from the branch name)" })
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')
. ./scripts/Models.ps1

if (-not (Get-Command claude -ErrorAction SilentlyContinue)) {
    throw 'Install Claude Code: https://code.claude.com (winget install Anthropic.ClaudeCode, or npm install -g @anthropic-ai/claude-code)'
}

$prompt = "Review ``git diff $Base...HEAD`` following REVIEW.md: pass 1 with the reviewer agent, pass 2 with the security-reviewer agent (and infra-reviewer if infra/ changed), pass 3 with the conformance-reviewer agent against $SpecHint. Output only the merged findings as Markdown, Important first, at most five nits."
$claudeArgs = @(
    '-p', $prompt
    '--model', $HarnessReviewModel
    '--permission-mode', 'dontAsk'
    '--allowedTools', 'Read,Grep,Glob,Agent,Skill,PowerShell(./sdlc.ps1 drift *),PowerShell(./sdlc.ps1 status),Bash(git diff *),Bash(git log *),Bash(git show *),PowerShell(git diff *),PowerShell(git log *),PowerShell(git show *)'
    '--disallowedTools', 'Edit,Write,MultiEdit'
    '--max-turns', "$MaxTurns"
)
claude @claudeArgs | Set-Content -LiteralPath review.md -Encoding utf8NoBOM
if ($LASTEXITCODE -ne 0) { throw "claude exited with code $LASTEXITCODE" }
Write-Information "Review written to review.md ($((Get-Content review.md).Count) lines)." -InformationAction Continue
