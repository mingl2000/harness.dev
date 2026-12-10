#Requires -Version 7.4
<#
.SYNOPSIS
    Work through feature_list.json unattended, one feature per fresh headless Claude Code session.
.DESCRIPTION
    Each session runs /next-feature: read claude-progress.txt and git log, build one feature,
    verify it, record progress and commit. The Stop hook runs ./build.ps1 check.

    Before you run this, answer the five questions in docs/USAGE.md ("Running Claude unattended"):
    done = feature_list.json all passing; checks = ./build.ps1 check + Stop hook; scope = this
    branch, explicit --allowedTools list, no push, no Azure writes; limits = --max-turns per
    session and -MaxSessions; sign-off = you review the branch and open the PR.
    Azure: the sessions may read with your Az PowerShell sign-in (if it is still valid) but the
    allow list has no deploy command, and the Guard-Azure hook denies writes it can't ask about.
.EXAMPLE
    ./scripts/Start-UnattendedRun.ps1 -MaxSessions 3     # on a feature branch or in a worktree
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 50)]
    [int] $MaxSessions = 5,
    [ValidateRange(5, 500)]
    [int] $MaxTurns = $(if ($env:MAX_TURNS) { [int] $env:MAX_TURNS } else { 80 })
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')
. ./scripts/Models.ps1

if (-not (Get-Command claude -ErrorAction SilentlyContinue)) {
    throw 'Install Claude Code first: https://code.claude.com'
}
$branch = git branch --show-current
if ($branch -in 'main', 'master') {
    throw "Refusing to run on $branch. Create a branch or a worktree first (claude -w <name>)."
}

function Get-RemainingFeatureCount {
    @(Get-Content -LiteralPath feature_list.json -Raw | ConvertFrom-Json | Where-Object { -not $_.passes }).Count
}

$allowed = @(
    'Read', 'Edit', 'Write', 'Glob', 'Grep', 'Skill'
    'PowerShell(./init.ps1)', 'PowerShell(./build.ps1 *)'
    'PowerShell(dotnet build *)', 'PowerShell(dotnet test *)', 'PowerShell(dotnet format *)'
    'PowerShell(dotnet run *)', 'PowerShell(dotnet restore *)', 'PowerShell(Invoke-Pester *)'
    'PowerShell(bicep build *)', 'PowerShell(bicep lint *)'
    'PowerShell(git add *)', 'PowerShell(git commit *)', 'PowerShell(git log *)'
    'PowerShell(git diff *)', 'PowerShell(git status)'
) -join ','

New-Item -ItemType Directory -Path .claude-run -Force | Out-Null
for ($i = 1; $i -le $MaxSessions; $i++) {
    $left = Get-RemainingFeatureCount
    if ($left -eq 0) {
        Write-Information 'All features pass.' -InformationAction Continue
        break
    }
    Write-Information "=== Session $i/$MaxSessions ($left features left, model $HarnessModel) ===" -InformationAction Continue
    $claudeArgs = @(
        '-p', '/next-feature'
        '--model', $HarnessModel
        '--permission-mode', 'dontAsk'
        '--allowedTools', $allowed
        '--max-turns', "$MaxTurns"
        '--output-format', 'json'
    )
    claude @claudeArgs | Set-Content -LiteralPath ".claude-run/session-$i.json" -Encoding utf8NoBOM
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Session $i ended with an error; see .claude-run/session-$i.json"
    }
}
Write-Information 'Done. Review: git log --oneline, claude-progress.txt, .claude-run/, then open a PR.' -InformationAction Continue
