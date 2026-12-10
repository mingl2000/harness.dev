# Tests for tools/AzHarness. No Azure access: Az cmdlets are stubs that each test mocks.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Az cmdlet stubs mirror the real parameters')]
param()
BeforeAll {
    # Stubs so the module finds the Az cmdlets without Az installed; Mock replaces them.
    function global:Get-AzContext { [CmdletBinding()] param() }
    function global:Set-AzContext { [CmdletBinding()] param($Subscription, $Context, $Scope) }
    function global:Search-AzGraph { [CmdletBinding()] param($Subscription, $Query, $First, $SkipToken) }
    Import-Module (Join-Path $PSScriptRoot '../../tools/AzHarness/AzHarness.psd1') -Force

    $script:Config = Get-HarnessAzureConfig -Path (Join-Path $PSScriptRoot 'fixtures/azure-environments.test.json')

    function Get-FakeContext([string] $Name, [string] $Id) {
        [pscustomobject]@{
            Account      = [pscustomobject]@{ Id = 'dev@contoso.com' }
            Tenant       = [pscustomobject]@{ Id = 'tenant-1' }
            Subscription = [pscustomobject]@{ Id = $Id; Name = $Name }
        }
    }
}

AfterAll {
    foreach ($name in 'Get-AzContext', 'Set-AzContext', 'Search-AzGraph') {
        Remove-Item -LiteralPath "Function:\$name" -ErrorAction SilentlyContinue
    }
}

Describe 'Get-HarnessAzureConfig and Get-HarnessEnvironment' {
    It 'reads the template azure-environments.json, which still has placeholders' {
        $environments = @(Get-HarnessEnvironment -Config (Get-HarnessAzureConfig))
        $environments.Name | Should -Be @('DEV', 'PRD', 'SIT', 'UAT')
        $environments | ForEach-Object { $_.Configured | Should -BeFalse }
        ($environments | Where-Object Name -EQ 'PRD').Production | Should -BeTrue
    }

    It 'never allows writes to production, whatever allowWrite says' {
        $config = Get-HarnessAzureConfig -Path (Join-Path $PSScriptRoot 'fixtures/azure-environments.test.json')
        $config.environments.PRD.allowWrite = $true
        (Get-HarnessEnvironment -Name PRD -Config $config).AllowWrite | Should -BeFalse
    }

    It 'rejects unknown environments' {
        { Get-HarnessEnvironment -Name QA -Config $script:Config } | Should -Throw '*Unknown environment*'
    }

    It 'fails clearly when the config file is missing' {
        { Get-HarnessAzureConfig -Path (Join-Path $TestDrive 'none.json') } | Should -Throw '*not found*'
    }
}

Describe 'Naming convention' {
    It 'builds <type> in <environment>/<location>: <expected>' -ForEach @(
        @{ type = 'functionApp'; environment = 'DEV'; location = 'eastus2'; expected = 'func-orderseus2-dev' }
        @{ type = 'appInsights'; environment = 'PRD'; location = 'centralus'; expected = 'appi-orderscus-prd' }
        @{ type = 'storageAccount'; environment = 'SIT'; location = 'centralus'; expected = 'storderscussit' }
    ) {
        Get-HarnessResourceName -ResourceType $type -Environment $environment -Location $location -Config $script:Config | Should -Be $expected
    }

    It 'parses <name> back into type, region and environment' -ForEach @(
        @{ name = 'func-orderseus2-sit'; type = 'functionApp'; region = 'eus2'; location = 'eastus2'; environment = 'SIT' }
        @{ name = 'STORDERSCUSPRD'; type = 'storageAccount'; region = 'cus'; location = 'centralus'; environment = 'PRD' }
        @{ name = 'asp-orderswus9-uat'; type = 'appServicePlan'; region = 'wus9'; location = $null; environment = 'UAT' }
    ) {
        $parsed = ConvertFrom-HarnessResourceName -Name $name -Config $script:Config
        $parsed.ResourceType | Should -Be $type
        $parsed.RegionCode | Should -Be $region
        $parsed.Location | Should -Be $location
        $parsed.Environment | Should -Be $environment
    }

    It 'returns nothing for names outside the convention' {
        ConvertFrom-HarnessResourceName -Name 'legacy-orders-api' -Config $script:Config | Should -BeNullOrEmpty
        ConvertFrom-HarnessResourceName -Name 'func-orderseus2-qa' -Config $script:Config | Should -BeNullOrEmpty
    }
}

Describe 'Test-HarnessProductionTarget' {
    It 'derives production name patterns from the naming convention' {
        Get-HarnessProductionPattern -Config $script:Config | Should -Contain '*-prd'
    }

    It 'matches <case>' -ForEach @(
        @{ case = 'the production subscription id'; params = @{ SubscriptionId = '99999999-9999-9999-9999-999999999999' } }
        @{ case = 'the production subscription name'; params = @{ SubscriptionName = 'Contoso PRD' } }
        @{ case = 'the production resource group'; params = @{ ResourceName = @('rg-orders-prd') } }
        @{ case = 'a production resource name'; params = @{ ResourceName = @('func-orderseus2-prd') } }
    ) {
        Test-HarnessProductionTarget @params -Config $script:Config | Should -BeTrue
    }

    It 'does not match other environments' {
        Test-HarnessProductionTarget -SubscriptionName 'Contoso DEV' -ResourceName 'rg-orders-dev', 'func-orderseus2-uat' -Config $script:Config | Should -BeFalse
    }
}

Describe 'Get-HarnessAzureContext' {
    It 'reports not signed in, with Connect-AzAccount guidance, when there is no context' {
        Mock Get-AzContext { $null } -ModuleName AzHarness
        $context = Get-HarnessAzureContext -Config $script:Config
        $context.SignedIn | Should -BeFalse
        $context.Reason | Should -Match 'Connect-AzAccount'
    }

    It 'maps the subscription to <environment>: write allowed = <write>' -ForEach @(
        @{ environment = 'DEV'; id = '11111111-1111-1111-1111-111111111111'; write = $true; production = $false }
        @{ environment = 'UAT'; id = '33333333-3333-3333-3333-333333333333'; write = $false; production = $false }
        @{ environment = 'PRD'; id = '99999999-9999-9999-9999-999999999999'; write = $false; production = $true }
    ) {
        Mock Get-AzContext { Get-FakeContext "Contoso $environment" $id } -ModuleName AzHarness
        $context = Get-HarnessAzureContext -Config $script:Config
        $context.Environment | Should -Be $environment
        $context.WriteAllowed | Should -Be $write
        $context.IsProduction | Should -Be $production
    }

    It 'treats a subscription outside the config as read-only' {
        Mock Get-AzContext { Get-FakeContext 'Someone else' '44444444-4444-4444-4444-444444444444' } -ModuleName AzHarness
        $context = Get-HarnessAzureContext -Config $script:Config
        $context.WriteAllowed | Should -BeFalse
        $context.Reason | Should -Match 'not one of the environments'
    }
}

Describe 'Assert-HarnessAzureContext' {
    It 'throws sign-in guidance when not signed in' {
        $none = [pscustomobject]@{ SignedIn = $false; SubscriptionId = $null; WriteAllowed = $false; Reason = 'Not signed in. Run Connect-AzAccount.' }
        { Assert-HarnessAzureContext -Context $none } | Should -Throw '*Connect-AzAccount*'
    }

    It 'allows reads but not writes in production' {
        $prod = [pscustomobject]@{ SignedIn = $true; SubscriptionId = 'x'; WriteAllowed = $false; Reason = 'production' }
        (Assert-HarnessAzureContext -Context $prod).SubscriptionId | Should -Be 'x'
        { Assert-HarnessAzureContext -Context $prod -ForWrite } | Should -Throw '*production*'
    }
}

Describe 'Invoke-HarnessInEnvironment' {
    BeforeEach {
        Mock Get-AzContext { Get-FakeContext 'Contoso DEV' '11111111-1111-1111-1111-111111111111' } -ModuleName AzHarness
        Mock Set-AzContext { } -ModuleName AzHarness
    }

    It 'switches to the environment subscription for the process only, then switches back' {
        $result = Invoke-HarnessInEnvironment -Environment SIT -Config $script:Config -ScriptBlock { param($e) $e.ResourceGroup }
        $result | Should -Be 'rg-orders-sit'
        Should -Invoke Set-AzContext -ModuleName AzHarness -Times 1 -ParameterFilter { $Subscription -eq '22222222-2222-2222-2222-222222222222' -and $Scope -eq 'Process' }
        Should -Invoke Set-AzContext -ModuleName AzHarness -Times 1 -ParameterFilter { $Context -and $Scope -eq 'Process' }
    }

    It 'does not switch when already in the right subscription' {
        Invoke-HarnessInEnvironment -Environment DEV -Config $script:Config -ScriptBlock { 'ok' } | Should -Be 'ok'
        Should -Invoke Set-AzContext -ModuleName AzHarness -Times 0
    }

    It 'switches back even when the block fails' {
        { Invoke-HarnessInEnvironment -Environment SIT -Config $script:Config -ScriptBlock { throw 'boom' } } | Should -Throw '*boom*'
        Should -Invoke Set-AzContext -ModuleName AzHarness -Times 1 -ParameterFilter { $Context }
    }

    It 'refuses -ForWrite on <environment>' -ForEach @(@{ environment = 'UAT' }, @{ environment = 'PRD' }) {
        { Invoke-HarnessInEnvironment -Environment $environment -ForWrite -Config $script:Config -ScriptBlock { 'x' } } | Should -Throw '*read-only*'
        Should -Invoke Set-AzContext -ModuleName AzHarness -Times 0
    }

    It 'never signs in when there is no context' {
        Mock Get-AzContext { $null } -ModuleName AzHarness
        { Invoke-HarnessInEnvironment -Environment SIT -Config $script:Config -ScriptBlock { 'x' } } | Should -Throw '*Connect-AzAccount*'
    }
}

Describe 'Discovery' {
    BeforeAll {
        $script:Rows = @{
            '11111111-1111-1111-1111-111111111111' = @(
                [pscustomobject]@{ id = '/x/1'; name = 'func-orderseus2-dev'; type = 'microsoft.web/sites'; location = 'eastus2'; kind = 'functionapp,linux'; sku = ''; tags = @{} }
                [pscustomobject]@{ id = '/x/2'; name = 'func-orderscus-dev'; type = 'microsoft.web/sites'; location = 'centralus'; kind = 'functionapp,linux'; sku = ''; tags = @{} }
                [pscustomobject]@{ id = '/x/3'; name = 'storderseus2dev'; type = 'microsoft.storage/storageaccounts'; location = 'eastus2'; kind = 'StorageV2'; sku = 'Standard_LRS'; tags = @{} }
                [pscustomobject]@{ id = '/x/4'; name = 'legacy-dev-api'; type = 'microsoft.web/sites'; location = 'eastus2'; kind = 'app'; sku = ''; tags = @{} }
            )
            '22222222-2222-2222-2222-222222222222' = @(
                [pscustomobject]@{ id = '/y/1'; name = 'func-orderseus2-sit'; type = 'microsoft.web/sites'; location = 'eastus2'; kind = 'functionapp,linux'; sku = ''; tags = @{} }
                [pscustomobject]@{ id = '/y/3'; name = 'storderseus2sit'; type = 'microsoft.storage/storageaccounts'; location = 'eastus2'; kind = 'StorageV2'; sku = 'Standard_ZRS'; tags = @{} }
                [pscustomobject]@{ id = '/y/5'; name = 'appi-orderseus2-sit'; type = 'microsoft.insights/components'; location = 'eastus2'; kind = 'web'; sku = ''; tags = @{} }
            )
        }
        Mock Search-AzGraph { [pscustomobject]@{ Data = $script:Rows[$Subscription]; SkipToken = $null } } -ModuleName AzHarness
    }

    It 'lists every region of the resource group and maps names to the convention' {
        $inventory = @(Get-HarnessResourceInventory -Environment DEV -Config $script:Config)
        $inventory.Count | Should -Be 4
        ($inventory | Where-Object Name -EQ 'func-orderscus-dev').LogicalKey | Should -Be 'functionApp@cus'
        ($inventory | Where-Object Name -EQ 'storderseus2dev').FollowsConvention | Should -BeTrue
        ($inventory | Where-Object Name -EQ 'legacy-dev-api').FollowsConvention | Should -BeFalse
        Should -Invoke Search-AzGraph -ModuleName AzHarness -ParameterFilter { $Query -match "resourceGroup =~ 'rg-orders-dev'" }
    }

    It 'filters by location' {
        @(Get-HarnessResourceInventory -Environment DEV -Location centralus -Config $script:Config).Name | Should -Be @('func-orderscus-dev')
    }

    It 'reports drift between environments' {
        $drift = Compare-HarnessEnvironment -Reference (Get-HarnessResourceInventory DEV -Config $script:Config) -Difference (Get-HarnessResourceInventory SIT -Config $script:Config)
        ($drift | Where-Object LogicalKey -EQ 'functionApp@cus').Status | Should -Be 'MissingInDifference'
        ($drift | Where-Object LogicalKey -EQ 'functionApp@eus2').Status | Should -Be 'Same'
        ($drift | Where-Object LogicalKey -EQ 'storageAccount@eus2').Status | Should -Be 'Differs'
        ($drift | Where-Object LogicalKey -EQ 'appInsights@eus2').Status | Should -Be 'OnlyInDifference'
    }

    It 'refuses environments that are not configured yet' {
        { Get-HarnessResourceInventory -Environment DEV -Config (Get-HarnessAzureConfig) } | Should -Throw '*not configured*'
    }
}
