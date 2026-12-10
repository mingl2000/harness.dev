#Requires -Version 7.4
<#
.SYNOPSIS
    Discover the Azure resources of one or more environments and write a map Claude can read. Read-only.
.DESCRIPTION
    For each environment in azure-environments.json, lists everything in its resource group (all
    regions) with Azure Resource Graph, using your Connect-AzAccount sign-in and your RBAC.
    Writes:
      docs/azure/inventory-<ENV>.json   one row per resource (name, type, region, SKU, kind, tags)
      docs/azure/environments.md        per environment and region: what exists, which names
                                        break the naming convention, and drift against the
                                        reference environment
    Environments you can't read, or that still have placeholders, are reported and skipped.
.EXAMPLE
    ./scripts/Export-AzureInventory.ps1                       # all environments, drift vs DEV
.EXAMPLE
    ./scripts/Export-AzureInventory.ps1 -Environment DEV, SIT -Reference DEV
#>
[CmdletBinding()]
param(
    [string[]] $Environment,
    [string] $Reference = 'DEV',
    [string] $OutputDirectory = (Join-Path $PSScriptRoot '../docs/azure')
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '../tools/AzHarness/AzHarness.psd1') -Force

$config = Get-HarnessAzureConfig
$context = Assert-HarnessAzureContext -Context (Get-HarnessAzureContext -Config $config)
if (-not $Environment) { $Environment = @(Get-HarnessEnvironment -Config $config | ForEach-Object Name) }
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null

$inventory = [ordered]@{}
$problems = [System.Collections.Generic.List[string]]::new()
foreach ($name in $Environment) {
    $target = Get-HarnessEnvironment -Name $name -Config $config
    if (-not $target.Configured) {
        $problems.Add("$($target.Name): not configured (placeholders in azure-environments.json)")
        continue
    }
    try {
        $rows = @(Get-HarnessResourceInventory -Environment $target.Name -Config $config)
        $inventory[$target.Name] = $rows
        $rows | Select-Object Environment, Name, Type, ResourceType, Location, Region, Kind, Sku, FollowsConvention, LogicalKey, Tags |
            ConvertTo-Json -Depth 5 -AsArray | Set-Content -LiteralPath (Join-Path $OutputDirectory "inventory-$($target.Name).json")
        Write-Information "$($target.Name): $($rows.Count) resources in $($target.ResourceGroup)" -InformationAction Continue
    }
    catch {
        $problems.Add("$($target.Name): $($_.Exception.Message)")
    }
}

$md = [System.Text.StringBuilder]::new()
[void] $md.AppendLine('# Azure environments (generated)')
[void] $md.AppendLine()
[void] $md.AppendLine("Generated $(Get-Date -Format 'yyyy-MM-dd HH:mm') by scripts/Export-AzureInventory.ps1 as $($context.Account). Do not edit by hand; re-run /discover-azure.")
[void] $md.AppendLine("Naming: ``$($config.naming.pattern)``. Resources are owned by other teams unless the repo's Bicep creates them.")
[void] $md.AppendLine()
[void] $md.AppendLine('| Env | Subscription | Resource group | Regions | Production | Claude may write |')
[void] $md.AppendLine('| --- | --- | --- | --- | --- | --- |')
foreach ($e in Get-HarnessEnvironment -Config $config) {
    [void] $md.AppendLine("| $($e.Name) | $($e.SubscriptionName) | $($e.ResourceGroup) | $($e.Regions -join ', ') | $($e.Production) | $($e.AllowWrite) |")
}
foreach ($envName in $inventory.Keys) {
    $rows = $inventory[$envName]
    [void] $md.AppendLine()
    [void] $md.AppendLine("## $envName")
    foreach ($group in $rows | Group-Object Location | Sort-Object Name) {
        [void] $md.AppendLine()
        [void] $md.AppendLine("### $($group.Name)")
        [void] $md.AppendLine()
        [void] $md.AppendLine('| Name | Type | SKU | Naming |')
        [void] $md.AppendLine('| --- | --- | --- | --- |')
        foreach ($row in $group.Group | Sort-Object Type, Name) {
            $naming = if ($row.FollowsConvention) { $row.ResourceType } else { 'does not match' }
            [void] $md.AppendLine("| $($row.Name) | $($row.Type) | $($row.Sku) | $naming |")
        }
    }
}
if ($inventory.Contains($Reference)) {
    foreach ($envName in $inventory.Keys | Where-Object { $_ -ne $Reference }) {
        $drift = @(Compare-HarnessEnvironment -Reference $inventory[$Reference] -Difference $inventory[$envName] | Where-Object Status -NE 'Same')
        [void] $md.AppendLine()
        [void] $md.AppendLine("## Drift: $envName vs $Reference")
        [void] $md.AppendLine()
        if (-not $drift) { [void] $md.AppendLine('No differences in resource types, regions, SKUs or kinds.'); continue }
        [void] $md.AppendLine("| Resource | Status | $Reference | $envName |")
        [void] $md.AppendLine('| --- | --- | --- | --- |')
        foreach ($d in $drift) {
            [void] $md.AppendLine("| $($d.LogicalKey) | $($d.Status) | $($d.ReferenceName) $($d.ReferenceSku) | $($d.DifferenceName) $($d.DifferenceSku) |")
        }
    }
}
if ($problems.Count -gt 0) {
    [void] $md.AppendLine()
    [void] $md.AppendLine('## Not inventoried')
    [void] $md.AppendLine()
    foreach ($p in $problems) { [void] $md.AppendLine("- $p") }
}
$mapPath = Join-Path $OutputDirectory 'environments.md'
Set-Content -LiteralPath $mapPath -Value $md.ToString()
Write-Information "Wrote $mapPath" -InformationAction Continue
foreach ($p in $problems) { Write-Warning $p }
