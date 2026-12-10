#Requires -Version 7.4
<#
.SYNOPSIS
    Work through feature_list.json unattended, one feature per fresh Copilot CLI session.
.DESCRIPTION
    Each session follows the next-feature skill: read copilot-progress.txt and git log, build one
    feature, verify it, record progress and commit. The agentStop hook runs ./build.ps1 check.

    Before you run this, answer the five questions in docs/USAGE.md ("Running Copilot unattended"):
    done = feature_list.json all passing; checks = ./build.ps1 check + agentStop hook; scope = this
    branch, explicit --allow-tool list, no push; limits = --max-ai-credits per session and
    -MaxSessions; sign-off = you review the branch and open the PR.
.EXAMPLE
    ./scripts/Start-UnattendedRun.ps1 -MaxSessions 3     # on a feature branch or in a worktree
#>
[CmdletBinding()]
param(
    [int] $MaxSessions = 5,
    # Soft cap per session (minimum 30)
    [int] $MaxCredits = $(if ($env:MAX_CREDITS) { [int] $env:MAX_CREDITS } else { 150 })
)
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath (Join-Path $PSScriptRoot '..')
. ./scripts/Models.ps1

if (-not (Get-Command copilot -ErrorAction SilentlyContinue)) {
    throw 'Install the Copilot CLI: npm install -g @github/copilot'
}
$branch = git branch --show-current
if ($branch -in 'main', 'master') {
    throw "Refusing to run on $branch. Create a branch or a worktree first."
}

function Get-RemainingFeatureCount {
    @(Get-Content -LiteralPath feature_list.json -Raw | ConvertFrom-Json | Where-Object { -not $_.passes }).Count
}

New-Item -ItemType Directory -Path .copilot-run -Force | Out-Null
for ($i = 1; $i -le $MaxSessions; $i++) {
    $left = Get-RemainingFeatureCount
    if ($left -eq 0) {
        Write-Information 'All features pass.' -InformationAction Continue
        break
    }
    Write-Information "=== Session $i/$MaxSessions ($left features left, model $HarnessModel) ===" -InformationAction Continue
    $copilotArgs = @(
        '-p', 'Use the next-feature skill (.github/skills/next-feature/SKILL.md): implement the next unfinished feature in feature_list.json, following every step of the skill. Stop after one feature.'
        '--model', $HarnessModel
        '--no-ask-user'
        '--trust-folder'
        '--allow-tool=read'
        '--allow-tool=write'
        '--allow-tool=shell(./init.ps1:*)'
        '--allow-tool=shell(./build.ps1:*)'
        '--allow-tool=shell(dotnet build)'
        '--allow-tool=shell(dotnet test)'
        '--allow-tool=shell(dotnet format)'
        '--allow-tool=shell(dotnet run)'
        '--allow-tool=shell(dotnet restore)'
        '--allow-tool=shell(Invoke-Pester:*)'
        '--allow-tool=shell(git add)'
        '--allow-tool=shell(git commit)'
        '--allow-tool=shell(git log)'
        '--allow-tool=shell(git diff)'
        '--allow-tool=shell(git status)'
        '--deny-tool=shell(git push)'
        '--deny-tool=shell(dotnet nuget)'
        '--deny-tool=shell(dotnet add)'
        '--deny-tool=shell(Remove-Item)'
        '--deny-tool=shell(rm)'
        '--deny-tool=write(.env)'
        '--max-ai-credits', "$MaxCredits"
        '--share', ".copilot-run/session-$i.md"
        '--usage-output-file', ".copilot-run/usage-$i.json"
    )
    copilot @copilotArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Session $i ended with an error; see .copilot-run/session-$i.md"
    }
}
Write-Information 'Done. Review: git log --oneline, copilot-progress.txt, .copilot-run/, then open a PR.' -InformationAction Continue
