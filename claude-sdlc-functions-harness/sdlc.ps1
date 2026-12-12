#Requires -Version 7.4
<#
.SYNOPSIS
    The AI-native SDLC loop from the command line: changes, stages, approvals, test locks,
    CI verification and metrics.

.DESCRIPTION
    Stages and the artifact each one commits (changes/<id>-<slug>/):
      Plan     intent.md   accepted by the product owner
      Design   spec.md     accepted after policy review (skipped for bugfix/incident)
      Build    plan.md     approved before any production code; then code + tests
      Test     ./build.ps1 check, evals (evals/cases) when the agent setup changes
      Deploy   PR review (REVIEW.md) + human approval; pipeline up to the production gate
      Maintain control bands, scans and incidents become a new intent.md

    approve and unlock-tests are for humans. The Guard-Sdlc hook denies them to Claude, and
    `verify` (CI) fails a PR whose approvals were committed by the agent.

.EXAMPLE
    ./sdlc.ps1 new 'Self-service task lookup'
.EXAMPLE
    ./sdlc.ps1 status
.EXAMPLE
    ./sdlc.ps1 approve 0001 plan -By 'Dana Lee'
.EXAMPLE
    ./sdlc.ps1 verify -Base origin/main
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('help', 'new', 'status', 'approve', 'ship', 'lock-tests', 'unlock-tests', 'verify', 'drift', 'metrics', 'bands')]
    [string] $Command = 'help',

    # new: the title. approve/lock-tests/unlock-tests/drift: the change id.
    [Parameter(Position = 1)] [string] $Target,

    # approve: intent, spec or plan.
    [Parameter(Position = 2)] [ValidateSet('intent', 'spec', 'plan', '')] [string] $Artifact = '',

    [ValidateSet('feature', 'bugfix', 'incident', 'security', 'chore')] [string] $Kind = 'feature',
    # approve: who approves (default: git config user.name).
    [string] $By,
    # Link to the external record (Azure Boards / Jira id) for source-of-truth linkage.
    [string] $External = '',
    # verify/drift: the base to compare with.
    [string] $Base = 'origin/main',
    # ship: the release version.
    [string] $Version,
    # bands: a JSON file with {"metric": "...", "direction": "Up", "values": [...]}.
    [string] $InputFile
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Set-Location -LiteralPath $PSScriptRoot
Import-Module (Join-Path $PSScriptRoot 'tools/Sdlc/Sdlc.psd1') -Force

function Write-Line {
    param([Parameter(ValueFromPipeline)] [string] $Text)
    process { Write-Information $Text.TrimEnd() -InformationAction Continue }
}

function Get-ChangedFile([string] $From) {
    $files = & git diff --name-only "$From...HEAD"
    if ($LASTEXITCODE -ne 0) { throw "git diff $From...HEAD failed. Fetch the base first (git fetch origin main)." }
    @($files | Where-Object { $_ })
}

function Invoke-Verify {
    # CI gate for a PR: the stage gate, approval provenance and plan drift, as a report.
    $config = Get-SdlcConfig -Root $PSScriptRoot
    $branch = if ($env:GITHUB_HEAD_REF) { $env:GITHUB_HEAD_REF } else { (& git branch --show-current) -join '' }
    $changed = Get-ChangedFile $Base
    $gated = @($changed | Where-Object { $f = $_; $config.gatedPaths | Where-Object { $f -like $_ } })
    $problems = [System.Collections.Generic.List[string]]::new()
    $report = [System.Collections.Generic.List[string]]::new()
    $report.Add("## SDLC gate ($branch)")

    foreach ($violation in Test-SdlcApprovalProvenance -Base $Base -Root $PSScriptRoot) {
        $problems.Add("Commit $($violation.Commit) $($violation.Reason) ($($violation.Marker)). Approvals must be committed by the human approver.")
    }
    $exempt = $config.exemptBranchPattern -and $branch -match $config.exemptBranchPattern
    $change = Get-SdlcActiveChange -Root $PSScriptRoot -Branch $branch -Config $config
    if ($gated.Count -and -not $exempt) {
        if (-not $change) {
            $problems.Add("This PR changes production code ($($gated.Count) file(s)) but the branch '$branch' names no change. Use change/<id>-<slug> (or chore/ for trivial maintenance).")
        }
        elseif (-not $change.CodeAllowed) {
            $problems.Add("Change $($change.Id) is in the $($change.Stage) stage: $($change.Next)")
        }
    }
    if ($change) {
        $report.Add("Change $($change.Id): $($change.Title) | kind $($change.Kind) | stage $($change.Stage) | external $($change.External)")
        if ($change.Plan) {
            $drift = Compare-SdlcPlan -Planned @(Get-SdlcPlannedFile -PlanText $change.Plan.Body) -Changed $changed
            $report.Add("Plan match: $([int] ($drift.MatchRatio * 100))% of files")
            if ($drift.Unplanned) { $report.Add("Changed but not in plan.md: $($drift.Unplanned -join ', ')") }
            if ($drift.Untouched) { $report.Add("In plan.md but unchanged: $($drift.Untouched -join ', ')") }
        }
    }
    elseif ($exempt) {
        $report.Add("Exempt branch: no change artifacts required.")
    }
    $lock = Get-SdlcTestLock -Root $PSScriptRoot
    if ($lock) { $problems.Add("A test lock is committed (.sdlc/test-lock for change $($lock.change)). Ask a human to run ./sdlc.ps1 unlock-tests before merging.") }

    foreach ($problem in $problems) { $report.Add("- FAIL: $problem") }
    if (-not $problems.Count) { $report.Add('- PASS') }
    $text = $report -join "`n"
    Write-Line $text
    if ($env:GITHUB_STEP_SUMMARY) { Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Value $text }
    if ($problems.Count) { exit 1 }
}

switch ($Command) {
    'new' {
        if (-not $Target) { throw "Usage: ./sdlc.ps1 new '<title>' [-Kind bugfix] [-External AB#123]" }
        $author = (& git config user.name) -join ''
        $created = New-SdlcChange -Title $Target -Kind $Kind -Author $author -External $External -Root $PSScriptRoot
        Write-Line "Created $($created.Path)/intent.md. Branch: git switch -c $($created.Branch)"
    }
    'status' {
        $changes = @(Get-SdlcChange -Root $PSScriptRoot)
        if (-not $changes) { Write-Line 'No changes yet. Start one with /intent in Claude Code, or ./sdlc.ps1 new <title>.'; break }
        $changes | Format-Table -AutoSize Id, Kind, Stage, CodeAllowed, Title, Next | Out-String -Width 220 | Write-Line
        $active = Get-SdlcActiveChange -Root $PSScriptRoot
        if ($active) { Write-Line "Active (from branch): $($active.Id) $($active.Title)" }
        $lock = Get-SdlcTestLock -Root $PSScriptRoot
        if ($lock) { Write-Line "Tests locked for change $($lock.change) at $($lock.commit)." }
    }
    'approve' {
        if (-not $Target -or -not $Artifact) { throw 'Usage: ./sdlc.ps1 approve <id> intent|spec|plan [-By <name>]' }
        if (-not $By) { $By = (& git config user.name) -join '' }
        if (-not $By) { throw 'Pass -By <your name> (git config user.name is empty).' }
        Approve-SdlcArtifact -Id $Target -Artifact $Artifact -ApprovedBy $By -Root $PSScriptRoot
        Write-Line "Approved $Artifact of change $Target as $By. Commit it yourself (not through Claude): git commit -am 'approve $Target $Artifact'"
    }
    'ship' {
        if (-not $Target -or -not $Version) { throw 'Usage: ./sdlc.ps1 ship <id> -Version 1.2.0' }
        Complete-SdlcChange -Id $Target -Version $Version -Root $PSScriptRoot
        Write-Line "Change $Target marked shipped in $Version (stage: maintain)."
    }
    'lock-tests' {
        if (-not $Target) { throw 'Usage: ./sdlc.ps1 lock-tests <id>' }
        Set-SdlcTestLock -Id $Target -Root $PSScriptRoot
        Write-Line 'Tests locked: Claude cannot edit tests/ until a human runs ./sdlc.ps1 unlock-tests.'
    }
    'unlock-tests' {
        Set-SdlcTestLock -Id '0' -Unlock -Root $PSScriptRoot
        Write-Line 'Tests unlocked.'
    }
    'verify' { Invoke-Verify }
    'drift' {
        $change = if ($Target) { Get-SdlcChange -Root $PSScriptRoot -Id $Target } else { Get-SdlcActiveChange -Root $PSScriptRoot }
        if (-not $change -or -not $change.Plan) { throw 'No change with a plan.md (pass the id).' }
        Compare-SdlcPlan -Planned @(Get-SdlcPlannedFile -PlanText $change.Plan.Body) -Changed (Get-ChangedFile $Base) | Format-List | Out-String | Write-Line
    }
    'metrics' {
        Get-SdlcMetric -Root $PSScriptRoot | Format-Table -AutoSize | Out-String -Width 200 | Write-Line
    }
    'bands' {
        if (-not $InputFile) { throw 'Usage: ./sdlc.ps1 bands -InputFile series.json (live data: ./scripts/Test-ControlBand.ps1)' }
        $series = Get-Content -LiteralPath $InputFile -Raw | ConvertFrom-Json
        Get-ControlBandResult -Values $series.values -Direction $series.direction -Metric $series.metric | Format-List | Out-String | Write-Line
    }
    default {
        Get-Help $PSCommandPath -Detailed | Out-String | Write-Line
        Write-Line @'
Commands:
  new <title> [-Kind feature|bugfix|incident|security] [-External AB#123]   create changes/<id>-<slug>/intent.md
  status                         every change, its stage and what comes next
  approve <id> <artifact> [-By]  HUMANS: accept intent/spec, approve plan
  ship <id> -Version <v>         mark a released change shipped (plan status: done)
  lock-tests <id>                after committing the failing test of a bug fix
  unlock-tests                   HUMANS: lift the test lock
  verify [-Base origin/main]     CI: stage gate, approval provenance, plan drift
  drift [<id>]                   files in plan.md vs files changed
  metrics                        flow metrics per change from git history
  bands -InputFile <json>        control-band rules on a saved series
'@
    }
}
