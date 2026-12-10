<#
    PreToolUse hook (Bash|PowerShell): keep Claude's Azure use inside the rules.

    1. Sign-in belongs to you. Claude may not sign in or out, import or save contexts, or mint
       access tokens (Connect-AzAccount, az login, azd auth login, Get-AzAccessToken ...): deny,
       with a note telling Claude to ask you to run Connect-AzAccount yourself.
    2. Switching subscription (Set-AzContext, az account set) asks you first.
    3. Azure writes (New-/Set-/Remove-Az*, az ... create/delete, azd up, func publish,
       scripts/Deploy-Infra.ps1, terraform apply ...) are checked against your current Az
       PowerShell context and azure-guard.json:
         production subscription or production-looking target -> deny
         not signed in, or subscription not in allowedWriteSubscriptionIds -> deny
         otherwise -> ask (you get a prompt, even in auto or acceptEdits mode)
       What-if and -WhatIf runs are read-only and pass through.
    Reads (Get-Az*, az ... show/list, what-if) are not touched.
    Every error path prints nothing and exits 0, so a hook bug never blocks all shell commands.
#>
$ErrorActionPreference = 'Stop'
# Az modules write warnings (breaking-change notices); under pwsh -File they would land on stdout.
$WarningPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

$SignIn = '(?i)\b(Connect|Disconnect|Login|Logout|Add)-AzAccount\b|\b(Clear|Save|Import)-AzContext\b|' +
    '\bEnable-AzContextAutosave\b|\bGet-AzAccessToken\b|\baz\s+(login|logout)\b|\baz\s+account\s+(get-access-token|clear)\b|' +
    '\bazd\s+auth\s+(login|logout|token)\b|\bConnect-(MgGraph|AzureAD|ExchangeOnline)\b'
# Checked per statement, at its start, so a commit message that mentions Set-AzContext passes.
$ContextSwitch = '(?i)^\s*(\$\w+\s*=\s*)?(Set-AzContext|Select-AzContext|Select-AzSubscription|Rename-AzContext)\b|^\s*az(\.cmd)?\s+account\s+set\b'
$PsWrite = '(?i)\b(New|Set|Remove|Update|Publish|Start|Stop|Restart|Reset|Move|Add|Register|Unregister|Grant|Revoke|Enable|Disable|Import|Restore|Suspend|Resume|Sync|Clear|Lock|Unlock|Switch|Invoke)-Az(?!Context\b|Subscription\b)[A-Za-z]+\b'
$PsReadInvoke = '(?i)\bInvoke-Az(OperationalInsightsQuery|ResourceGraphQuery)\b|\bInvoke-AzRestMethod\b(?![^\n;|]*-Method\s+(Put|Post|Patch|Delete))'
$CliWrite = '(?i)^\s*(&\s*)?az(\.cmd)?\s+(?!account\s+set\b)(?!.*\bwhat-if\b).*\b(create|delete|update|set|remove|add|deploy|start|stop|restart|purge|import|assign|upload|publish|swap|scale|invoke|run-command|reset|rotate|regenerate|renew|enable|disable|apply|sync|move|lock|unlock|cancel)\b'
$CliRestWrite = '(?i)^\s*az\s+rest\b.*(--method|-m)\s+(put|post|patch|delete)\b'
$OtherWrite = '(?i)\bazd\s+(up|deploy|provision|down)\b|\bfunc\s+azure\s+functionapp\s+publish\b|\bDeploy-Infra(\.ps1)?\b|\bterraform\s+(apply|destroy|import)\b|\bpulumi\s+(up|destroy)\b'
$WhatIf = '(?i)\s-WhatIf\b(?!:\s*\$false)'

function Get-CommandSegment([string] $Command) {
    # Statements and pipeline stages, so "Remove-AzX; Get-AzY -WhatIf" can't hide the write.
    $Command -split '\r?\n|;|&&|\|\||\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
}

function Test-AzureWrite([string] $Segment) {
    if ($Segment -match $ContextSwitch) { return $false }   # asked about separately
    if ($Segment -match $OtherWrite) { return $true }
    if ($Segment -match $CliRestWrite) { return $true }
    if ($Segment -match $CliWrite) { return $true }
    if ($Segment -match $PsWrite -and $Segment -notmatch $PsReadInvoke) {
        return -not ($Segment -match $WhatIf)
    }
    if ($Segment -match '(?i)\bInvoke-AzRestMethod\b' -and $Segment -match '(?i)-Method\s+(Put|Post|Patch|Delete)') { return $true }
    return $false
}

function Get-TargetToken([string] $Command) {
    # Words that could name a subscription, resource group or resource.
    [regex]::Matches($Command, '[\w.\-/]+') | ForEach-Object { $_.Value.Trim('/') } | Where-Object { $_.Length -gt 2 }
}

function Get-SubscriptionArgument([string] $Command) {
    [regex]::Matches($Command, '(?i)(?:-Subscription(?:Id|Name)?|--subscription)[\s=:]+["'']?([^"''\s;|]+)') |
        ForEach-Object { $_.Groups[1].Value }
}

try {
    $hookEvent = Read-HookEvent
    $command = Get-HookShellCommand $hookEvent
    if (-not $command) { exit 0 }

    if ($command -match $SignIn) {
        Write-PreToolUseDecision deny ("Azure sign-in, sign-out and access tokens are the user's job (corporate login). " +
            'Do not run this. If Azure access is missing or expired, stop and ask the user to run Connect-AzAccount ' +
            '(and Set-AzContext -Subscription <dev subscription>) in their own PowerShell window, then retry.')
        exit 0
    }

    $writes = @(Get-CommandSegment $command | Where-Object { Test-AzureWrite $_ })
    if ($writes.Count -eq 0) {
        if (@(Get-CommandSegment $command | Where-Object { $_ -match $ContextSwitch }).Count -gt 0) {
            Write-PreToolUseDecision ask 'Switching the Azure subscription changes what every later command touches. Confirm the target.'
        }
        exit 0
    }

    Import-Module (Join-Path $PSScriptRoot '../../tools/AzHarness/AzHarness.psd1') -Force
    $guard = Get-HarnessAzureGuard -Path $(if ($env:HARNESS_AZURE_GUARD) { $env:HARNESS_AZURE_GUARD } else { Join-Path (Get-HookProjectDir $hookEvent) 'azure-guard.json' })
    $summary = ($writes | Select-Object -First 3 | ForEach-Object { if ($_.Length -gt 120) { $_.Substring(0, 120) + '...' } else { $_ } }) -join ' | '

    # Production named in the command itself (resource names, --subscription) is denied without
    # looking at the context: the command may target another subscription than the current one.
    $namedProd = (Test-HarnessProductionTarget -ResourceName @(Get-TargetToken $command) -Guard $guard) -or
        @(Get-SubscriptionArgument $command | Where-Object { Test-HarnessProductionTarget -SubscriptionName $_ -SubscriptionId $_ -Guard $guard }).Count -gt 0
    if ($namedProd) {
        Write-PreToolUseDecision deny "This Azure write names a production target (azure-guard.json): $summary. Production changes go through the release pipeline, never from Claude. Prepare the change (Bicep + what-if) and hand it to the user."
        exit 0
    }

    $context = if ($env:HARNESS_AZURE_CONTEXT_JSON) {
        # Tests (and unusual setups) can supply the context instead of reading Az PowerShell.
        $env:HARNESS_AZURE_CONTEXT_JSON | ConvertFrom-Json
    }
    else {
        Get-HarnessAzureContext -Guard $guard
    }
    if (-not $context.SignedIn -or -not $context.WriteAllowed) {
        Write-PreToolUseDecision deny "Azure write blocked: $($context.Reason) Command: $summary"
        exit 0
    }
    Write-PreToolUseDecision ask "Azure write in non-production subscription '$($context.SubscriptionName)' as $($context.Account): $summary"
}
catch {
    [Console]::Error.WriteLine("Guard-Azure: $_")
}
exit 0
