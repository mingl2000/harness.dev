# Work through feature_list.json unattended, one feature per fresh Copilot CLI session.
# Each session follows the next-feature skill: read copilot-progress.txt and git log, build one
# feature, verify it, record progress and commit. The agentStop hook runs the same checks as
# .\make.ps1 check.
#
# Before you run this, answer the five questions in docs/USAGE.md ("Running Copilot unattended"):
# done = feature_list.json all passing; checks = .\make.ps1 check + agentStop hook; scope = this
# branch, explicit --allow-tool list, no push; limits = --max-ai-credits per session and
# -MaxSessions; sign-off = you review the branch and open the PR.
#
# Usage: .\scripts\run_unattended.ps1 [-MaxSessions 5]   (on a feature branch or in a worktree)
param(
    [int]$MaxSessions = 5
)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
. (Join-Path $PSScriptRoot 'models.ps1')

$MaxCredits = if ($env:MAX_CREDITS) { $env:MAX_CREDITS } else { '150' }   # soft cap per session (minimum 30)

if (-not (Get-Command copilot -ErrorAction SilentlyContinue)) {
    Write-Error 'Install the Copilot CLI: npm install -g @github/copilot'
    exit 1
}
$branch = (git branch --show-current).Trim()
if ($branch -in @('main', 'master')) {
    Write-Error "Refusing to run on $branch. Create a branch or a worktree first."
    exit 1
}

function Get-RemainingFeatures {
    $features = Get-Content -Raw -Encoding UTF8 'feature_list.json' | ConvertFrom-Json
    return @($features | Where-Object { -not $_.passes }).Count
}
New-Item -ItemType Directory -Force -Path '.copilot-run' | Out-Null

$prompt = 'Use the next-feature skill (.github/skills/next-feature/SKILL.md): implement the next ' +
    'unfinished feature in feature_list.json, following every step of the skill. Stop after one feature.'

for ($i = 1; $i -le $MaxSessions; $i++) {
    $left = Get-RemainingFeatures
    if ($left -eq 0) {
        Write-Host 'All features pass.'
        break
    }
    Write-Host "=== Session $i/$MaxSessions ($left features left, model $HARNESS_MODEL) ==="
    copilot -p $prompt `
        --model $HARNESS_MODEL `
        --no-ask-user `
        --trust-folder `
        --allow-tool='read' `
        --allow-tool='write' `
        --allow-tool='shell(./init.ps1)' `
        --allow-tool='shell(.\init.ps1)' `
        --allow-tool='shell(./make.ps1:*)' `
        --allow-tool='shell(.\make.ps1:*)' `
        --allow-tool='shell(python:*)' `
        --allow-tool='shell(taskapp:*)' `
        --allow-tool='shell(git add)' `
        --allow-tool='shell(git commit)' `
        --allow-tool='shell(git log)' `
        --allow-tool='shell(git diff)' `
        --allow-tool='shell(git status)' `
        --deny-tool='shell(git push)' `
        --deny-tool='shell(rm)' `
        --deny-tool='shell(Remove-Item)' `
        --deny-tool='shell(del)' `
        --deny-tool='write(.env)' `
        --max-ai-credits $MaxCredits `
        --share ".copilot-run/session-$i.md" `
        --usage-output-file ".copilot-run/usage-$i.json"
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Session $i ended with an error; see .copilot-run/session-$i.md"
    }
}

Write-Host 'Done. Review: git log --oneline, copilot-progress.txt, .copilot-run/, then open a PR.'
