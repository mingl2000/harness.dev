<#
    SessionStart hook: give Claude the repo's current state and your Azure sign-in state.

    Branch, uncommitted changes, recent commits, the SDLC state (active change, its stage and
    next step, open changes, test lock), the Az PowerShell context you signed in with (Connect-AzAccount: account,
    subscription, which environment, production or not), the environments from
    azure-environments.json, and where the generated Azure map is. Never signs in. Set
    HARNESS_AZURE_CONTEXT=0 to skip the Azure part (it loads Az.Accounts, about a second).
#>
$ErrorActionPreference = 'Stop'
# Az modules write warnings (breaking-change notices); under pwsh -File they would land on stdout.
$WarningPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

function Invoke-Git([string[]] $Arguments) {
    $out = & git @Arguments 2>$null
    if ($LASTEXITCODE -eq 0) { ($out -join "`n").Trim() } else { '' }
}

try {
    $hookEvent = Read-HookEvent
    $root = Get-HookProjectDir $hookEvent
    Set-Location -LiteralPath $root
    $lines = [System.Collections.Generic.List[string]]::new()
    $branch = Invoke-Git -Arguments 'branch', '--show-current'
    $lines.Add("Branch: $(if ($branch) { $branch } else { '(unknown)' })")
    $status = Invoke-Git -Arguments 'status', '--short'
    $lines.Add($(if ($status) { "Uncommitted changes:`n$status" } else { 'Working tree clean.' }))
    $log = Invoke-Git -Arguments 'log', '--oneline', '-5'
    if ($log) { $lines.Add("Recent commits:`n$log") }
    try {
        Import-Module (Join-Path $root 'tools/Sdlc/Sdlc.psd1') -Force
        $config = Get-SdlcConfig -Root $root
        $active = Get-SdlcActiveChange -Root $root -Config $config
        if ($active) {
            $link = if ($active.External) { " (linked: $($active.External))" } else { '' }
            $lines.Add("SDLC: active change $($active.Id) '$($active.Title)' [$($active.Kind)]$link, stage $($active.Stage). Next: $($active.Next) Artifacts: $(Resolve-Path -Relative -LiteralPath $active.Path)")
        }
        elseif ($branch -and $config.exemptBranchPattern -and $branch -match $config.exemptBranchPattern) {
            $lines.Add("SDLC: exempt branch ($branch): small maintenance without change artifacts.")
        }
        else {
            $lines.Add('SDLC: no change in flight on this branch, so src/ and infra/ are gated. New work starts with /intent (bug: /bugfix); continue one with git switch change/<id>-<slug>.')
        }
        $open = @(Get-SdlcChange -Root $root -Config $config | Where-Object { $_.Stage -ne 'maintain' })
        if ($open) { $lines.Add("Open changes: $(($open | Select-Object -First 6 | ForEach-Object { "$($_.Id) $($_.Stage)" }) -join ', ')") }
        $lock = Get-SdlcTestLock -Root $root
        if ($lock) { $lines.Add("Tests are LOCKED for change $($lock.change) (failing test at $($lock.commit)): fix the code, not the test.") }
    }
    catch {
        $lines.Add("SDLC state unavailable: $_")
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
