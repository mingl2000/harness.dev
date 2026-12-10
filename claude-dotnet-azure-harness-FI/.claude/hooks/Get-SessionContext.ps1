<#
    SessionStart hook: give Claude the repo's current state and your Azure sign-in state.

    Branch, uncommitted changes, recent commits, the tail of claude-progress.txt, open features in
    feature_list.json, the Az PowerShell context you signed in with (Connect-AzAccount: account,
    subscription, which environment, production or not), the environments from
    azure-environments.json, and where the generated Azure map is. Never signs in. Set
    HARNESS_AZURE_CONTEXT=0 to skip the Azure part (it loads Az.Accounts, about a second).
#>
$ErrorActionPreference = 'Stop'
# Az modules write warnings (breaking-change notices); under pwsh -File they would land on stdout.
$WarningPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

function Invoke-Git {
    $out = & git @args 2>$null
    if ($LASTEXITCODE -eq 0) { ($out -join "`n").Trim() } else { '' }
}

try {
    $hookEvent = Read-HookEvent
    $root = Get-HookProjectDir $hookEvent
    Set-Location -LiteralPath $root
    $lines = [System.Collections.Generic.List[string]]::new()
    $branch = Invoke-Git branch --show-current
    $lines.Add("Branch: $(if ($branch) { $branch } else { '(unknown)' })")
    $status = Invoke-Git status --short
    $lines.Add($(if ($status) { "Uncommitted changes:`n$status" } else { 'Working tree clean.' }))
    $log = Invoke-Git log --oneline -5
    if ($log) { $lines.Add("Recent commits:`n$log") }
    if (Test-Path -LiteralPath 'claude-progress.txt') {
        $tail = Get-Content -LiteralPath 'claude-progress.txt' | Where-Object { $_.Trim() -and -not $_.StartsWith('#') } | Select-Object -Last 3
        if ($tail) { $lines.Add("Last progress entries:`n$($tail -join "`n")") }
    }
    if (Test-Path -LiteralPath 'feature_list.json') {
        try {
            $open = @(Get-Content -LiteralPath 'feature_list.json' -Raw | ConvertFrom-Json | Where-Object { -not $_.passes })
            $ids = ($open | Select-Object -First 5 | ForEach-Object { $_.id }) -join ', '
            $lines.Add("feature_list.json: $($open.Count) open ($ids)")
        }
        catch {
            $lines.Add('feature_list.json could not be parsed; fix it before /next-feature.')
        }
    }

    if ($env:HARNESS_AZURE_CONTEXT -ne '0') {
        try {
            Import-Module (Join-Path $root 'tools/AzHarness/AzHarness.psd1') -Force
            $configPath = if ($env:HARNESS_AZURE_CONFIG) { $env:HARNESS_AZURE_CONFIG } else { Join-Path $root 'azure-environments.json' }
            $config = Get-HarnessAzureConfig -Path $configPath
            $environments = @(Get-HarnessEnvironment -Config $config)
            $azure = if ($env:HARNESS_AZURE_CONTEXT_JSON) { $env:HARNESS_AZURE_CONTEXT_JSON | ConvertFrom-Json } else { Get-HarnessAzureContext -Config $config }
            if ($azure.SignedIn) {
                $kind = if ($azure.IsProduction) { 'PRODUCTION: read-only' } elseif ($azure.WriteAllowed) { 'writable after confirmation' } else { 'read-only' }
                $where = if ($azure.Environment) { "environment $($azure.Environment)" } else { 'not a configured environment' }
                $lines.Add("Azure (Az PowerShell): $($azure.Account), subscription '$($azure.SubscriptionName)' ($($azure.SubscriptionId)), $where, $kind. $($azure.Reason)")
            }
            else {
                $lines.Add("Azure: $($azure.Reason) Until then, do Azure work offline (Bicep build/lint, code) and tell the user what needs a sign-in.")
            }
            $described = $environments | Where-Object Configured | ForEach-Object {
                $rule = if ($_.Production) { 'production, read-only' } elseif ($_.AllowWrite) { 'writable after confirmation' } else { 'read-only' }
                "$($_.Name): $($_.ResourceGroup) in '$($_.SubscriptionName)', regions $($_.Regions -join '/'), $rule"
            }
            if ($described) { $lines.Add("Environments (azure-environments.json): $($described -join ' | ')") }
            $unset = @($environments | Where-Object { -not $_.Configured } | ForEach-Object Name)
            if ($unset) {
                $lines.Add("azure-environments.json still has placeholders for: $($unset -join ', '). Ask the user for each subscription and resource group (and the naming prefixes) before Azure work on them.")
            }
            $map = Join-Path $root 'docs/azure/environments.md'
            if (Test-Path -LiteralPath $map) {
                $lines.Add("Azure map: docs/azure/environments.md (generated $((Get-Item -LiteralPath $map).LastWriteTime.ToString('yyyy-MM-dd'))). Read it before exploring Azure; refresh with /discover-azure.")
            }
            elseif (-not $unset) {
                $lines.Add('No Azure map yet: run /discover-azure to inventory the environments.')
            }
        }
        catch {
            $lines.Add("Azure context unavailable: $_")
        }
    }
    Write-HookContext SessionStart ($lines -join "`n")
}
catch {
    [Console]::Error.WriteLine("Get-SessionContext: $_")
}
exit 0
