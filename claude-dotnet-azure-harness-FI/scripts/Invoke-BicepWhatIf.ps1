#Requires -Version 7.4
<#
.SYNOPSIS
    Preview what infra/main.bicep would change in an environment's resource group. Read-only: never deploys.
.DESCRIPTION
    Lints the Bicep locally, then asks Azure Resource Manager for a what-if against the
    environment's subscription and resource group from azure-environments.json, using your
    Connect-AzAccount sign-in. Works for every environment, production included, because what-if
    changes nothing. Resource-group scope only: what-if needs Reader on the resource group, and
    a deploy needs Contributor there.

    Writes artifacts/whatif-<ENV>.txt for review before scripts/Deploy-Infra.ps1.
.EXAMPLE
    ./scripts/Invoke-BicepWhatIf.ps1 -Environment DEV
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Environment,
    [string] $TemplateFile = (Join-Path $PSScriptRoot '../infra/main.bicep'),
    [string] $ParameterFile
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '../tools/AzHarness/AzHarness.psd1') -Force

$config = Get-HarnessAzureConfig
$target = Get-HarnessEnvironment -Name $Environment -Config $config
if (-not $target.Configured) { throw "$($target.Name) is not configured yet: fill in its subscriptionId and resourceGroup in azure-environments.json." }
# The prefixes infra/modules/regional.bicep uses must be filled in, or names would contain <...>.
$unset = @('functionApp', 'appServicePlan', 'appInsights', 'logAnalytics', 'storageAccount' | Where-Object { ([string] $config.naming.resourceTypes[$_].prefix) -match '^<.*>$' })
if ($unset) { throw "Fill in naming.resourceTypes.<type>.prefix in azure-environments.json for: $($unset -join ', ')" }
if (-not $ParameterFile) { $ParameterFile = Join-Path $PSScriptRoot "../infra/main.$($target.Code).bicepparam" }
if (-not (Get-Command bicep -ErrorAction SilentlyContinue)) {
    throw 'The Bicep CLI is not on PATH. Install it (winget install Microsoft.Bicep) and open a new terminal.'
}
foreach ($file in $TemplateFile, $ParameterFile) {
    if (-not (Test-Path -LiteralPath $file)) { throw "Not found: $file" }
}
& bicep lint $TemplateFile
if ($LASTEXITCODE -ne 0) { throw 'bicep lint failed; fix the template first.' }

$context = Assert-HarnessAzureContext
Write-Information "What-if for $($target.Name): $($target.ResourceGroup) in '$($target.SubscriptionName)' as $($context.Account)" -InformationAction Continue

$whatIf = Invoke-HarnessInEnvironment -Environment $target.Name -ScriptBlock {
    param($e)
    Get-AzResourceGroupDeploymentWhatIfResult -ResourceGroupName $e.ResourceGroup `
        -TemplateFile $TemplateFile -TemplateParameterFile $ParameterFile -ResultFormat FullResourcePayloads
}

$artifacts = Join-Path $PSScriptRoot '../artifacts'
New-Item -ItemType Directory -Path $artifacts -Force | Out-Null
$report = Join-Path $artifacts "whatif-$($target.Name).txt"
$whatIf | Out-String -Width 200 | Set-Content -LiteralPath $report

$summary = $whatIf.Changes | Group-Object ChangeType | ForEach-Object { "$($_.Name): $($_.Count)" }
Write-Information "What-if saved to $report. $($summary -join ', ')" -InformationAction Continue
$deletes = @($whatIf.Changes | Where-Object ChangeType -EQ 'Delete')
if ($deletes.Count -gt 0) {
    Write-Warning "What-if would DELETE $($deletes.Count) resource(s): $(($deletes.ResourceId | ForEach-Object { ($_ -split '/')[-1] }) -join ', ')"
}
$whatIf
