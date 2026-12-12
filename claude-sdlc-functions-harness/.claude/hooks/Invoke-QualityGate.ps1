<#
    Stop hook: before Claude says "done", run ./build.ps1 check. If it fails, keep it working.

    {"decision":"block","reason":"..."} makes Claude continue with the reason as its next
    instruction. This gate gives up after HARNESS_STOP_GATE_MAX blocks in a row (default 3) so a
    check Claude truly can't fix doesn't loop. Turns that changed nothing in the working tree
    (questions, reviews, Azure triage) skip the checks.
    Disable locally with $env:HARNESS_STOP_GATE = '0'.
#>
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

$MaxBlocks = if ($env:HARNESS_STOP_GATE_MAX) { [int] $env:HARNESS_STOP_GATE_MAX } else { 3 }

function Get-CounterPath([string] $Session) {
    $safe = ($Session -replace '[^\w-]', '')
    if (-not $safe) { $safe = 'default' }
    Join-Path ([IO.Path]::GetTempPath()) "claude-quality-gate-$safe.count"
}

try {
    if ($env:HARNESS_STOP_GATE -eq '0') { exit 0 }
    $hookEvent = Read-HookEvent
    Set-Location -LiteralPath (Get-HookProjectDir $hookEvent)
    $session = if ($hookEvent.Contains('session_id')) { [string] $hookEvent['session_id'] } else { '' }
    $counter = Get-CounterPath $session

    $status = & git status --porcelain 2>$null
    if ($LASTEXITCODE -eq 0 -and -not $status) {
        Remove-Item -LiteralPath $counter -ErrorAction SilentlyContinue
        exit 0   # nothing edited: don't spend time on checks
    }

    # The same command CLAUDE.md and CI use, so Claude and the gate agree on "done".
    $checkCommand = if ($env:HARNESS_CHECK_COMMAND) { $env:HARNESS_CHECK_COMMAND } else { './build.ps1 check' }
    $output = & pwsh -NoProfile -NonInteractive -Command $checkCommand 2>&1
    if ($LASTEXITCODE -eq 0) {
        Remove-Item -LiteralPath $counter -ErrorAction SilentlyContinue
        exit 0
    }

    $blocks = if (Test-Path -LiteralPath $counter) { [int] (Get-Content -LiteralPath $counter -Raw) } else { 0 }
    if ($blocks -ge $MaxBlocks) {
        Remove-Item -LiteralPath $counter -ErrorAction SilentlyContinue
        [Console]::Error.WriteLine("quality gate: still failing after $blocks retries; handing back")
        exit 0
    }
    Set-Content -LiteralPath $counter -Value ($blocks + 1)
    $tail = ($output | ForEach-Object { "$_" -replace '\x1b\[[0-9;]*m', '' } | Select-Object -Last 60) -join "`n"
    Write-HookResponse @{
        decision = 'block'
        reason   = "Quality gate ($checkCommand) failed:`n$tail`nFix these before finishing, or explain why they cannot be fixed."
    }
}
catch {
    [Console]::Error.WriteLine("Invoke-QualityGate: $_")
}
exit 0
