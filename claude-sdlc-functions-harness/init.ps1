#Requires -Version 7.4
<#
.SYNOPSIS
    Bring a fresh checkout (or a new worktree) to a runnable, tested state.
.DESCRIPTION
    Every new session or worktree can run this first; keep it fast and idempotent.
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Set-Location -LiteralPath $PSScriptRoot

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw 'The .NET SDK is not installed. Install the version in global.json: https://dot.net'
}
& ./build.ps1 install
# Functions local settings are git-ignored; start from the sample.
$localSettings = 'src/TaskApp.Functions/local.settings.json'
if (-not (Test-Path -LiteralPath $localSettings)) {
    Copy-Item -LiteralPath 'src/TaskApp.Functions/local.settings.sample.json' -Destination $localSettings
}
& ./build.ps1 build

& ./build.ps1 test

# Azure is optional for building and testing. Report the sign-in state; never sign in here.
Import-Module ./tools/AzHarness/AzHarness.psd1 -Force
$azure = Get-HarnessAzureContext
$azureNote = if ($azure.SignedIn) { "Azure: $($azure.Account) on '$($azure.SubscriptionName)'. $($azure.Reason)" } else { "Azure: $($azure.Reason)" }
Write-Information $azureNote -InformationAction Continue
Import-Module ./tools/Sdlc/Sdlc.psd1 -Force
$open = @(Get-SdlcChange | Where-Object Stage -NE 'maintain')
Write-Information "SDLC: $($open.Count) open change(s). ./sdlc.ps1 status for details." -InformationAction Continue
Write-Information 'init.ps1: environment ready' -InformationAction Continue
