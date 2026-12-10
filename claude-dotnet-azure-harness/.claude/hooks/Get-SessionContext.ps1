<#
    SessionStart hook: give Claude the repo's current state and your Azure sign-in state.

    Branch, uncommitted changes, recent commits, the tail of claude-progress.txt, open features in
    feature_list.json, and the Az PowerShell context you signed in with (Connect-AzAccount):
    account, subscription, and whether it is production. Never signs in. Set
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
            $azure = if ($env:HARNESS_AZURE_CONTEXT_JSON) { $env:HARNESS_AZURE_CONTEXT_JSON | ConvertFrom-Json } else { Get-HarnessAzureContext }
            if ($azure.SignedIn) {
                $kind = if ($azure.IsProduction) { 'PRODUCTION: read-only' } elseif ($azure.WriteAllowed) { 'non-production' } else { 'read-only' }
                $lines.Add("Azure (Az PowerShell): $($azure.Account), subscription '$($azure.SubscriptionName)' ($($azure.SubscriptionId)), $kind. $($azure.Reason)")
            }
            else {
                $lines.Add("Azure: $($azure.Reason) Until then, do Azure work offline (Bicep build/lint, code) and tell the user what needs a sign-in.")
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
