#Requires -Version 7.4
<#
.SYNOPSIS
    Top exceptions from Application Insights for an environment, all regions, for triage. Read-only.
.DESCRIPTION
    Finds the Application Insights components in the environment's resource group with Azure
    Resource Graph, follows each to its Log Analytics workspace (which may live in another team's
    resource group), and runs a KQL query with Invoke-AzOperationalInsightsQuery. Uses your
    Connect-AzAccount sign-in; you need read access to the workspaces.
.EXAMPLE
    ./scripts/Get-AppInsightsException.ps1 -Environment PRD -Hours 24
.EXAMPLE
    ./scripts/Get-AppInsightsException.ps1 -WorkspaceId 00000000-0000-0000-0000-000000000000 -Hours 4 -Top 5
#>
[CmdletBinding(DefaultParameterSetName = 'ByEnvironment')]
[OutputType([pscustomobject])]
param(
    [Parameter(Mandatory, ParameterSetName = 'ByEnvironment')]
    [string] $Environment,
    [Parameter(ParameterSetName = 'ByEnvironment')]
    [string] $Location,
    [Parameter(Mandatory, ParameterSetName = 'ByWorkspace')]
    [guid] $WorkspaceId,
    [ValidateRange(1, 720)]
    [int] $Hours = 24,
    [ValidateRange(1, 100)]
    [int] $Top = 10,
    # Optional cloud_RoleName filter (for example the Function App name).
    [string] $RoleName
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '../tools/AzHarness/AzHarness.psd1') -Force

Assert-HarnessAzureContext | Out-Null
$workspaces = @()
if ($PSCmdlet.ParameterSetName -eq 'ByWorkspace') {
    $workspaces = @([pscustomobject]@{ CustomerId = $WorkspaceId; Source = 'parameter'; Location = '' })
}
else {
    $target = Get-HarnessEnvironment -Name $Environment
    $components = @(Get-HarnessResourceInventory -Environment $target.Name -Location $Location |
            Where-Object Type -EQ 'microsoft.insights/components')
    if (-not $components) { throw "No Application Insights components found in $($target.ResourceGroup)." }
    $ids = ($components.Id | ForEach-Object { "'" + ($_ -replace "'", "\'") + "'" }) -join ','
    $query = "Resources | where id in~ ($ids) | project name, location, workspaceId = tostring(properties.WorkspaceResourceId)"
    $links = @(Search-AzGraph -Subscription $target.SubscriptionId -Query $query)
    $workspaceIds = ($links.workspaceId | Where-Object { $_ } | Sort-Object -Unique | ForEach-Object { "'" + ($_ -replace "'", "\'") + "'" }) -join ','
    if (-not $workspaceIds) { throw 'The Application Insights components are not workspace-based, or you cannot see their workspaces.' }
    # Workspaces can sit in a shared monitoring subscription: search everything you can read.
    $workspaces = @(Search-AzGraph -Query "Resources | where id in~ ($workspaceIds) | project name, location, customerId = tostring(properties.customerId)" |
            ForEach-Object { [pscustomobject]@{ CustomerId = [guid] $_.customerId; Source = $_.name; Location = $_.location } })
    if (-not $workspaces) { throw "You can't read the Log Analytics workspaces behind these components ($workspaceIds). Ask the owning team for Log Analytics Reader." }
}

$roleFilter = if ($RoleName) { "| where AppRoleName has '$($RoleName -replace "'", "\'")'" } else { '' }
$query = @"
AppExceptions
| where TimeGenerated > ago(${Hours}h)
$roleFilter
| summarize Count = count(), LastSeen = max(TimeGenerated), FirstSeen = min(TimeGenerated),
    Sample = take_any(Details), Message = take_any(OuterMessage), Operation = take_any(OperationName),
    OperationId = take_any(OperationId)
    by ProblemId, ExceptionType, AppRoleName
| top $Top by Count desc
"@

foreach ($workspace in $workspaces) {
    $result = Invoke-AzOperationalInsightsQuery -WorkspaceId $workspace.CustomerId -Query $query
    foreach ($row in $result.Results) {
        [pscustomobject]@{
            Workspace     = $workspace.Source
            Location      = $workspace.Location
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
}
