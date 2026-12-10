Set-StrictMode -Version Latest

# Sign-in rule for the whole harness: YOU sign in (Connect-AzAccount, corporate login); scripts,
# hooks and Claude only read the context you left behind. Nothing in this module calls
# Connect-AzAccount, Set-AzContext or az login.

$script:SignInHelp = 'Not signed in to Azure. In your own PowerShell window run: Connect-AzAccount (then Set-AzContext -Subscription <dev subscription>). Claude must not sign in for you.'

# CAF-style abbreviations used by Get-HarnessResourceName. Add the ones you use.
$script:Abbreviation = @{
    ResourceGroup   = 'rg'
    FunctionApp     = 'func'
    AppServicePlan  = 'asp'
    AppInsights     = 'appi'
    LogAnalytics    = 'log'
    StorageAccount  = 'st'
    KeyVault        = 'kv'
    ManagedIdentity = 'id'
}

# Short region codes for names; anything else is used as is.
$script:RegionCode = @{
    eastus = 'eus'; eastus2 = 'eus2'; westus2 = 'wus2'; westus3 = 'wus3'; centralus = 'cus'
    northeurope = 'neu'; westeurope = 'weu'; uksouth = 'uks'; australiaeast = 'aue'
    southeastasia = 'sea'; japaneast = 'jpe'; canadacentral = 'cac'
}

function Get-HarnessAzureGuard {
    <#
    .SYNOPSIS
        Reads azure-guard.json (production patterns, allowed write subscriptions, workload name).
    .PARAMETER Path
        Defaults to $env:HARNESS_AZURE_GUARD, then azure-guard.json at the repo root.
    .EXAMPLE
        (Get-HarnessAzureGuard).productionSubscriptionPatterns
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string] $Path = $(if ($env:HARNESS_AZURE_GUARD) { $env:HARNESS_AZURE_GUARD } else { Join-Path $PSScriptRoot '../../azure-guard.json' })
    )
    $defaults = [ordered]@{
        productionSubscriptionPatterns = @('*prod*', '*prd*', '*production*')
        productionSubscriptionIds      = @()
        allowedWriteSubscriptionIds    = @()
        productionResourcePatterns     = @('*-prod-*', '*-prd-*')
        workload                       = 'app'
        defaultLocation                = 'eastus2'
    }
    if (Test-Path -LiteralPath $Path) {
        $fromFile = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable
        foreach ($key in @($defaults.Keys)) {
            if ($fromFile.ContainsKey($key) -and $null -ne $fromFile[$key]) { $defaults[$key] = $fromFile[$key] }
        }
    }
    foreach ($key in 'productionSubscriptionPatterns', 'productionSubscriptionIds', 'allowedWriteSubscriptionIds', 'productionResourcePatterns') {
        $defaults[$key] = [string[]] @($defaults[$key] | Where-Object { $_ })
    }
    [pscustomobject] $defaults
}

function Get-HarnessAzureContext {
    <#
    .SYNOPSIS
        Describes the current Az PowerShell context without changing it or signing in.
    .DESCRIPTION
        Uses Get-AzContext, which reads the context Connect-AzAccount saved (context autosave is
        on by default, so a new pwsh process sees your sign-in). Returns SignedIn = $false when
        Az.Accounts is missing or nobody is signed in.
    .EXAMPLE
        Get-HarnessAzureContext | Format-List
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [pscustomobject] $Guard = (Get-HarnessAzureGuard)
    )
    $result = [ordered]@{
        SignedIn         = $false
        Account          = $null
        TenantId         = $null
        SubscriptionId   = $null
        SubscriptionName = $null
        IsProduction     = $false
        WriteAllowed     = $false
        Reason           = $script:SignInHelp
    }
    if (-not (Get-Command Get-AzContext -ErrorAction SilentlyContinue)) {
        if (-not (Get-Module -ListAvailable Az.Accounts)) {
            $result.Reason = 'Az PowerShell (Az.Accounts) is not installed: run ./build.ps1 install-azure, then Connect-AzAccount yourself.'
            return [pscustomobject] $result
        }
        Import-Module Az.Accounts -ErrorAction Stop -Verbose:$false
    }
    $context = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $context -or -not $context.Account) {
        return [pscustomobject] $result
    }
    $result.SignedIn = $true
    $result.Account = [string] $context.Account.Id
    $result.TenantId = [string] $context.Tenant.Id
    if ($context.Subscription) {
        $result.SubscriptionId = [string] $context.Subscription.Id
        $result.SubscriptionName = [string] $context.Subscription.Name
    }
    $result.IsProduction = Test-HarnessProductionTarget -SubscriptionId $result.SubscriptionId -SubscriptionName $result.SubscriptionName -Guard $Guard
    $allowed = @($Guard.allowedWriteSubscriptionIds)
    if (-not $result.SubscriptionId) {
        $result.Reason = 'Signed in, but no subscription is selected. Run Set-AzContext -Subscription <dev subscription> yourself.'
    }
    elseif ($result.IsProduction) {
        $result.Reason = "Subscription '$($result.SubscriptionName)' is production (azure-guard.json). Read-only work only; production changes go through the pipeline."
    }
    elseif ($allowed.Count -gt 0 -and $result.SubscriptionId -notin $allowed) {
        $result.Reason = "Subscription '$($result.SubscriptionName)' is not in allowedWriteSubscriptionIds (azure-guard.json). Read-only work only."
    }
    else {
        $result.WriteAllowed = $true
        $result.Reason = "Non-production subscription '$($result.SubscriptionName)'. Writes still need your confirmation."
    }
    [pscustomobject] $result
}

function Test-HarnessProductionTarget {
    <#
    .SYNOPSIS
        True when a subscription, resource group or resource name matches the production rules in azure-guard.json.
    .EXAMPLE
        Test-HarnessProductionTarget -SubscriptionName 'Contoso-Prod'
    .EXAMPLE
        Test-HarnessProductionTarget -ResourceName 'rg-taskapp-prod-eus2'
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string] $SubscriptionId,
        [string] $SubscriptionName,
        [string[]] $ResourceName = @(),
        [pscustomobject] $Guard = (Get-HarnessAzureGuard)
    )
    if ($SubscriptionId -and ($SubscriptionId -in @($Guard.productionSubscriptionIds))) { return $true }
    if ($SubscriptionName) {
        foreach ($pattern in $Guard.productionSubscriptionPatterns) {
            if ($SubscriptionName -like $pattern) { return $true }
        }
    }
    foreach ($name in $ResourceName | Where-Object { $_ }) {
        foreach ($pattern in $Guard.productionResourcePatterns) {
            if ($name -like $pattern) { return $true }
        }
    }
    return $false
}

function Assert-HarnessAzureContext {
    <#
    .SYNOPSIS
        Throws with sign-in guidance unless you are signed in; with -ForWrite, also unless writes are allowed.
    .DESCRIPTION
        Call this at the top of any script that talks to Azure. It never signs in: when there is
        no context it tells the human to run Connect-AzAccount.
    .EXAMPLE
        $ctx = Assert-HarnessAzureContext            # read-only work, production allowed
    .EXAMPLE
        $ctx = Assert-HarnessAzureContext -ForWrite  # deployments: non-production only
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch] $ForWrite,
        [pscustomobject] $Context = (Get-HarnessAzureContext)
    )
    if (-not $Context.SignedIn -or -not $Context.SubscriptionId) { throw $Context.Reason }
    if ($ForWrite -and -not $Context.WriteAllowed) { throw $Context.Reason }
    $Context
}

function Get-HarnessResourceName {
    <#
    .SYNOPSIS
        Builds a resource name from the naming convention: <abbr>-<workload>-<env>-<region>[-<instance>].
    .DESCRIPTION
        Storage accounts drop the dashes and are lower case, max 24 characters. Key vaults are
        capped at 24 characters. Infra Bicep uses the same convention (infra/main.bicep).
    .EXAMPLE
        Get-HarnessResourceName -Type FunctionApp -Environment dev   # func-taskapp-dev-eus2
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateScript({ $script:Abbreviation.ContainsKey($_) })]
        [string] $Type,
        [Parameter(Mandatory)]
        [ValidateSet('dev', 'test', 'stage', 'prod')]
        [string] $Environment,
        [string] $Workload = (Get-HarnessAzureGuard).workload,
        [string] $Location = (Get-HarnessAzureGuard).defaultLocation,
        [ValidatePattern('^\d{0,3}$')]
        [string] $Instance = ''
    )
    $region = if ($script:RegionCode.ContainsKey($Location)) { $script:RegionCode[$Location] } else { $Location }
    $parts = @($script:Abbreviation[$Type], $Workload, $Environment, $region, $Instance) | Where-Object { $_ }
    switch ($Type) {
        'StorageAccount' {
            $name = (-join $parts).ToLowerInvariant() -replace '[^a-z0-9]', ''
            return $name.Substring(0, [Math]::Min(24, $name.Length))
        }
        'KeyVault' {
            $name = ($parts -join '-').ToLowerInvariant()
            return $name.Substring(0, [Math]::Min(24, $name.Length)).TrimEnd('-')
        }
        default { return ($parts -join '-').ToLowerInvariant() }
    }
}

$exported = @('Get-HarnessAzureGuard', 'Get-HarnessAzureContext', 'Test-HarnessProductionTarget', 'Assert-HarnessAzureContext', 'Get-HarnessResourceName')
Export-ModuleMember -Function $exported
