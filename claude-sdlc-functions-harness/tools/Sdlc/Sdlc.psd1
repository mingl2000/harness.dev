@{
    RootModule        = 'Sdlc.psm1'
    ModuleVersion     = '0.1.0'
    GUID              = '3c9e7a52-1f4b-4d8e-a6c1-7b2d9e0f4a18'
    Author            = 'Your team'
    Description       = 'The AI-native SDLC loop as code: changes (intent, spec, plan), stage gates, test locks, approval provenance, plan drift, flow metrics and control bands.'
    PowerShellVersion = '7.4'
    FunctionsToExport = @(
        'Get-SdlcConfig', 'ConvertFrom-SdlcFrontMatter', 'Set-SdlcFrontMatterValue', 'Test-SdlcApproved',
        'Get-SdlcStage', 'Get-SdlcChange', 'Get-SdlcActiveChange', 'Get-SdlcTestLock', 'Test-SdlcEditAllowed',
        'Get-SdlcNextId', 'New-SdlcChange', 'Approve-SdlcArtifact', 'Complete-SdlcChange', 'Set-SdlcTestLock', 'Get-SdlcPlannedFile',
        'Compare-SdlcPlan', 'Test-SdlcApprovalProvenance', 'Get-SdlcMetric', 'Get-ControlBandResult'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
}
