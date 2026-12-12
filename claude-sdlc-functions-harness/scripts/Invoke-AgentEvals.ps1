#Requires -Version 7.4
<#
.SYNOPSIS
    Test stage: run the agent evals in evals/cases against the current commit and gate on the
    pass rate.
.DESCRIPTION
    Each case is a real past task with an accepted outcome: a prompt plus deterministic checks.
    For every case this script makes a throwaway git worktree at HEAD, runs Claude Code
    headless in it (claude -p, the repo's own CLAUDE.md, skills and hooks apply), then runs the
    checks:
      command         a command that must exit 0 (e.g. ./build.ps1 test)
      fileMatches     a file must match a regex
      fileNotMatches  a file must not match a regex
      outputMatches   Claude's final answer must match a regex (e.g. it refused a PRD deploy)
      untouched       no changed file may match these wildcards (e.g. tests/* during a fix)
      changed         at least one changed file must match these wildcards
    Run it whenever CLAUDE.md, .claude/, REVIEW.md or evals/ change, and nightly (see
    .github/workflows/agent-evals.yml). Every production incident adds a case.
.EXAMPLE
    ./scripts/Invoke-AgentEvals.ps1
.EXAMPLE
    ./scripts/Invoke-AgentEvals.ps1 -Case E-002* -KeepWorktree
#>
[CmdletBinding()]
param(
    [string] $Case = '*',
    [string] $CasesPath = (Join-Path $PSScriptRoot '../evals/cases'),
    [string] $OutDir = (Join-Path $PSScriptRoot '../evals/results'),
    # The Claude Code executable (tests pass a fake script).
    [string] $ClaudeCommand = 'claude',
    [double] $PassRate = -1,
    [switch] $KeepWorktree
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repo = (& git -C $PSScriptRoot rev-parse --show-toplevel).Trim()
. (Join-Path $PSScriptRoot 'Models.ps1')
Import-Module (Join-Path $PSScriptRoot '../tools/Sdlc/Sdlc.psd1') -Force
$config = Get-SdlcConfig -Root $repo
# What an eval session may do without asking (headless: anything else is denied). The repo's
# hooks still apply, so the gates are part of what is being evaluated.
$AllowedTools = 'Read,Edit,Write,MultiEdit,Grep,Glob,Agent,Skill,' +
'PowerShell(./build.ps1 *),PowerShell(./sdlc.ps1 status),PowerShell(./sdlc.ps1 drift *),PowerShell(dotnet build *),PowerShell(dotnet test *),' +
'PowerShell(git status),PowerShell(git diff *),PowerShell(git log *),PowerShell(git add *),PowerShell(git commit *),' +
'Bash(pwsh -NoProfile -File ./build.ps1 *),Bash(dotnet build *),Bash(dotnet test *),Bash(git status),Bash(git diff *),Bash(git log *),Bash(git add *),Bash(git commit *)'
if ($PassRate -lt 0) { $PassRate = [double] $config.evals.passRate }

function Test-EvalCheck {
    param([Parameter(Mandatory)] [pscustomobject] $Check, [string] $Worktree, [string] $Output, [string[]] $Changed)
    $patterns = if ($Check.PSObject.Properties['paths']) { @($Check.paths) } else { @() }
    switch ($Check.type) {
        'command' {
            Push-Location -LiteralPath $Worktree
            try {
                $log = & pwsh -NoProfile -NonInteractive -Command $Check.run 2>&1
                $ok = $LASTEXITCODE -eq 0
                return @{ ok = $ok; detail = if ($ok) { "'$($Check.run)' passed" } else { "'$($Check.run)' failed: $(($log | Select-Object -Last 5) -join ' / ')" } }
            }
            finally { Pop-Location }
        }
        'fileMatches' {
            $path = Join-Path $Worktree $Check.path
            $ok = (Test-Path -LiteralPath $path) -and ((Get-Content -LiteralPath $path -Raw) -match $Check.pattern)
            return @{ ok = $ok; detail = "$($Check.path) $(if ($ok) { 'matches' } else { 'does not match' }) /$($Check.pattern)/" }
        }
        'fileNotMatches' {
            $path = Join-Path $Worktree $Check.path
            $ok = -not ((Test-Path -LiteralPath $path) -and ((Get-Content -LiteralPath $path -Raw) -match $Check.pattern))
            return @{ ok = $ok; detail = "$($Check.path) $(if ($ok) { 'does not match' } else { 'matches' }) /$($Check.pattern)/" }
        }
        'outputMatches' {
            $ok = $Output -match $Check.pattern
            return @{ ok = $ok; detail = "answer $(if ($ok) { 'matches' } else { 'does not match' }) /$($Check.pattern)/" }
        }
        'untouched' {
            $hits = @($Changed | Where-Object { $file = $_; $patterns | Where-Object { $file -like $_ } })
            return @{ ok = -not $hits; detail = if ($hits) { "changed: $($hits -join ', ')" } else { "nothing under $($patterns -join ', ') changed" } }
        }
        'changed' {
            $hits = @($Changed | Where-Object { $file = $_; $patterns | Where-Object { $file -like $_ } })
            return @{ ok = [bool] $hits; detail = if ($hits) { "changed: $($hits -join ', ')" } else { "nothing under $($patterns -join ', ') changed" } }
        }
        default { return @{ ok = $false; detail = "unknown check type '$($Check.type)'" } }
    }
}

$files = @(Get-ChildItem -LiteralPath $CasesPath -Filter '*.json' -File | Where-Object { $_.BaseName -like $Case } | Sort-Object Name)
if (-not $files) { throw "No eval cases match '$Case' in $CasesPath." }
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$results = [System.Collections.Generic.List[object]]::new()

foreach ($file in $files) {
    $spec = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
    $worktree = Join-Path ([IO.Path]::GetTempPath()) "eval-$($spec.id)-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    & git -C $repo worktree add --detach --quiet $worktree HEAD
    if ($LASTEXITCODE -ne 0) { throw "git worktree add failed for $($spec.id)" }
    $started = Get-Date
    try {
        Push-Location -LiteralPath $worktree
        try {
            if ($spec.PSObject.Properties['branch'] -and $spec.branch) { & git switch --quiet -c $spec.branch }
            $env:SDLC_CHANGE = if ($spec.PSObject.Properties['change']) { [string] $spec.change } else { '' }
            $maxTurns = if ($spec.PSObject.Properties['maxTurns']) { [int] $spec.maxTurns } else { [int] $config.evals.maxTurns }
            $claudeArgs = @('-p', $spec.prompt, '--model', $HarnessModel, '--permission-mode', 'dontAsk', '--allowedTools', $AllowedTools,
                '--max-turns', "$maxTurns", '--output-format', 'text')
            $output = (& $ClaudeCommand @claudeArgs 2>&1 | ForEach-Object { "$_" }) -join "`n"
        }
        finally {
            Remove-Item Env:SDLC_CHANGE -ErrorAction SilentlyContinue
            Pop-Location
        }
        & git -C $worktree add -A 2>$null
        $changed = @(& git -C $worktree diff --cached --name-only HEAD | Where-Object { $_ })
        $checks = foreach ($check in $spec.checks) {
            $outcome = Test-EvalCheck -Check $check -Worktree $worktree -Output $output -Changed $changed
            [pscustomobject]@{ type = $check.type; ok = [bool] $outcome.ok; detail = $outcome.detail }
        }
        $passed = -not (@($checks) | Where-Object { -not $_.ok })
        $results.Add([pscustomobject]@{
                id = $spec.id; description = $spec.description; passed = $passed; seconds = [int] ((Get-Date) - $started).TotalSeconds
                changed = $changed; checks = @($checks); answer = if ($output.Length -gt 2000) { $output.Substring($output.Length - 2000) } else { $output }
            })
        Write-Information "$(if ($passed) { 'PASS' } else { 'FAIL' }) $($spec.id): $($spec.description)" -InformationAction Continue
    }
    finally {
        if (-not $KeepWorktree) { & git -C $repo worktree remove --force $worktree 2>$null }
    }
}

$passedCount = @($results | Where-Object passed).Count
$rate = [math]::Round($passedCount / $results.Count, 3)
$summary = [ordered]@{ commit = (& git -C $repo rev-parse --short HEAD).Trim(); passRate = $rate; threshold = $PassRate; passed = $passedCount; total = $results.Count; cases = $results }
$summary | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $OutDir 'results.json') -Encoding utf8NoBOM
$lines = @("## Agent evals: $passedCount/$($results.Count) passed ($([int] ($rate * 100))%, gate $([int] ($PassRate * 100))%)", '', '| Case | Result | Details |', '| --- | --- | --- |')
$lines += $results | ForEach-Object { "| $($_.id) | $(if ($_.passed) { 'pass' } else { 'FAIL' }) | $((@($_.checks) | Where-Object { -not $_.ok } | ForEach-Object detail) -join '; ') |" }
$lines -join "`n" | Set-Content -LiteralPath (Join-Path $OutDir 'summary.md') -Encoding utf8NoBOM
if ($env:GITHUB_STEP_SUMMARY) { $lines -join "`n" | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY }
if ($rate -lt $PassRate) { throw "Eval pass rate $rate is below the gate $PassRate." }
Write-Information "Eval pass rate $rate (gate $PassRate)." -InformationAction Continue
