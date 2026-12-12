#Requires -Version 7.4
<#
.SYNOPSIS
    Where an environment's Function apps live, for the deploy pipeline: subscription, resource
    group and one entry per region (location, Function app name from the naming convention).
.DESCRIPTION
    Offline: reads azure-environments.json only. In GitHub Actions it also writes
    subscription=, resourceGroup=, production= and matrix= (JSON) to GITHUB_OUTPUT.
.EXAMPLE
    ./scripts/Get-DeployTarget.ps1 -Environment SIT
#>
[CmdletBinding()]
[OutputType([pscustomobject])]
param(
    [Parameter(Mandatory)] [string] $Environment,
    [string] $ConfigPath
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '../tools/AzHarness/AzHarness.psd1') -Force
$config = if ($ConfigPath) { Get-HarnessAzureConfig -Path $ConfigPath } else { Get-HarnessAzureConfig }
$target = Get-HarnessEnvironment -Name $Environment -Config $config
if (-not $target.Configured) { throw "$($target.Name) is not configured: fill in azure-environments.json." }
$regions = @($target.Regions | ForEach-Object {
        [ordered]@{ location = $_; functionApp = Get-HarnessResourceName -ResourceType functionApp -Environment $target.Name -Location $_ -Config $config }
    })
$result = [pscustomobject]@{
    Environment = $target.Name; SubscriptionId = $target.SubscriptionId; ResourceGroup = $target.ResourceGroup
    Production = [bool] $target.Production; Regions = $regions
}
if ($env:GITHUB_OUTPUT) {
    @(
        "subscription=$($target.SubscriptionId)"
        "resourceGroup=$($target.ResourceGroup)"
        "production=$($result.Production.ToString().ToLowerInvariant())"
        "matrix=$(ConvertTo-Json -InputObject @{ include = $regions } -Compress -Depth 4)"
    ) | Add-Content -LiteralPath $env:GITHUB_OUTPUT
}
$result
