#Requires -Version 7.4
<#
.SYNOPSIS
    Deploy infra/main.bicep to an environment's resource group, after showing the what-if.
    Only environments with allowWrite (never production).
.DESCRIPTION
    Resource-group scope only: you are Contributor on the resource group, so this never creates
    resource groups, role assignments or anything at subscription scope (those belong to the
    platform team; see the requiredRoleAssignments output). Uses your Connect-AzAccount sign-in,
    switches to the environment's subscription for this run only, and never signs in itself.

    Runs the what-if first and asks for confirmation (ConfirmImpact = High). Claude Code's
    settings also ask you before running this script, and the Guard-Azure hook denies it for
    production or read-only environments.
.EXAMPLE
    ./scripts/Deploy-Infra.ps1 -Environment DEV
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [string] $Environment,
    [string] $TemplateFile = (Join-Path $PSScriptRoot '../infra/main.bicep'),
    [string] $ParameterFile
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '../tools/AzHarness/AzHarness.psd1') -Force

$target = Get-HarnessEnvironment -Name $Environment
if ($target.Production -or -not $target.AllowWrite) {
    throw "$($target.Name) is read-only for this script (production or allowWrite = false in azure-environments.json). Use the release pipeline."
}
if (-not $ParameterFile) { $ParameterFile = Join-Path $PSScriptRoot "../infra/main.$($target.Code).bicepparam" }
Assert-HarnessAzureContext | Out-Null

$whatIf = & (Join-Path $PSScriptRoot 'Invoke-BicepWhatIf.ps1') -Environment $target.Name -TemplateFile $TemplateFile -ParameterFile $ParameterFile
$whatIf | Out-String -Width 200 | Write-Information -InformationAction Continue

if ($PSCmdlet.ShouldProcess("$($target.ResourceGroup) in '$($target.SubscriptionName)'", 'Deploy infra/main.bicep')) {
    Invoke-HarnessInEnvironment -Environment $target.Name -ForWrite -ScriptBlock {
        param($e)
        if (-not (Get-AzResourceGroup -Name $e.ResourceGroup -ErrorAction SilentlyContinue)) {
            throw "Resource group $($e.ResourceGroup) not found or not visible to you. Resource groups are created by the platform team."
        }
        $deployment = New-AzResourceGroupDeployment -Name "main-$($e.Code)-$(Get-Date -Format 'yyyyMMddHHmmss')" `
            -ResourceGroupName $e.ResourceGroup -TemplateFile $TemplateFile -TemplateParameterFile $ParameterFile
        $requests = $deployment.Outputs['requiredRoleAssignments']
        if ($requests -and $requests.Value) {
            Write-Warning 'Role assignments the platform team must create (Contributor cannot):'
            $requests.Value.ToString() | Write-Information -InformationAction Continue
        }
        $deployment
    }
}
