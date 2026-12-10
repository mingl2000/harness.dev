# Tests for tools/AzHarness. No Azure access: Get-AzContext is a stub that each test mocks.
BeforeAll {
    # Stub so the module finds Get-AzContext without Az.Accounts installed; Mock replaces it.
    function global:Get-AzContext { [CmdletBinding()] param() }
    Import-Module (Join-Path $PSScriptRoot '../../tools/AzHarness/AzHarness.psd1') -Force

    $script:Guard = [pscustomobject]@{
        productionSubscriptionPatterns = [string[]] @('*prod*')
        productionSubscriptionIds      = [string[]] @('99999999-9999-9999-9999-999999999999')
        allowedWriteSubscriptionIds    = [string[]] @()
        productionResourcePatterns     = [string[]] @('*-prod-*', '*-prod')
        workload                       = 'taskapp'
        defaultLocation                = 'eastus2'
    }

    function Get-FakeContext([string] $Name, [string] $Id = '11111111-1111-1111-1111-111111111111') {
        [pscustomobject]@{
            Account      = [pscustomobject]@{ Id = 'dev@contoso.com' }
            Tenant       = [pscustomobject]@{ Id = 'tenant-1' }
            Subscription = [pscustomobject]@{ Id = $Id; Name = $Name }
        }
    }
}

AfterAll {
    Remove-Item -LiteralPath Function:\Get-AzContext -ErrorAction SilentlyContinue
}

Describe 'Get-HarnessAzureGuard' {
    It 'reads the repo azure-guard.json' {
        $guard = Get-HarnessAzureGuard
        $guard.productionSubscriptionPatterns | Should -Contain '*prod*'
        $guard.workload | Should -Be 'taskapp'
    }

    It 'falls back to defaults when the file is missing' {
        (Get-HarnessAzureGuard -Path (Join-Path $TestDrive 'none.json')).productionSubscriptionPatterns | Should -Contain '*prod*'
    }
}

Describe 'Test-HarnessProductionTarget' {
    It 'matches <case>' -ForEach @(
        @{ case = 'a production subscription name'; params = @{ SubscriptionName = 'Contoso-Prod' } }
        @{ case = 'a production subscription id'; params = @{ SubscriptionId = '99999999-9999-9999-9999-999999999999' } }
        @{ case = 'a production resource group'; params = @{ ResourceName = @('rg-taskapp-prod-eus2') } }
    ) {
        Test-HarnessProductionTarget @params -Guard $script:Guard | Should -BeTrue
    }

    It 'does not match dev targets' {
        Test-HarnessProductionTarget -SubscriptionName 'Contoso-Dev' -ResourceName 'rg-taskapp-dev-eus2' -Guard $script:Guard | Should -BeFalse
    }
}

Describe 'Get-HarnessAzureContext' {
    It 'reports not signed in, with Connect-AzAccount guidance, when there is no context' {
        Mock Get-AzContext { $null } -ModuleName AzHarness
        $context = Get-HarnessAzureContext -Guard $script:Guard
        $context.SignedIn | Should -BeFalse
        $context.Reason | Should -Match 'Connect-AzAccount'
    }

    It 'allows writes in a non-production subscription' {
        Mock Get-AzContext { Get-FakeContext 'Contoso-Dev' } -ModuleName AzHarness
        $context = Get-HarnessAzureContext -Guard $script:Guard
        $context.SignedIn | Should -BeTrue
        $context.Account | Should -Be 'dev@contoso.com'
        $context.WriteAllowed | Should -BeTrue
    }

    It 'marks production as read-only' {
        Mock Get-AzContext { Get-FakeContext 'Contoso-Prod' } -ModuleName AzHarness
        $context = Get-HarnessAzureContext -Guard $script:Guard
        $context.IsProduction | Should -BeTrue
        $context.WriteAllowed | Should -BeFalse
    }

    It 'blocks writes outside allowedWriteSubscriptionIds when the list is set' {
        Mock Get-AzContext { Get-FakeContext 'Contoso-Sandbox' '33333333-3333-3333-3333-333333333333' } -ModuleName AzHarness
        $guard = $script:Guard.PSObject.Copy()
        $guard.allowedWriteSubscriptionIds = [string[]] @('11111111-1111-1111-1111-111111111111')
        (Get-HarnessAzureContext -Guard $guard).WriteAllowed | Should -BeFalse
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

Describe 'Get-HarnessResourceName' {
    It 'builds <type> for <environment>: <expected>' -ForEach @(
        @{ type = 'FunctionApp'; environment = 'dev'; instance = ''; expected = 'func-taskapp-dev-eus2' }
        @{ type = 'ResourceGroup'; environment = 'prod'; instance = ''; expected = 'rg-taskapp-prod-eus2' }
        @{ type = 'StorageAccount'; environment = 'dev'; instance = '01'; expected = 'sttaskappdeveus201' }
        @{ type = 'KeyVault'; environment = 'stage'; instance = ''; expected = 'kv-taskapp-stage-eus2' }
    ) {
        Get-HarnessResourceName -Type $type -Environment $environment -Workload taskapp -Location eastus2 -Instance $instance | Should -Be $expected
    }

    It 'caps storage account names at 24 characters' {
        (Get-HarnessResourceName -Type StorageAccount -Environment stage -Workload verylongworkload -Location australiaeast).Length | Should -BeLessOrEqual 24
    }
}
