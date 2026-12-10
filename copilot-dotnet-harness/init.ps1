#Requires -Version 7.4
<#
.SYNOPSIS
    Bring a fresh checkout (or a new worktree) to a runnable, tested state.
.DESCRIPTION
    Every next-feature session runs this first; keep it fast and idempotent.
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
& ./build.ps1 build

# Smoke check: the app runs end to end against a throwaway database.
$db = Join-Path ([IO.Path]::GetTempPath()) "taskapp-smoke-$([guid]::NewGuid().ToString('N')).json"
try {
    dotnet run --project src/TaskApp.Cli --no-build -- --db $db add 'smoke test' -p high | Out-Null
    $listing = dotnet run --project src/TaskApp.Cli --no-build -- --db $db list
    if (-not ($listing -match 'smoke test')) { throw "Smoke check failed: 'taskapp list' did not show the new task." }
}
finally {
    Remove-Item -LiteralPath $db -ErrorAction SilentlyContinue
}

& ./build.ps1 test
Write-Information 'init.ps1: environment ready' -InformationAction Continue
