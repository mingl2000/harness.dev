<#
    agentStop hook: before the agent says "done", run ./build.ps1 check. If it fails, keep working.

    Printing {"decision":"block","reason":"..."} makes Copilot take another turn with reason as the
    prompt. Copilot itself stops after 8 blocks in a row; this gate gives up sooner
    (HARNESS_STOP_GATE_MAX, default 3) so a check the agent truly can't fix doesn't burn credits.
    Turns that changed nothing in the working tree (questions, reviews) skip the checks.
    Disable locally with $env:HARNESS_STOP_GATE = '0'.
#>
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

$MaxBlocks = if ($env:HARNESS_STOP_GATE_MAX) { [int] $env:HARNESS_STOP_GATE_MAX } else { 3 }

function Get-CounterPath([string] $Session) {
    $safe = ($Session -replace '[^\w-]', '')
    if (-not $safe) { $safe = 'default' }
    Join-Path ([IO.Path]::GetTempPath()) "copilot-quality-gate-$safe.count"
}

try {
    if ($env:HARNESS_STOP_GATE -eq '0') { Write-HookResponse @{}; exit 0 }
    $hookEvent = Read-HookEvent
    Set-Location -LiteralPath (Get-HookProjectDir $hookEvent)
    $session = [string] $(if ($hookEvent.Contains('sessionId')) { $hookEvent['sessionId'] } elseif ($hookEvent.Contains('session_id')) { $hookEvent['session_id'] })
    $counter = Get-CounterPath $session

    $status = & git status --porcelain 2>$null
    if ($LASTEXITCODE -eq 0 -and -not $status) {
        Remove-Item -LiteralPath $counter -ErrorAction SilentlyContinue
        Write-HookResponse @{}   # nothing edited (a pure Q&A turn): don't spend time on checks
        exit 0
    }

    # The same command .github/copilot-instructions.md and CI use, so the agent and the gate agree.
    $checkCommand = if ($env:HARNESS_CHECK_COMMAND) { $env:HARNESS_CHECK_COMMAND } else { './build.ps1 check' }
    $output = & pwsh -NoProfile -NonInteractive -Command $checkCommand 2>&1
    if ($LASTEXITCODE -eq 0) {
        Remove-Item -LiteralPath $counter -ErrorAction SilentlyContinue
        Write-HookResponse @{}
        exit 0
    }

    $blocks = if (Test-Path -LiteralPath $counter) { [int] (Get-Content -LiteralPath $counter -Raw) } else { 0 }
    if ($blocks -ge $MaxBlocks) {
        Remove-Item -LiteralPath $counter -ErrorAction SilentlyContinue
        [Console]::Error.WriteLine("quality gate: still failing after $blocks retries; handing back")
        Write-HookResponse @{}
        exit 0
    }
    Set-Content -LiteralPath $counter -Value ($blocks + 1)
    # Plain text for the model: drop ANSI colour codes, keep the last 60 lines.
    $tail = ($output | ForEach-Object { "$_" -replace '\x1b\[[0-9;]*m', '' } | Select-Object -Last 60) -join "`n"
    Write-HookResponse @{
        decision = 'block'
        reason   = "Quality gate (./build.ps1 check) failed:`n$tail`nFix these before finishing, or explain why they cannot be fixed."
    }
}
catch {
    [Console]::Error.WriteLine("Invoke-QualityGate: $_")
    Write-HookResponse @{}
}
exit 0
