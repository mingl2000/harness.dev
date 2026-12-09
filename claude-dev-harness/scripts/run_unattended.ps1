# Work through feature_list.json unattended, one feature per fresh Claude Code session.
# Follows the long-running harness pattern: each session reads claude-progress.txt and git log,
# builds one feature, verifies it, records progress and commits.
#
# Before you run this, answer the five questions in docs/USAGE.md ("Running Claude unattended"):
# done = feature_list.json all passing; checks = .\make.ps1 check + Stop hook; scope = this branch;
# limits = --max-turns and MaxSessions; sign-off = you review the branch and open the PR.
#
# Usage: .\scripts\run_unattended.ps1 [-MaxSessions 5] [-MaxTurns 60]
#        (run it on a feature branch or in a worktree)
param(
    [int]$MaxSessions = 5,
    [int]$MaxTurns = $(if ($env:MAX_TURNS) { [int]$env:MAX_TURNS } else { 60 })
)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

$branch = (git branch --show-current).Trim()
if ($branch -in @('main', 'master')) {
    Write-Error "Refusing to run on $branch. Create a branch or a worktree first (claude -w <name>)."
    exit 1
}

function Get-RemainingFeatures {
    $features = Get-Content -Raw -Encoding UTF8 'feature_list.json' | ConvertFrom-Json
    return @($features | Where-Object { -not $_.passes }).Count
}

$allowedTools = @(
    'Read', 'Edit', 'Write', 'Glob', 'Grep',
    'PowerShell(./init.ps1)', 'PowerShell(.\init.ps1)',
    'PowerShell(./make.ps1 *)', 'PowerShell(.\make.ps1 *)',
    'PowerShell(python -m pytest *)', 'PowerShell(taskapp *)',
    'PowerShell(git add *)', 'PowerShell(git commit *)', 'PowerShell(git log *)',
    'PowerShell(git diff *)', 'PowerShell(git status)',
    'Bash(python -m pytest *)', 'Bash(taskapp *)',
    'Bash(git add *)', 'Bash(git commit *)', 'Bash(git log *)', 'Bash(git diff *)', 'Bash(git status)'
) -join ','

for ($i = 1; $i -le $MaxSessions; $i++) {
    $left = Get-RemainingFeatures
    if ($left -eq 0) {
        Write-Host 'All features pass.'
        break
    }
    Write-Host "=== Session $i/$MaxSessions ($left features left) ==="
    claude -p '/next-feature' `
        --permission-mode dontAsk `
        --allowedTools $allowedTools `
        --max-turns $MaxTurns `
        --output-format json | Out-File -Encoding utf8 ".claude-run-$i.json"
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Session $i ended with an error; see .claude-run-$i.json"
    }
}

Write-Host 'Done. Review: git log --oneline, claude-progress.txt, then open a PR for human review.'
