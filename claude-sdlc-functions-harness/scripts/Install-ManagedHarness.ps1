#Requires -Version 7.4
<#
.SYNOPSIS
    For IT / the platform team: install the harness guardrails as Claude Code managed settings
    on a machine, so no repository or user setting can switch them off.
.DESCRIPTION
    Copies the hooks (.claude/hooks) and the modules they load (tools/AzHarness, tools/Sdlc) to
    <Destination>/harness, and writes <Destination>/managed-settings.json from
    managed-settings/managed-settings.<windows|linux>.json with the hook paths filled in.
    The hooks still read each repository's azure-environments.json and sdlc/config.json
    (protected by CODEOWNERS). Run elevated; review the JSON first. -WhatIf shows the plan.
    Destination defaults: Windows C:\Program Files\ClaudeCode, Linux/WSL /etc/claude-code,
    macOS /Library/Application Support/ClaudeCode.
.EXAMPLE
    ./scripts/Install-ManagedHarness.ps1 -WhatIf
.EXAMPLE
    ./scripts/Install-ManagedHarness.ps1 -Destination C:\Temp\cc-test -Variant windows
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $Destination,
    [ValidateSet('windows', 'linux')] [string] $Variant
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repo = Join-Path $PSScriptRoot '..'
if (-not $Variant) { $Variant = if ($IsWindows) { 'windows' } else { 'linux' } }
if (-not $Destination) {
    $Destination = if ($IsWindows) { 'C:\Program Files\ClaudeCode' } elseif ($IsMacOS) { '/Library/Application Support/ClaudeCode' } else { '/etc/claude-code' }
}
$harness = Join-Path $Destination 'harness'
$template = Get-Content -LiteralPath (Join-Path $repo "managed-settings/managed-settings.$Variant.json") -Raw
$settings = $template.Replace('{{HARNESS_DIR}}', $harness.Replace('\', '/'))
$null = $settings | ConvertFrom-Json   # fail before copying anything if the JSON is broken

if ($PSCmdlet.ShouldProcess($harness, 'Copy hooks and modules')) {
    foreach ($part in '.claude/hooks', 'tools/AzHarness', 'tools/Sdlc') {
        $target = Join-Path $harness $part
        New-Item -ItemType Directory -Path $target -Force | Out-Null
        Copy-Item -Path (Join-Path $repo "$part/*") -Destination $target -Recurse -Force
    }
}
$file = Join-Path $Destination 'managed-settings.json'
if ($PSCmdlet.ShouldProcess($file, 'Write managed settings')) {
    Set-Content -LiteralPath $file -Value $settings -Encoding utf8NoBOM
    Write-Information "Wrote $file. Check it in Claude Code with /status (Setting sources)." -InformationAction Continue
}
