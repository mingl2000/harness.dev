<#
    PreToolUse hook (Edit|MultiEdit|Write|NotebookEdit|Bash|PowerShell): the SDLC gates as
    deterministic guardrails. Rules live in tools/Sdlc (Test-SdlcEditAllowed) and sdlc/config.json.

    File edits:
      - production code (gatedPaths: src/, infra/) needs an active change whose intent (and spec)
        are accepted and whose plan.md is approved: plan before code. Exempt: chore/ deps/ docs/
        release/ branches. gateMode warn turns deny into ask; off disables this rule.
      - an accepted/approved artifact is frozen; Claude may not write an approval into one.
      - while .sdlc/test-lock exists (bug fix after the failing test is committed), tests/ is
        read-only; the lock file itself is only changed through ./sdlc.ps1.
    Shell commands:
      - ./sdlc.ps1 approve / unlock-tests, Approve-SdlcArtifact, Set-SdlcTestLock -Unlock: deny
        (humans approve; separation of duties).
      - commands that write an approval into changes/ or touch .sdlc/test-lock: deny.
    Every error path prints nothing and exits 0, so a hook bug never blocks all tool calls.
#>
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

$HumanOnly = '(?i)\bsdlc(\.ps1)?[''"]?\s+(approve|unlock-tests)\b|\bApprove-SdlcArtifact\b|\bSet-SdlcTestLock\b[^\n;|]*-Unlock\b'
$LockTouch = '(?i)\.sdlc[/\\]test-lock'
$LockViaScript = '(?i)\bsdlc(\.ps1)?[''"]?\s+lock-tests\b'
$ApprovalWrite = '(?i)changes[/\\].*(status\s*:\s*(accepted|approved)|approved-by\s*:)|(status\s*:\s*(accepted|approved)|approved-by\s*:).*changes[/\\]'

function Get-NewContent([System.Collections.IDictionary] $ToolInput) {
    $parts = [System.Collections.Generic.List[string]]::new()
    foreach ($key in 'content', 'new_string', 'new_source') {
        if ($ToolInput.Contains($key) -and $ToolInput[$key] -is [string]) { $parts.Add($ToolInput[$key]) }
    }
    if ($ToolInput.Contains('edits')) {
        foreach ($edit in @($ToolInput['edits'])) {
            if ($edit -is [System.Collections.IDictionary] -and $edit.Contains('new_string')) { $parts.Add([string] $edit['new_string']) }
        }
    }
    $parts -join "`n"
}

try {
    $hookEvent = Read-HookEvent
    $root = Get-HookProjectDir $hookEvent

    $command = Get-HookShellCommand $hookEvent
    if ($command) {
        if ($command -match $HumanOnly) {
            Write-PreToolUseDecision deny 'Approving artifacts and unlocking tests are human decisions (separation of duties). Ask the approver to run it in their own terminal.'
        }
        elseif ($command -match $LockTouch -and $command -notmatch $LockViaScript) {
            Write-PreToolUseDecision deny 'The test lock changes only through ./sdlc.ps1 lock-tests (you) and ./sdlc.ps1 unlock-tests (a human).'
        }
        elseif ($command -match $ApprovalWrite) {
            Write-PreToolUseDecision deny 'Writing an approval into changes/ is a human decision. Leave status: proposed and ask the approver to run ./sdlc.ps1 approve.'
        }
        exit 0
    }

    $path = Get-HookFilePath $hookEvent -EditOnly
    if (-not $path) { exit 0 }
    Import-Module (Join-Path $PSScriptRoot '../../tools/Sdlc/Sdlc.psd1') -Force
    $content = Get-NewContent (Get-HookToolInput $hookEvent)
    $verdict = Test-SdlcEditAllowed -Path $path -Root $root -NewContent $content
    if ($verdict.Decision -ne 'allow') {
        Write-PreToolUseDecision $verdict.Decision $verdict.Reason
    }
}
catch {
    [Console]::Error.WriteLine("Guard-Sdlc: $_")
}
exit 0
