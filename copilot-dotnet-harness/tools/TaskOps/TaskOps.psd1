@{
    RootModule        = 'TaskOps.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '5d0f8a64-3c2e-4b8e-9a59-0b7c1e5f4a21'
    Author            = 'Your team'
    Description       = 'Sample PowerShell module: reports over the taskapp tasks.json file.'
    PowerShellVersion = '7.4'
    FunctionsToExport = @('Get-TaskSummary', 'Export-TaskReport')
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
