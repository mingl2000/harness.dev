Set-StrictMode -Version Latest

# Sign-in rule for the whole harness: YOU sign in (Connect-AzAccount, corporate login); scripts,
# hooks and Claude only read the context you left behind. Nothing here calls Connect-AzAccount
# or az login. Invoke-HarnessInEnvironment switches subscription for one script block with
# -Scope Process and always switches back; your saved default context is never changed.
#
# Everything is driven by azure-environments.json: environments (DEV/SIT/UAT/PRD -> subscription,
# resource group, regions, production, allowWrite) and the naming convention.

$script:SignInHelp = 'Not signed in to Azure. In your own PowerShell window run: Connect-AzAccount (then Set-AzContext -Subscription <DEV subscription>). Claude must not sign in for you.'

function Test-Placeholder([object] $Value) {
    $text = [string] $Value
    return (-not $text) -or ($text -match '^<.*>$')
}

function Get-HarnessAzureConfig {
    <#
    .SYNOPSIS
        Reads azure-environments.json (environments, naming convention).
    .PARAMETER Path
        Defaults to $env:HARNESS_AZURE_CONFIG, then azure-environments.json at the repo root.
    .EXAMPLE
        (Get-HarnessAzureConfig).naming.pattern
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [string] $Path = $(if ($env:HARNESS_AZURE_CONFIG) { $env:HARNESS_AZURE_CONFIG } else { Join-Path $PSScriptRoot '../../azure-environments.json' })
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Azure config not found: $Path. Copy azure-environments.json from the template and fill it in."
    }
    $config = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable
    foreach ($key in 'naming', 'environments') {
        if (-not $config.ContainsKey($key)) { throw "$Path has no '$key' section." }
    }
    if (-not $config.ContainsKey('extraProductionPatterns')) { $config['extraProductionPatterns'] = @() }
    if (-not $config.naming.ContainsKey('patternOverrides')) { $config.naming['patternOverrides'] = @{} }
    if (-not $config.naming.ContainsKey('regionCodes')) { $config.naming['regionCodes'] = @{} }
    return $config
}

function Get-HarnessEnvironment {
    <#
    .SYNOPSIS
        Lists the configured environments (or one by name) with their subscription, resource group and rules.
    .DESCRIPTION
        Configured is False while the subscription id or resource group is still a <placeholder>.
    .EXAMPLE
        Get-HarnessEnvironment | Format-Table Name, SubscriptionName, ResourceGroup, Regions, Production, AllowWrite
    .EXAMPLE
        Get-HarnessEnvironment -Name DEV
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [string] $Name,
        [hashtable] $Config = (Get-HarnessAzureConfig)
    )
    $names = if ($Name) { @($Name) } else { @($Config.environments.Keys | Sort-Object) }
    foreach ($envName in $names) {
        $match = $Config.environments.Keys | Where-Object { $_ -eq $envName } | Select-Object -First 1
        if (-not $match) {
            throw "Unknown environment '$envName'. Configured: $(($Config.environments.Keys | Sort-Object) -join ', ')"
        }
        $e = $Config.environments[$match]
        [pscustomobject]@{
            Name             = $match
            Code             = [string] $e.code
            SubscriptionId   = [string] $e.subscriptionId
            SubscriptionName = [string] $e.subscriptionName
            ResourceGroup    = [string] $e.resourceGroup
            Regions          = [string[]] @($e.regions)
            Production       = [bool] $e.production
            AllowWrite       = [bool] $e.allowWrite -and -not [bool] $e.production
            Configured       = -not ((Test-Placeholder $e.subscriptionId) -or (Test-Placeholder $e.resourceGroup))
        }
    }
}

function Get-HarnessRegionCode {
    <#
    .SYNOPSIS
        Maps an Azure location (eastus2) to the region code used in names (eus2).
    .EXAMPLE
        Get-HarnessRegionCode -Location eastus2
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string] $Location,
        [hashtable] $Config = (Get-HarnessAzureConfig)
    )
    $key = $Location.ToLowerInvariant() -replace '\s', ''
    if ($Config.naming.regionCodes.ContainsKey($key)) { return [string] $Config.naming.regionCodes[$key] }
    return $key
}

function Get-HarnessResourceName {
    <#
    .SYNOPSIS
        Builds a resource name from the naming convention in azure-environments.json.
    .DESCRIPTION
        naming.pattern (default {prefix}{region}-{env}) with the prefix of the resource type, the
        region code of the location and the environment code. patternOverrides change the pattern
        per type (storage accounts can't have dashes). Infra Bicep uses the same file.
    .EXAMPLE
        Get-HarnessResourceName -ResourceType functionApp -Environment DEV -Location eastus2
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string] $ResourceType,
        [Parameter(Mandatory)] [string] $Environment,
        [Parameter(Mandatory)] [string] $Location,
        [hashtable] $Config = (Get-HarnessAzureConfig)
    )
    if (-not $Config.naming.resourceTypes.ContainsKey($ResourceType)) {
        throw "Unknown resource type '$ResourceType'. Configured: $(($Config.naming.resourceTypes.Keys | Sort-Object) -join ', ')"
    }
    $environmentInfo = Get-HarnessEnvironment -Name $Environment -Config $Config
    $pattern = if ($Config.naming.patternOverrides.ContainsKey($ResourceType)) { $Config.naming.patternOverrides[$ResourceType] } else { $Config.naming.pattern }
    $name = $pattern.Replace('{prefix}', [string] $Config.naming.resourceTypes[$ResourceType].prefix).
    Replace('{region}', (Get-HarnessRegionCode -Location $Location -Config $Config)).
    Replace('{env}', $environmentInfo.Code).
    Replace('{workload}', [string] $Config.workload)
    if ($Config.naming.lowerCase) { $name = $name.ToLowerInvariant() }
    return $name
}

function ConvertFrom-HarnessResourceName {
    <#
    .SYNOPSIS
        Parses a resource name back into resource type, region and environment using the naming convention.
    .DESCRIPTION
        Returns $null when the name doesn't follow the convention. Used by discovery to line up the
        same resource across environments.
    .EXAMPLE
        ConvertFrom-HarnessResourceName -Name 'func-orderseus2-dev'
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [string] $Name,
        [string] $Type,
        [hashtable] $Config = (Get-HarnessAzureConfig)
    )
    $envByCode = @{}
    foreach ($e in Get-HarnessEnvironment -Config $Config) { $envByCode[$e.Code.ToLowerInvariant()] = $e.Name }
    $locationByCode = @{}
    foreach ($location in $Config.naming.regionCodes.Keys) { $locationByCode[([string] $Config.naming.regionCodes[$location]).ToLowerInvariant()] = $location }
    $envAlternatives = ($envByCode.Keys | Sort-Object Length -Descending | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $knownRegions = ($locationByCode.Keys | Sort-Object Length -Descending | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $regionAlternatives = if ($knownRegions) { "$knownRegions|[a-z0-9]+?" } else { '[a-z0-9]+?' }
    # Longest prefixes first, so "func-orders" wins over "func-".
    $candidates = $Config.naming.resourceTypes.GetEnumerator() |
        Where-Object { -not (Test-Placeholder $_.Value.prefix) } |
        Where-Object { -not $Type -or $_.Value.type -eq $Type } |
        Sort-Object { ([string] $_.Value.prefix).Length } -Descending
    foreach ($candidate in $candidates) {
        $pattern = if ($Config.naming.patternOverrides.ContainsKey($candidate.Key)) { $Config.naming.patternOverrides[$candidate.Key] } else { $Config.naming.pattern }
        $regex = '^' + [regex]::Escape($pattern).
        Replace('\{prefix}', [regex]::Escape([string] $candidate.Value.prefix)).
        Replace('\{region}', "(?<region>$regionAlternatives)").
        Replace('\{env}', "(?<env>$envAlternatives)").
        Replace('\{workload}', [regex]::Escape([string] $Config.workload)) + '$'
        $m = [regex]::Match($Name, $regex, 'IgnoreCase')
        if ($m.Success) {
            $regionCode = $m.Groups['region'].Value.ToLowerInvariant()
            return [pscustomobject]@{
                ResourceType = $candidate.Key
                RegionCode   = $regionCode
                Location     = if ($locationByCode.ContainsKey($regionCode)) { $locationByCode[$regionCode] } else { $null }
                Environment  = $envByCode[$m.Groups['env'].Value.ToLowerInvariant()]
            }
        }
    }
    return $null
}

function Get-HarnessProductionPattern {
    <#
    .SYNOPSIS
        Wildcard patterns that identify production resource names, derived from the naming convention.
    .EXAMPLE
        Get-HarnessProductionPattern     # e.g. *-prd, *prd, plus extraProductionPatterns
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([hashtable] $Config = (Get-HarnessAzureConfig))
    $patterns = [System.Collections.Generic.List[string]]::new()
    $templates = @($Config.naming.pattern) + @($Config.naming.patternOverrides.Values)
    foreach ($e in Get-HarnessEnvironment -Config $Config | Where-Object Production) {
        foreach ($template in $templates) {
            $wildcard = $template.Replace('{prefix}', '*').Replace('{region}', '*').Replace('{workload}', '*').Replace('{env}', $e.Code)
            $wildcard = $wildcard -replace '\*+', '*'
            if ($wildcard -ne '*' -and -not $patterns.Contains($wildcard)) { $patterns.Add($wildcard) }
        }
    }
    foreach ($extra in @($Config.extraProductionPatterns)) { if ($extra) { $patterns.Add([string] $extra) } }
    $patterns.ToArray()
}

function Test-HarnessProductionTarget {
    <#
    .SYNOPSIS
        True when a subscription, resource group or resource name belongs to a production environment.
    .EXAMPLE
        Test-HarnessProductionTarget -SubscriptionName 'Contoso PRD'
    .EXAMPLE
        Test-HarnessProductionTarget -ResourceName 'func-orderseus2-prd'
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [string] $SubscriptionId,
        [string] $SubscriptionName,
        [string[]] $ResourceName = @(),
        [hashtable] $Config = (Get-HarnessAzureConfig)
    )
    $production = @(Get-HarnessEnvironment -Config $Config | Where-Object Production)
    foreach ($e in $production) {
        if ($SubscriptionId -and -not (Test-Placeholder $e.SubscriptionId) -and $SubscriptionId -eq $e.SubscriptionId) { return $true }
        if ($SubscriptionName -and -not (Test-Placeholder $e.SubscriptionName) -and $SubscriptionName -eq $e.SubscriptionName) { return $true }
        if (-not (Test-Placeholder $e.ResourceGroup) -and ($ResourceName | Where-Object { $_ -eq $e.ResourceGroup })) { return $true }
    }
    $patterns = Get-HarnessProductionPattern -Config $Config
    foreach ($name in $ResourceName | Where-Object { $_ }) {
        foreach ($pattern in $patterns) {
            if ($name -like $pattern) { return $true }
        }
    }
    return $false
}

function Get-HarnessAzureContext {
    <#
    .SYNOPSIS
        Describes the current Az PowerShell context (account, subscription, which environment) without changing it.
    .DESCRIPTION
        Uses Get-AzContext, which reads the context Connect-AzAccount saved (context autosave is on
        by default, so a new pwsh process sees your sign-in). WriteAllowed is True only when the
        subscription belongs to a configured non-production environment with allowWrite.
    .EXAMPLE
        Get-HarnessAzureContext | Format-List
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [hashtable] $Config = (Get-HarnessAzureConfig)
    )
    $result = [ordered]@{
        SignedIn         = $false
        Account          = $null
        TenantId         = $null
        SubscriptionId   = $null
        SubscriptionName = $null
        Environment      = $null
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
    $environment = Get-HarnessEnvironment -Config $Config |
        Where-Object { $_.Configured -and $_.SubscriptionId -eq $result.SubscriptionId } | Select-Object -First 1
    $result.Environment = if ($environment) { $environment.Name } else { $null }
    $result.IsProduction = [bool] (($environment -and $environment.Production) -or
        (Test-HarnessProductionTarget -SubscriptionId $result.SubscriptionId -SubscriptionName $result.SubscriptionName -Config $Config))
    if (-not $result.SubscriptionId) {
        $result.Reason = 'Signed in, but no subscription is selected. Run Set-AzContext -Subscription <DEV subscription> yourself.'
    }
    elseif ($result.IsProduction) {
        $result.Reason = "Subscription '$($result.SubscriptionName)' is production. Read-only; production changes go through the release pipeline."
    }
    elseif (-not $environment) {
        $result.Reason = "Subscription '$($result.SubscriptionName)' is not one of the environments in azure-environments.json. Read-only until it is."
    }
    elseif (-not $environment.AllowWrite) {
        $result.Reason = "$($environment.Name) ('$($result.SubscriptionName)') has allowWrite = false. Read-only."
    }
    else {
        $result.WriteAllowed = $true
        $result.Reason = "$($environment.Name) ('$($result.SubscriptionName)', resource group $($environment.ResourceGroup)). Writes still need your confirmation."
    }
    [pscustomobject] $result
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
        $ctx = Assert-HarnessAzureContext -ForWrite  # changes: allowed environments only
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

function Invoke-HarnessInEnvironment {
    <#
    .SYNOPSIS
        Runs a script block against an environment's subscription, then restores your context.
    .DESCRIPTION
        Each environment lives in its own subscription. This switches with Set-AzContext -Scope
        Process (your saved default is untouched), runs the block with the environment object as
        its argument, and switches back in a finally block. Needs an existing sign-in; with
        -ForWrite it refuses production and environments without allowWrite.
    .EXAMPLE
        Invoke-HarnessInEnvironment -Environment SIT -ScriptBlock { param($e) Get-AzResource -ResourceGroupName $e.ResourceGroup }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Environment,
        [Parameter(Mandatory)] [scriptblock] $ScriptBlock,
        [switch] $ForWrite,
        [hashtable] $Config = (Get-HarnessAzureConfig)
    )
    $target = Get-HarnessEnvironment -Name $Environment -Config $Config
    if (-not $target.Configured) { throw "$($target.Name) is not configured yet: fill in its subscriptionId and resourceGroup in azure-environments.json." }
    if ($ForWrite -and -not $target.AllowWrite) { throw "$($target.Name) is read-only for Claude (production or allowWrite = false)." }
    $original = Get-AzContext -ErrorAction SilentlyContinue
    if (-not $original -or -not $original.Account) { throw $script:SignInHelp }
    $switched = $false
    try {
        if ($original.Subscription.Id -ne $target.SubscriptionId) {
            $null = Set-AzContext -Subscription $target.SubscriptionId -Scope Process -ErrorAction Stop
            $switched = $true
        }
        & $ScriptBlock $target
    }
    finally {
        if ($switched) { $null = Set-AzContext -Context $original -Scope Process -ErrorAction SilentlyContinue }
    }
}

function Get-HarnessResourceInventory {
    <#
    .SYNOPSIS
        Lists every resource in an environment's resource group, across regions, with how it maps to the naming convention.
    .DESCRIPTION
        Uses Azure Resource Graph (Search-AzGraph -Subscription), which is read-only, respects your
        RBAC (resource-group Reader or Contributor is enough) and needs no subscription switch.
        Only safe fields are returned: id, name, type, location, kind, SKU and tags.
    .EXAMPLE
        Get-HarnessResourceInventory -Environment DEV | Format-Table Region, ResourceType, Name, Sku
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [string] $Environment,
        [string] $Location,
        [hashtable] $Config = (Get-HarnessAzureConfig)
    )
    $target = Get-HarnessEnvironment -Name $Environment -Config $Config
    if (-not $target.Configured) { throw "$($target.Name) is not configured yet: fill in its subscriptionId and resourceGroup in azure-environments.json." }
    if (-not (Get-Command Search-AzGraph -ErrorAction SilentlyContinue)) {
        if (-not (Get-Module -ListAvailable Az.ResourceGraph)) { throw 'Az.ResourceGraph is not installed: run ./build.ps1 install-azure.' }
        Import-Module Az.ResourceGraph -ErrorAction Stop -Verbose:$false
    }
    $resourceGroup = $target.ResourceGroup -replace "'", "\'"
    $query = "Resources | where resourceGroup =~ '$resourceGroup' | project id, name, type, location, kind, sku = tostring(sku.name), tags | order by type asc, name asc"
    $rows = [System.Collections.Generic.List[object]]::new()
    $skipToken = $null
    do {
        $graphArgs = @{ Subscription = $target.SubscriptionId; Query = $query; First = 1000 }
        if ($skipToken) { $graphArgs['SkipToken'] = $skipToken }
        $page = Search-AzGraph @graphArgs
        $data = if ($page -and $page.PSObject.Properties['Data']) { $page.Data } else { $page }
        foreach ($row in @($data)) { if ($row) { $rows.Add($row) } }
        $skipToken = if ($page -and $page.PSObject.Properties['SkipToken']) { $page.SkipToken } else { $null }
    } while ($skipToken)

    foreach ($row in $rows) {
        if ($Location -and $row.location -ne $Location) { continue }
        $parsed = ConvertFrom-HarnessResourceName -Name $row.name -Type $row.type -Config $Config
        $regionCode = Get-HarnessRegionCode -Location ([string] $row.location) -Config $Config
        $logicalKey = if ($parsed) { "$($parsed.ResourceType)@$($parsed.RegionCode)" }
        else { "$($row.type)/$(([string] $row.name).ToLowerInvariant().Replace($target.Code.ToLowerInvariant(), '{env}'))" }
        [pscustomobject]@{
            Environment       = $target.Name
            Name              = [string] $row.name
            Type              = [string] $row.type
            ResourceType      = if ($parsed) { $parsed.ResourceType } else { $null }
            Location          = [string] $row.location
            Region            = $regionCode
            Kind              = [string] $row.kind
            Sku               = [string] $row.sku
            FollowsConvention = [bool] ($parsed -and $parsed.Environment -eq $target.Name -and ($parsed.RegionCode -eq $regionCode -or $row.location -eq 'global'))
            LogicalKey        = $logicalKey
            Tags              = $row.tags
            Id                = [string] $row.id
        }
    }
}

function Compare-HarnessEnvironment {
    <#
    .SYNOPSIS
        Lines up the resources of two environments by type and region and reports what is missing, extra or different.
    .EXAMPLE
        Compare-HarnessEnvironment -Reference (Get-HarnessResourceInventory DEV) -Difference (Get-HarnessResourceInventory SIT)
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Reference,
        [Parameter(Mandatory)] [AllowEmptyCollection()] [object[]] $Difference
    )
    $left = @{}
    foreach ($item in $Reference) { $left[$item.LogicalKey] = $item }
    $right = @{}
    foreach ($item in $Difference) { $right[$item.LogicalKey] = $item }
    foreach ($key in @($left.Keys) + @($right.Keys) | Sort-Object -Unique) {
        $a = $left[$key]
        $b = $right[$key]
        $status = if (-not $b) { 'MissingInDifference' }
        elseif (-not $a) { 'OnlyInDifference' }
        elseif ($a.Sku -ne $b.Sku -or $a.Kind -ne $b.Kind) { 'Differs' }
        else { 'Same' }
        [pscustomobject]@{
            LogicalKey     = $key
            Status         = $status
            ReferenceName  = if ($a) { $a.Name } else { $null }
            DifferenceName = if ($b) { $b.Name } else { $null }
            ReferenceSku   = if ($a) { $a.Sku } else { $null }
            DifferenceSku  = if ($b) { $b.Sku } else { $null }
        }
    }
}

$exported = @(
    'Get-HarnessAzureConfig', 'Get-HarnessEnvironment', 'Get-HarnessRegionCode', 'Get-HarnessResourceName',
    'ConvertFrom-HarnessResourceName', 'Get-HarnessProductionPattern', 'Test-HarnessProductionTarget',
    'Get-HarnessAzureContext', 'Assert-HarnessAzureContext', 'Invoke-HarnessInEnvironment',
    'Get-HarnessResourceInventory', 'Compare-HarnessEnvironment'
)
Export-ModuleMember -Function $exported
