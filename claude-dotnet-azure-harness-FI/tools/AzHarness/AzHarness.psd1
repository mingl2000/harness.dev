@{
    RootModule        = 'AzHarness.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '8f2b1c6e-4d7a-4e0b-9c3f-2a6d5e1b7c94'
    Author            = 'Your team'
    Description       = 'Azure helpers for the Claude Code harness: environments and naming from azure-environments.json, sign-in checks, resource discovery. Reuses your Connect-AzAccount sign-in; never signs in by itself.'
    PowerShellVersion = '7.4'
    FunctionsToExport = @(
        'Get-HarnessAzureConfig', 'Get-HarnessEnvironment', 'Get-HarnessRegionCode', 'Get-HarnessResourceName',
        'ConvertFrom-HarnessResourceName', 'Get-HarnessProductionPattern', 'Test-HarnessProductionTarget',
        'Get-HarnessAzureContext', 'Assert-HarnessAzureContext', 'Invoke-HarnessInEnvironment',
        'Get-HarnessResourceInventory', 'Compare-HarnessEnvironment'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
