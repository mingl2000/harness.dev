#Requires -Version 7.4
<#
.SYNOPSIS
    Top exceptions from Application Insights (workspace-based) for triage. Read-only.
.DESCRIPTION
    Runs a KQL query against the Log Analytics workspace behind Application Insights with
    Invoke-AzOperationalInsightsQuery, using the Az PowerShell sign-in you already made.
    Groups exceptions by problem id and operation, newest first, with one sample stack each.
.EXAMPLE
    ./scripts/Get-AppInsightsException.ps1 -Environment dev -Hours 24
.EXAMPLE
    ./scripts/Get-AppInsightsException.ps1 -WorkspaceId 00000000-0000-0000-0000-000000000000 -Hours 4 -Top 5
#>
[CmdletBinding(DefaultParameterSetName = 'ByEnvironment')]
[OutputType([pscustomobject])]
param(
    [Parameter(Mandatory, ParameterSetName = 'ByEnvironment')]
    [ValidateSet('dev', 'test', 'stage', 'prod')]
    [string] $Environment,
    [Parameter(Mandatory, ParameterSetName = 'ByWorkspace')]
    [guid] $WorkspaceId,
    [ValidateRange(1, 720)]
    [int] $Hours = 24,
    [ValidateRange(1, 100)]
    [int] $Top = 10,
    # Optional cloud_RoleName filter (the Function App name).
    [string] $RoleName
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '../tools/AzHarness/AzHarness.psd1') -Force

Assert-HarnessAzureContext | Out-Null
if ($PSCmdlet.ParameterSetName -eq 'ByEnvironment') {
    $resourceGroup = Get-HarnessResourceName -Type ResourceGroup -Environment $Environment
    $workspaceName = Get-HarnessResourceName -Type LogAnalytics -Environment $Environment
    $workspace = Get-AzOperationalInsightsWorkspace -ResourceGroupName $resourceGroup -Name $workspaceName
    $WorkspaceId = [guid] $workspace.CustomerId
}

# Role name is matched with has, so it is quoted as a KQL string literal; quotes are escaped.
$roleFilter = if ($RoleName) { "| where AppRoleName has '$($RoleName -replace "'", "\'")'" } else { '' }
$query = @"
AppExceptions
| where TimeGenerated > ago(${Hours}h)
$roleFilter
| summarize Count = count(), Users = dcount(UserId), LastSeen = max(TimeGenerated), FirstSeen = min(TimeGenerated),
    Sample = take_any(Details), Message = take_any(OuterMessage), Operation = take_any(OperationName),
    OperationId = take_any(OperationId)
    by ProblemId, ExceptionType, AppRoleName
| top $Top by Count desc
"@

$result = Invoke-AzOperationalInsightsQuery -WorkspaceId $WorkspaceId -Query $query
foreach ($row in $result.Results) {
    [pscustomobject]@{
        Count         = [int] $row.Count
        ExceptionType = $row.ExceptionType
        Message       = $row.Message
        Operation     = $row.Operation
        Role          = $row.AppRoleName
        FirstSeen     = $row.FirstSeen
        LastSeen      = $row.LastSeen
        OperationId   = $row.OperationId
        ProblemId     = $row.ProblemId
        Sample        = $row.Sample
    }
}
