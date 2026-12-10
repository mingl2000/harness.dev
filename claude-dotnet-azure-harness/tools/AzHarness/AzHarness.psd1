@{
    RootModule        = 'AzHarness.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '8f2b1c6e-4d7a-4e0b-9c3f-2a6d5e1b7c94'
    Author            = 'Your team'
    Description       = 'Azure helpers for the Claude Code harness. Reuses the Az PowerShell sign-in you made with Connect-AzAccount; never signs in by itself.'
    PowerShellVersion = '7.4'
    FunctionsToExport = @(
        'Get-HarnessAzureGuard', 'Get-HarnessAzureContext', 'Test-HarnessProductionTarget',
        'Assert-HarnessAzureContext', 'Get-HarnessResourceName'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
