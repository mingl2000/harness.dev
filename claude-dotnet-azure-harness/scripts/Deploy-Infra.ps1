#Requires -Version 7.4
<#
.SYNOPSIS
    Deploy infra/main.bicep to a NON-production resource group, after showing the what-if.
.DESCRIPTION
    Refuses production outright (by subscription and resource group name, see azure-guard.json):
    production deploys go through the pipeline with an approval, never from a workstation or
    from Claude. Uses your existing Az PowerShell sign-in and never signs in itself.

    Runs the what-if first and asks for confirmation (ConfirmImpact = High). Claude Code's
    settings also ask you before running this script, and the Guard-Azure hook denies it when
    the current context is production.
.EXAMPLE
    ./scripts/Deploy-Infra.ps1 -Environment dev
.EXAMPLE
    ./scripts/Deploy-Infra.ps1 -Environment dev -WhatIf     # what-if only
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [ValidateSet('dev', 'test', 'stage')]   # no 'prod' on purpose
    [string] $Environment,
    [string] $ResourceGroupName,
    [string] $TemplateFile = (Join-Path $PSScriptRoot '../infra/main.bicep'),
    [string] $ParameterFile = (Join-Path $PSScriptRoot "../infra/main.$Environment.bicepparam")
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '../tools/AzHarness/AzHarness.psd1') -Force

$context = Assert-HarnessAzureContext -ForWrite
if (-not $ResourceGroupName) {
    $ResourceGroupName = Get-HarnessResourceName -Type ResourceGroup -Environment $Environment
}
if (Test-HarnessProductionTarget -ResourceName $ResourceGroupName) {
    throw "$ResourceGroupName looks like a production resource group (azure-guard.json). Use the release pipeline."
}

$whatIf = & (Join-Path $PSScriptRoot 'Invoke-BicepWhatIf.ps1') -Environment $Environment `
    -ResourceGroupName $ResourceGroupName -TemplateFile $TemplateFile -ParameterFile $ParameterFile
$whatIf | Out-String -Width 200 | Write-Information -InformationAction Continue

$target = "$ResourceGroupName in subscription '$($context.SubscriptionName)'"
if ($PSCmdlet.ShouldProcess($target, 'Deploy infra/main.bicep')) {
    if (-not (Get-AzResourceGroup -Name $ResourceGroupName -ErrorAction SilentlyContinue)) {
        $location = (Get-HarnessAzureGuard).defaultLocation
        New-AzResourceGroup -Name $ResourceGroupName -Location $location -Tag @{ environment = $Environment; managedBy = 'bicep' } | Out-Null
    }
    $name = "main-$Environment-$(Get-Date -Format 'yyyyMMddHHmmss')"
    New-AzResourceGroupDeployment -Name $name -ResourceGroupName $ResourceGroupName `
        -TemplateFile $TemplateFile -TemplateParameterFile $ParameterFile
}
