# Tests for scripts/ that talk to Azure. Az cmdlets are global stubs with canned data, so the
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'Az cmdlet stubs mirror the real parameters')]
param()
# scripts run end to end without Azure. Nothing here signs in.
BeforeAll {
    $script:Saved = $env:HARNESS_AZURE_CONFIG
    $env:HARNESS_AZURE_CONFIG = Join-Path $PSScriptRoot 'fixtures/azure-environments.test.json'
    function global:Get-AzContext {
        [CmdletBinding()] param()
        [pscustomobject]@{
            Account      = [pscustomobject]@{ Id = 'dev@contoso.com' }
            Tenant       = [pscustomobject]@{ Id = 'tenant-1' }
            Subscription = [pscustomobject]@{ Id = '11111111-1111-1111-1111-111111111111'; Name = 'Contoso DEV' }
        }
    }
    function global:Search-AzGraph {
        [CmdletBinding()] param($Subscription, $Query, $First, $SkipToken)
        $rows = switch ($Subscription) {
            '11111111-1111-1111-1111-111111111111' {
                [pscustomobject]@{ id = '/d/1'; name = 'func-orderseus2-dev'; type = 'microsoft.web/sites'; location = 'eastus2'; kind = 'functionapp'; sku = ''; tags = @{} }
                [pscustomobject]@{ id = '/d/2'; name = 'func-orderscus-dev'; type = 'microsoft.web/sites'; location = 'centralus'; kind = 'functionapp'; sku = ''; tags = @{} }
            }
            '99999999-9999-9999-9999-999999999999' {
                [pscustomobject]@{ id = '/p/1'; name = 'func-orderseus2-prd'; type = 'microsoft.web/sites'; location = 'eastus2'; kind = 'functionapp'; sku = ''; tags = @{} }
                [pscustomobject]@{ id = '/p/9'; name = 'hand-made-thing'; type = 'microsoft.web/sites'; location = 'eastus2'; kind = 'app'; sku = ''; tags = @{} }
            }
            '33333333-3333-3333-3333-333333333333' { throw 'AuthorizationFailed: no access to rg-orders-uat' }
            default { @() }
        }
        [pscustomobject]@{ Data = @($rows); SkipToken = $null }
    }
}

AfterAll {
    $env:HARNESS_AZURE_CONFIG = $script:Saved
    Remove-Item -LiteralPath Function:\Get-AzContext, Function:\Search-AzGraph -ErrorAction SilentlyContinue
}

Describe 'Export-AzureInventory.ps1' {
    BeforeAll {
        $script:Out = Join-Path $TestDrive 'azure'
        & (Join-Path $PSScriptRoot '../../scripts/Export-AzureInventory.ps1') -Environment DEV, UAT, PRD -Reference DEV -OutputDirectory $script:Out -WarningAction SilentlyContinue -InformationAction SilentlyContinue
        $script:Map = Get-Content -LiteralPath (Join-Path $script:Out 'environments.md') -Raw
    }

    It 'writes one inventory file per readable environment' {
        Test-Path (Join-Path $script:Out 'inventory-DEV.json') | Should -BeTrue
        Test-Path (Join-Path $script:Out 'inventory-PRD.json') | Should -BeTrue
        (Get-Content (Join-Path $script:Out 'inventory-DEV.json') -Raw | ConvertFrom-Json).Count | Should -Be 2
    }

    It 'maps resources per environment and region' {
        $script:Map | Should -Match '## DEV'
        $script:Map | Should -Match '### centralus'
        $script:Map | Should -Match '\| func-orderscus-dev \| microsoft.web/sites \|  \| functionApp \|'
    }

    It 'flags names outside the convention and drift against the reference' {
        $script:Map | Should -Match 'hand-made-thing .* does not match'
        $script:Map | Should -Match '## Drift: PRD vs DEV'
        $script:Map | Should -Match 'functionApp@cus \| MissingInDifference'
    }

    It 'reports environments it could not read instead of failing' {
        $script:Map | Should -Match 'UAT: .*AuthorizationFailed'
    }
}
