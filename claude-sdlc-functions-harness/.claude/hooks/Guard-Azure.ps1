<#
    PreToolUse hook (Bash|PowerShell): keep Claude's Azure use inside the rules.

    Rules come from azure-environments.json (environments, production, allowWrite, naming):
    1. Sign-in belongs to you. Claude may not sign in or out, import or save contexts, or mint
       access tokens (Connect-AzAccount, az login, azd auth login, Get-AzAccessToken ...): deny,
       telling Claude to ask you to run Connect-AzAccount yourself.
    2. Platform-owned changes are denied: role assignments and definitions, resource groups,
       subscription / management group / tenant deployments, policy and locks. Other teams own
       them and Contributor on a resource group can't do them anyway; Claude prepares a request.
    3. Switching subscription (Set-AzContext, az account set) asks you first.
    4. Azure writes (New-/Set-/Remove-Az*, az ... create/delete, azd up, func publish,
       scripts/Deploy-Infra.ps1, terraform apply ...):
         names a production subscription, resource group or production-looking resource -> deny
         names the resource group of an environment with allowWrite = false -> deny
         Deploy-Infra.ps1 -Environment X -> X decides (production / read-only / unconfigured: deny)
         otherwise the current Az context decides: production, unknown subscription, read-only
         environment or not signed in -> deny; an allowWrite environment -> ask
       What-if and -WhatIf runs are read-only and pass through.
    5. The production gate: Claude never starts a pipeline run that deploys to a production or
       read-only environment (gh workflow run / gh api .../dispatches naming UAT or PRD, or any
       environment with allowWrite = false): deny. Other pipeline runs ask.
    Reads (Get-Az*, Search-AzGraph, az ... show/list, what-if) are not touched.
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
$PlatformOwned = '(?i)\b(New|Set|Remove|Update)-Az(RoleAssignment|RoleDefinition|ResourceGroup|PolicyAssignment|PolicyDefinition|PolicySetDefinition|ResourceLock|Deployment|SubscriptionDeployment|ManagementGroupDeployment|TenantDeployment|ManagementGroup|Subscription)\b|' +
'\baz\s+(role\s+(assignment|definition)\s+(create|delete|update)|group\s+(create|delete|update)|deployment\s+(sub|mg|tenant)\s+create|policy\s+\S+\s+(create|delete|update)|lock\s+(create|delete)|account\s+management-group)\b'
# Checked per statement, at its start, so a commit message that mentions Set-AzContext passes.
$ContextSwitch = '(?i)^\s*(\$\w+\s*=\s*)?(Set-AzContext|Select-AzContext|Select-AzSubscription|Rename-AzContext)\b|^\s*az(\.cmd)?\s+account\s+set\b'
$PsWrite = '(?i)\b(New|Set|Remove|Update|Publish|Start|Stop|Restart|Reset|Move|Add|Register|Unregister|Grant|Revoke|Enable|Disable|Import|Restore|Suspend|Resume|Sync|Clear|Lock|Unlock|Switch|Invoke)-Az(?!Context\b|Subscription\b)[A-Za-z]+\b'
$PsReadInvoke = '(?i)\bInvoke-Az(OperationalInsightsQuery|ResourceGraphQuery)\b|\bInvoke-AzRestMethod\b(?![^\n;|]*-Method\s+(Put|Post|Patch|Delete))'
$CliWrite = '(?i)^\s*(&\s*)?az(\.cmd)?\s+(?!account\s+set\b)(?!.*\bwhat-if\b).*\b(create|delete|update|set|remove|add|deploy|start|stop|restart|purge|import|assign|upload|publish|swap|scale|invoke|run-command|reset|rotate|regenerate|renew|enable|disable|apply|sync|move|lock|unlock|cancel)\b'
$CliRestWrite = '(?i)^\s*az\s+rest\b.*(--method|-m)\s+(put|post|patch|delete)\b'
$OtherWrite = '(?i)\bazd\s+(up|deploy|provision|down)\b|\bfunc\s+azure\s+functionapp\s+publish\b|\bDeploy-Infra(\.ps1)?\b|\bterraform\s+(apply|destroy|import)\b|\bpulumi\s+(up|destroy)\b'
$WhatIf = '(?i)\s-WhatIf\b(?!:\s*\$false)'
$PipelineRun = '(?i)\bgh\s+(workflow\s+run|api\b[^\n;|]*/dispatches\b)'
$OurDeploy = '(?i)\bDeploy-Infra(\.ps1)?\b[^\n;|]*-Environment[\s:]+[''"]?(?<env>[\w-]+)'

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
    [regex]::Matches($Command, '[\w.\-/()]+') | ForEach-Object { $_.Value.Trim('/') } | Where-Object { $_.Length -gt 2 } |
        ForEach-Object { $_; $_ -split '/' } | Where-Object { $_ } | Sort-Object -Unique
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
            '(and Set-AzContext -Subscription <DEV subscription>) in their own PowerShell window, then retry.')
        exit 0
    }
    if ($command -match $PlatformOwned) {
        Write-PreToolUseDecision deny ('Role assignments, resource groups, policy, locks and subscription-level deployments are owned by other teams ' +
            '(and Contributor on a resource group cannot do them). Do not run this. Write up the request instead: what, where (subscription, ' +
            'resource group, scope), why, and the exact role or resource, for the user to send to the owning team.')
        exit 0
    }

    if ($command -match $PipelineRun) {
        Import-Module (Join-Path $PSScriptRoot '../../tools/AzHarness/AzHarness.psd1') -Force
        $configPath = if ($env:HARNESS_AZURE_CONFIG) { $env:HARNESS_AZURE_CONFIG } else { Join-Path (Get-HookProjectDir $hookEvent) 'azure-environments.json' }
        $gated = @(Get-HarnessEnvironment -Config (Get-HarnessAzureConfig -Path $configPath) | Where-Object { $_.Production -or -not $_.AllowWrite })
        $named = $gated | Where-Object { $command -match "(?i)(=|\s)[`"']?$([regex]::Escape($_.Name))\b" } | Select-Object -First 1
        if ($named) {
            Write-PreToolUseDecision deny "The agent works up to the production gate and nothing past it: $($named.Name) deploys are started and approved by humans in GitHub Actions (environment protection rules)."
        }
        else {
            Write-PreToolUseDecision ask 'Start a GitHub Actions workflow run? Check the workflow and its inputs.'
        }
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
    $configPath = if ($env:HARNESS_AZURE_CONFIG) { $env:HARNESS_AZURE_CONFIG } else { Join-Path (Get-HookProjectDir $hookEvent) 'azure-environments.json' }
    $config = Get-HarnessAzureConfig -Path $configPath
    $environments = @(Get-HarnessEnvironment -Config $config)
    $summary = ($writes | Select-Object -First 3 | ForEach-Object { if ($_.Length -gt 120) { $_.Substring(0, 120) + '...' } else { $_ } }) -join ' | '
    $tokens = @(Get-TargetToken $command)

    # Production named in the command itself: denied whatever the current context is.
    $namedProd = (Test-HarnessProductionTarget -ResourceName $tokens -Config $config) -or
    @(Get-SubscriptionArgument $command | Where-Object { Test-HarnessProductionTarget -SubscriptionName $_ -SubscriptionId $_ -Config $config }).Count -gt 0
    if ($namedProd) {
        Write-PreToolUseDecision deny "This Azure write names a production target (azure-environments.json): $summary. Production changes go through the release pipeline, never from Claude. Prepare the change (Bicep + what-if) and hand it to the user."
        exit 0
    }
    $readOnlyGroup = $environments | Where-Object { $_.Configured -and -not $_.AllowWrite -and $tokens -contains $_.ResourceGroup } | Select-Object -First 1
    if ($readOnlyGroup) {
        Write-PreToolUseDecision deny "This Azure write targets $($readOnlyGroup.Name)'s resource group $($readOnlyGroup.ResourceGroup), which is read-only for Claude (allowWrite = false): $summary"
        exit 0
    }

    # Our deploy script names its environment: that environment decides, not the current context.
    $deploy = [regex]::Match($command, $OurDeploy)
    if ($deploy.Success) {
        $name = $deploy.Groups['env'].Value
        $target = $environments | Where-Object Name -EQ $name | Select-Object -First 1
        if (-not $target) {
            Write-PreToolUseDecision deny "Unknown environment '$name'. Configured: $(($environments.Name) -join ', ')."
        }
        elseif ($target.Production -or -not $target.AllowWrite) {
            Write-PreToolUseDecision deny "$($target.Name) is read-only for Claude (production or allowWrite = false). Run /bicep-whatif $($target.Name) and hand the result to the user; deploys there go through the pipeline."
        }
        elseif (-not $target.Configured) {
            Write-PreToolUseDecision deny "$($target.Name) is not configured: fill in azure-environments.json first."
        }
        else {
            Write-PreToolUseDecision ask "Deploy infra/main.bicep to $($target.Name): resource group $($target.ResourceGroup) in '$($target.SubscriptionName)'."
        }
        exit 0
    }

    $context = if ($env:HARNESS_AZURE_CONTEXT_JSON) {
        # Tests (and unusual setups) can supply the context instead of reading Az PowerShell.
        $env:HARNESS_AZURE_CONTEXT_JSON | ConvertFrom-Json
    }
    else {
        Get-HarnessAzureContext -Config $config
    }
    if (-not $context.SignedIn -or -not $context.WriteAllowed) {
        Write-PreToolUseDecision deny "Azure write blocked: $($context.Reason) Command: $summary"
        exit 0
    }
    Write-PreToolUseDecision ask "Azure write in $($context.Environment) ('$($context.SubscriptionName)') as $($context.Account): $summary"
}
catch {
    [Console]::Error.WriteLine("Guard-Azure: $_")
}
exit 0
