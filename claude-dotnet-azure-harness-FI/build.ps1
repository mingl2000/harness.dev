#Requires -Version 7.4
<#
.SYNOPSIS
    One entry point for humans, Claude Code hooks and CI.

.DESCRIPTION
    ./build.ps1 check is the quality gate: the same command CLAUDE.md tells Claude to run,
    the Stop hook runs, and CI runs. Every task stops at the first failure.

.EXAMPLE
    ./build.ps1 check
.EXAMPLE
    ./build.ps1 test -Filter '*Cli*'
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Filter', Justification = 'Read by Invoke-Test')]
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('help', 'install', 'install-azure', 'build', 'test', 'pester', 'lint', 'format', 'check', 'review', 'loop', 'clean')]
    [string] $Task = 'help',

    # For `test`: a wildcard on test method names, passed to --filter-method.
    [string] $Filter
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Set-Location -LiteralPath $PSScriptRoot

$Solution = 'TaskApp.slnx'
$AnalyzerSettings = Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1'
# Minimum PowerShell module versions. `install` fetches them from the PowerShell Gallery.
$RequiredModules = @{ Pester = '5.5.0'; PSScriptAnalyzer = '1.23.0' }
# Folders never scanned for PowerShell files.
$ExcludedDirs = @('bin', 'obj', '.git', 'node_modules', '.claude-run', 'artifacts')
# Az modules for Azure work (not needed for check). `install-azure` installs them.
$AzureModules = @('Az.Accounts', 'Az.Resources', 'Az.ResourceGraph', 'Az.OperationalInsights', 'Az.Functions')

function Write-Step([string] $Message) {
    Write-Information "==> $Message" -InformationAction Continue
}

function Invoke-Native {
    # Runs an external command and throws if it fails, so `check` stops at the first failure.
    param([Parameter(Mandatory)] [string] $FilePath, [string[]] $ArgumentList = @())
    & $FilePath @ArgumentList
    if ($LASTEXITCODE -ne 0) {
        throw "'$FilePath $($ArgumentList -join ' ')' failed with exit code $LASTEXITCODE"
    }
}

function Get-PowerShellFile {
    Get-ChildItem -Path $PSScriptRoot -Recurse -File -Include '*.ps1', '*.psm1', '*.psd1' |
        Where-Object {
            $relative = [IO.Path]::GetRelativePath($PSScriptRoot, $_.FullName)
            -not ($relative.Split([IO.Path]::DirectorySeparatorChar) | Where-Object { $_ -in $ExcludedDirs })
        }
}

function Assert-Module([string] $Name) {
    $minimum = [version] $RequiredModules[$Name]
    $found = Get-Module -ListAvailable -Name $Name | Where-Object Version -GE $minimum | Select-Object -First 1
    if (-not $found) {
        throw "$Name $minimum or later is not installed. Run ./build.ps1 install (or ./init.ps1)."
    }
    Import-Module $found -Force
}

function Invoke-Install {
    Write-Step 'dotnet restore'
    Invoke-Native dotnet @('restore', $Solution)
    foreach ($name in $RequiredModules.Keys) {
        $minimum = $RequiredModules[$name]
        if (Get-Module -ListAvailable -Name $name | Where-Object Version -GE ([version] $minimum)) {
            continue
        }
        Write-Step "Installing PowerShell module $name >= $minimum"
        Install-PSResource -Name $name -Version "[$minimum,)" -Scope CurrentUser -TrustRepository -Quiet
    }
}

function Install-AzureModule {
    foreach ($name in $AzureModules) {
        if (Get-Module -ListAvailable -Name $name) { continue }
        Write-Step "Installing PowerShell module $name"
        Install-PSResource -Name $name -Scope CurrentUser -TrustRepository -Quiet
    }
    Write-Step 'Az modules ready. Sign in yourself: Connect-AzAccount; Set-AzContext -Subscription <dev subscription>'
}

function Invoke-BicepLint {
    $templates = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'infra') -Filter '*.bicep' -File -ErrorAction SilentlyContinue)
    if (-not $templates) { return }
    if (-not (Get-Command bicep -ErrorAction SilentlyContinue)) {
        if ($env:CI) { throw 'bicep is not on PATH (CI must install it).' }
        Write-Warning 'bicep is not on PATH; skipping Bicep lint. Install it: winget install Microsoft.Bicep'
        return
    }
    Write-Step 'bicep lint (warnings are errors)'
    foreach ($template in $templates) {
        $output = & bicep lint $template.FullName 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match '(Warning|Error) ' }
        if ($LASTEXITCODE -ne 0 -or $output) {
            $output | Write-Information -InformationAction Continue
            throw "bicep lint failed for $($template.Name)"
        }
    }
}

function Invoke-Build {
    Write-Step 'dotnet build (warnings are errors)'
    Invoke-Native dotnet @('build', $Solution, '--nologo')
}

function Invoke-Test {
    Write-Step 'dotnet test'
    $testArgs = @('test', '--solution', $Solution, '--no-build')
    if ($Filter) { $testArgs += @('--filter-method', $Filter) }
    Invoke-Native dotnet $testArgs
}

function Invoke-Pester5 {
    Write-Step 'Pester'
    Assert-Module Pester
    $config = New-PesterConfiguration
    $config.Run.Path = Join-Path $PSScriptRoot 'tests/powershell'
    $config.Run.PassThru = $true
    $config.Output.Verbosity = 'Normal'
    $config.TestResult.Enabled = [bool] $env:CI
    $config.TestResult.OutputPath = 'TestResults/pester.xml'
    $result = Invoke-Pester -Configuration $config
    if ($result.FailedCount -gt 0 -or $result.Result -ne 'Passed') {
        throw "Pester: $($result.FailedCount) test(s) failed."
    }
}

function Invoke-Lint {
    Write-Step 'dotnet format --verify-no-changes (whitespace, code style, analyzers)'
    Invoke-Native dotnet @('format', $Solution, '--verify-no-changes', '--verbosity', 'quiet')
    Write-Step 'PSScriptAnalyzer'
    Assert-Module PSScriptAnalyzer
    $issues = Get-PowerShellFile | ForEach-Object {
        Invoke-ScriptAnalyzer -Path $_.FullName -Settings $AnalyzerSettings
    }
    if ($issues) {
        $issues | Format-Table -AutoSize RuleName, Severity, ScriptName, Line, Message | Out-String | Write-Information -InformationAction Continue
        throw "PSScriptAnalyzer found $(@($issues).Count) issue(s)."
    }
    Invoke-BicepLint
}

function Invoke-Format {
    Write-Step 'dotnet format'
    Invoke-Native dotnet @('format', $Solution, '--verbosity', 'quiet')
    Write-Step 'Invoke-Formatter (PowerShell)'
    Assert-Module PSScriptAnalyzer
    foreach ($file in Get-PowerShellFile) {
        $original = Get-Content -LiteralPath $file.FullName -Raw
        if (-not $original) { continue }
        $formatted = Invoke-Formatter -ScriptDefinition $original -Settings $AnalyzerSettings
        if ($formatted -ne $original) {
            Set-Content -LiteralPath $file.FullName -Value $formatted -NoNewline
            Write-Step "formatted $($file.Name)"
        }
    }
}

switch ($Task) {
    'install' { Invoke-Install }
    'install-azure' { Install-AzureModule }
    'build' { Invoke-Build }
    'test' { Invoke-Build; Invoke-Test }
    'pester' { Invoke-Pester5 }
    'lint' { Invoke-Lint }
    'format' { Invoke-Format }
    'check' { Invoke-Lint; Invoke-Build; Invoke-Test; Invoke-Pester5; Write-Step 'check passed' }
    'review' { & (Join-Path $PSScriptRoot 'scripts/Invoke-ClaudeReview.ps1') -Base 'origin/main' }
    'loop' { & (Join-Path $PSScriptRoot 'scripts/Start-UnattendedRun.ps1') -MaxSessions 5 }
    'clean' {
        Get-ChildItem -Path $PSScriptRoot -Recurse -Directory -Include 'bin', 'obj', 'TestResults' |
            Remove-Item -Recurse -Force
    }
    default {
        Get-Help $PSCommandPath -Detailed | Out-String | Write-Information -InformationAction Continue
        Write-Information @'
Tasks:
  install  Restore NuGet packages and install Pester + PSScriptAnalyzer (CurrentUser)
  install-azure  Install Az.Accounts/Resources/ResourceGraph/OperationalInsights/Functions (you still sign in yourself)
  build    dotnet build (warnings are errors)
  test     build, then dotnet test (-Filter '*Name*' for one test)
  pester   PowerShell tests in tests/powershell (includes the hook tests)
  lint     dotnet format --verify-no-changes + PSScriptAnalyzer + bicep lint
  format   dotnet format + Invoke-Formatter on PowerShell files
  check    lint, build, test, pester: the quality gate CI and the Stop hook run
  review   Claude Code review of your branch vs origin/main, written to review.md
  loop     Work through feature_list.json with headless Claude Code (on a branch)
  clean    Delete bin/, obj/ and TestResults/
'@ -InformationAction Continue
    }
}
