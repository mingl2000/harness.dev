#Requires -Version 7.4
<#
.SYNOPSIS
    Maintain stage: evaluate the control bands in sdlc/control-bands.json and report the tier.
.DESCRIPTION
    Deterministic, no model: runs each metric's KQL against a Log Analytics workspace (read-only,
    your Connect-AzAccount sign-in or the pipeline's OIDC login), computes a rolling baseline
    and applies Western Electric rules (Get-ControlBandResult). The highest tier decides what
    happens next:
      0 nothing   1 log only   2 Claude diagnoses read-only   3 Claude may propose (a PR into
      review, or a pre-approved runbook). Never a direct change.
    Writes results to -OutFile (JSON) and, in GitHub Actions, tier=<n> to GITHUB_OUTPUT.
.EXAMPLE
    ./scripts/Test-ControlBand.ps1 -WorkspaceId 00000000-0000-0000-0000-000000000000 -RoleName func-taskappeus2-prd
.EXAMPLE
    ./scripts/Test-ControlBand.ps1 -InputFile tests/powershell/fixtures/band-breach.json
#>
[CmdletBinding(DefaultParameterSetName = 'Workspace')]
[OutputType([pscustomobject])]
param(
    [Parameter(Mandatory, ParameterSetName = 'Workspace')] [guid] $WorkspaceId,
    # Saved series instead of a live query: [{ "metric": "...", "direction": "Up", "values": [...] }]
    [Parameter(Mandatory, ParameterSetName = 'File')] [string] $InputFile,
    [string] $RoleName,
    [string] $ConfigPath = (Join-Path $PSScriptRoot '../sdlc/control-bands.json'),
    [string] $OutFile = 'control-bands.json'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '../tools/Sdlc/Sdlc.psd1') -Force

$config = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json
$series = if ($PSCmdlet.ParameterSetName -eq 'File') {
    @(Get-Content -LiteralPath $InputFile -Raw | ConvertFrom-Json)
}
else {
    $role = if ($RoleName) { "| where AppRoleName has '$($RoleName -replace "'", "\'")'" } else { '' }
    foreach ($metric in $config.metrics) {
        $result = Invoke-AzOperationalInsightsQuery -WorkspaceId $WorkspaceId -Query ($metric.kql -replace '\{role\}', $role)
        [pscustomobject]@{ metric = $metric.name; direction = $metric.direction; values = @($result.Results | ForEach-Object { [double] $_.Value }) }
    }
}

$results = foreach ($entry in $series) {
    $settings = $config.metrics | Where-Object name -EQ $entry.metric | Select-Object -First 1
    $recent = if ($settings) { [int] $settings.recentCount } else { 8 }
    $minSigma = if ($settings) { [double] $settings.minimumSigma } else { 0 }
    try {
        Get-ControlBandResult -Values ([double[]] $entry.values) -Direction $entry.direction -Metric $entry.metric -RecentCount $recent -MinimumSigma $minSigma
    }
    catch {
        [pscustomobject]@{ Metric = $entry.metric; Latest = $null; Mean = $null; Sigma = $null; LatestSigma = $null; Rules = @("skipped: $_"); Tier = 0; Action = 'none' }
    }
}
$tier = (@($results) | Measure-Object -Property Tier -Maximum).Maximum
if ($null -eq $tier) { $tier = 0 }
[ordered]@{ tier = $tier; evaluatedAt = (Get-Date).ToUniversalTime().ToString('o'); results = @($results) } |
    ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $OutFile -Encoding utf8NoBOM
if ($env:GITHUB_OUTPUT) { "tier=$tier" | Add-Content -LiteralPath $env:GITHUB_OUTPUT }
if ($env:GITHUB_STEP_SUMMARY) {
    $rows = @($results) | ForEach-Object { "| $($_.Metric) | $($_.Latest) | $($_.Mean) | $($_.LatestSigma) | $($_.Rules -join '; ') | $($_.Tier) |" }
    "## Control bands: tier $tier`n| Metric | Latest | Mean | Sigma | Rules | Tier |`n| --- | --- | --- | --- | --- | --- |`n$($rows -join "`n")" |
        Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY
}
$results
