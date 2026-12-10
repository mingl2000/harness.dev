#Requires -Version 7.4
<#
.SYNOPSIS
    Preview what infra/main.bicep would change in a resource group. Read-only: never deploys.
.DESCRIPTION
    Builds and lints the Bicep locally, then asks Azure Resource Manager for a what-if using the
    Az PowerShell context you signed in with (Connect-AzAccount). Works against any subscription,
    production included, because what-if changes nothing.

    Writes the result to artifacts/whatif-<environment>.txt so you (and Claude) can review it
    before running scripts/Deploy-Infra.ps1.
.EXAMPLE
    ./scripts/Invoke-BicepWhatIf.ps1 -Environment dev
.EXAMPLE
    ./scripts/Invoke-BicepWhatIf.ps1 -Environment dev -ResourceGroupName rg-taskapp-dev-eus2
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('dev', 'test', 'stage', 'prod')]
    [string] $Environment,
    [string] $ResourceGroupName,
    [string] $TemplateFile = (Join-Path $PSScriptRoot '../infra/main.bicep'),
    [string] $ParameterFile = (Join-Path $PSScriptRoot "../infra/main.$Environment.bicepparam")
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot '../tools/AzHarness/AzHarness.psd1') -Force

if (-not (Get-Command bicep -ErrorAction SilentlyContinue)) {
    throw 'The Bicep CLI is not on PATH. Install it (winget install Microsoft.Bicep) and open a new terminal.'
}
foreach ($file in $TemplateFile, $ParameterFile) {
    if (-not (Test-Path -LiteralPath $file)) { throw "Not found: $file" }
}

# Local checks first: they are free and catch most mistakes before Azure sees the template.
& bicep lint $TemplateFile
if ($LASTEXITCODE -ne 0) { throw 'bicep lint failed; fix the template first.' }

$context = Assert-HarnessAzureContext
if (-not $ResourceGroupName) {
    $ResourceGroupName = Get-HarnessResourceName -Type ResourceGroup -Environment $Environment
}
Write-Information "What-if for $ResourceGroupName in '$($context.SubscriptionName)' as $($context.Account)" -InformationAction Continue

if (-not (Get-AzResourceGroup -Name $ResourceGroupName -ErrorAction SilentlyContinue)) {
    Write-Warning "Resource group $ResourceGroupName does not exist yet. Deploy-Infra.ps1 would have to create it; what-if below assumes it exists."
}

$whatIf = Get-AzResourceGroupDeploymentWhatIfResult -ResourceGroupName $ResourceGroupName `
    -TemplateFile $TemplateFile -TemplateParameterFile $ParameterFile -ResultFormat FullResourcePayloads

$artifacts = Join-Path $PSScriptRoot '../artifacts'
New-Item -ItemType Directory -Path $artifacts -Force | Out-Null
$report = Join-Path $artifacts "whatif-$Environment.txt"
$whatIf | Out-String -Width 200 | Set-Content -LiteralPath $report

$deletes = @($whatIf.Changes | Where-Object ChangeType -EQ 'Delete')
$summary = $whatIf.Changes | Group-Object ChangeType | ForEach-Object { "$($_.Name): $($_.Count)" }
Write-Information "What-if saved to $report. $($summary -join ', ')" -InformationAction Continue
if ($deletes.Count -gt 0) {
    Write-Warning "What-if would DELETE $($deletes.Count) resource(s): $(($deletes.ResourceId | ForEach-Object { ($_ -split '/')[-1] }) -join ', ')"
}
$whatIf
