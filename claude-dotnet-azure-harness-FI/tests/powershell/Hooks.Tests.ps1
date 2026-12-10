# Tests for .claude/hooks. Each test runs the real script in a child pwsh with a JSON event on
# stdin, exactly as Claude Code does (exec form: pwsh -NoProfile -NonInteractive -File), and
# checks what it prints. Nothing here talks to Azure: the Azure context is injected with
# HARNESS_AZURE_CONTEXT_JSON.
BeforeAll {
    $script:HookDir = Join-Path $PSScriptRoot '../../.claude/hooks'
    $script:Repo = Join-Path $TestDrive 'repo'
    New-Item -ItemType Directory -Path $script:Repo -Force | Out-Null
    $script:ConfigPath = Join-Path $PSScriptRoot 'fixtures/azure-environments.test.json'

    function Invoke-Hook([string] $Name, [hashtable] $HookEvent, [hashtable] $Environment = @{}) {
        $HookEvent['cwd'] = $script:Repo
        $HookEvent['session_id'] = if ($HookEvent.Contains('session_id')) { $HookEvent['session_id'] } else { 'test' }
        $json = ConvertTo-Json -InputObject $HookEvent -Depth 10 -Compress
        $Environment['CLAUDE_PROJECT_DIR'] = $script:Repo
        if (-not $Environment.Contains('HARNESS_AZURE_CONFIG')) { $Environment['HARNESS_AZURE_CONFIG'] = $script:ConfigPath }
        $saved = @{}
        foreach ($key in $Environment.Keys) {
            $saved[$key] = [Environment]::GetEnvironmentVariable($key)
            [Environment]::SetEnvironmentVariable($key, $Environment[$key])
        }
        try {
            $out = $json | pwsh -NoProfile -NonInteractive -File (Join-Path $script:HookDir $Name) 2>$null
            $LASTEXITCODE | Should -Be 0 -Because 'a hook must always exit 0'
        }
        finally {
            foreach ($key in $saved.Keys) { [Environment]::SetEnvironmentVariable($key, $saved[$key]) }
        }
        $text = ($out -join "`n").Trim()
        if (-not $text) { return @{} }
        ConvertFrom-Json -InputObject $text -AsHashtable
    }

    function Get-Decision([hashtable] $Response) {
        if ($Response.Contains('hookSpecificOutput')) { $Response.hookSpecificOutput.permissionDecision } else { $null }
    }

    function Get-ToolEvent([string] $Tool, [hashtable] $ToolInput) {
        @{ hook_event_name = 'PreToolUse'; tool_name = $Tool; tool_input = $ToolInput }
    }

    function Get-ShellEvent([string] $Command, [string] $Tool = 'PowerShell') {
        Get-ToolEvent $Tool @{ command = $Command }
    }

    # Matches tests/powershell/fixtures/azure-environments.test.json
    $script:DevContext = @{
        SignedIn = $true; Account = 'dev@contoso.com'; SubscriptionId = '11111111-1111-1111-1111-111111111111'
        SubscriptionName = 'Contoso DEV'; Environment = 'DEV'; IsProduction = $false; WriteAllowed = $true; Reason = 'DEV'
    } | ConvertTo-Json -Compress
    $script:ProdContext = @{
        SignedIn = $true; Account = 'dev@contoso.com'; SubscriptionId = '99999999-9999-9999-9999-999999999999'
        SubscriptionName = 'Contoso PRD'; Environment = 'PRD'; IsProduction = $true; WriteAllowed = $false; Reason = "Subscription 'Contoso PRD' is production."
    } | ConvertTo-Json -Compress
    $script:UnknownContext = @{
        SignedIn = $true; Account = 'dev@contoso.com'; SubscriptionId = '44444444-4444-4444-4444-444444444444'
        SubscriptionName = 'Sandbox'; Environment = $null; IsProduction = $false; WriteAllowed = $false; Reason = "Subscription 'Sandbox' is not one of the environments in azure-environments.json."
    } | ConvertTo-Json -Compress
    $script:NoContext = @{ SignedIn = $false; WriteAllowed = $false; Reason = 'Not signed in to Azure. Run Connect-AzAccount.' } | ConvertTo-Json -Compress
}

Describe 'Protect-Paths (PreToolUse)' {
    It 'allows an ordinary source edit' {
        (Invoke-Hook 'Protect-Paths.ps1' (Get-ToolEvent 'Edit' @{ file_path = 'src/TaskApp.Core/TaskStore.cs'; old_string = 'a'; new_string = 'b' })).Count | Should -Be 0
    }

    It 'denies editing <path>' -ForEach @(
        @{ path = 'src/TaskApp.Data/Migrations/20260101_Init.cs' }
        @{ path = 'src/TaskApp.Cli/Properties/Resources.Designer.cs' }
        @{ path = 'src/TaskApp.Core/packages.lock.json' }
        @{ path = 'src/TaskApp.Core/obj/project.assets.json' }
        @{ path = 'infra/main.json' }
    ) {
        $result = Invoke-Hook 'Protect-Paths.ps1' (Get-ToolEvent 'Write' @{ file_path = $path; content = 'x' })
        Get-Decision $result | Should -Be 'deny'
        $result.hookSpecificOutput.permissionDecisionReason | Should -Match 'protected pattern'
    }

    It 'allows infra/bicepconfig.json and absolute paths inside the repo' {
        (Invoke-Hook 'Protect-Paths.ps1' (Get-ToolEvent 'Edit' @{ file_path = 'infra/bicepconfig.json' })).Count | Should -Be 0
        (Invoke-Hook 'Protect-Paths.ps1' (Get-ToolEvent 'Edit' @{ file_path = (Join-Path $script:Repo 'src/A.cs') })).Count | Should -Be 0
    }

    It 'denies secrets for <tool>: <value>' -ForEach @(
        @{ tool = 'Read'; value = '.env' }
        @{ tool = 'Read'; value = 'src/TaskApp.Functions/local.settings.json' }
        @{ tool = 'PowerShell'; value = 'Get-Content ./.env.production' }
        @{ tool = 'PowerShell'; value = 'Get-Content src/TaskApp.Functions/local.settings.json' }
        @{ tool = 'PowerShell'; value = 'Get-ChildItem ~/.azure/AzureRmContext.json' }
        @{ tool = 'Bash'; value = 'cat deploy.publishsettings' }
        @{ tool = 'Bash'; value = 'certutil -dump signing.pfx' }
    ) {
        $toolInput = if ($tool -in 'Bash', 'PowerShell') { @{ command = $value } } else { @{ file_path = $value } }
        Get-Decision (Invoke-Hook 'Protect-Paths.ps1' (Get-ToolEvent $tool $toolInput)) | Should -Be 'deny'
    }

    It 'allows samples and ordinary commands: <value>' -ForEach @(
        @{ value = 'Get-Content .env.example' }
        @{ value = 'Get-Content src/TaskApp.Functions/local.settings.sample.json' }
        @{ value = 'dotnet test' }
    ) {
        (Invoke-Hook 'Protect-Paths.ps1' (Get-ShellEvent $value)).Count | Should -Be 0
    }

    It 'prints nothing on malformed input instead of crashing' {
        $out = 'not json' | pwsh -NoProfile -NonInteractive -File (Join-Path $script:HookDir 'Protect-Paths.ps1') 2>$null
        $LASTEXITCODE | Should -Be 0
        ($out -join '').Trim() | Should -BeNullOrEmpty
    }
}

Describe 'Guard-Azure (PreToolUse)' {
    It 'denies signing in or minting tokens: <command>' -ForEach @(
        @{ command = 'Connect-AzAccount' }
        @{ command = 'Connect-AzAccount -Tenant contoso.onmicrosoft.com -UseDeviceAuthentication' }
        @{ command = 'Disconnect-AzAccount' }
        @{ command = 'az login --use-device-code' }
        @{ command = 'azd auth login' }
        @{ command = '$t = Get-AzAccessToken -ResourceUrl https://management.azure.com' }
        @{ command = 'az account get-access-token' }
        @{ command = 'Get-AzContext; Connect-AzAccount' }
    ) {
        $result = Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent $command) -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:DevContext }
        Get-Decision $result | Should -Be 'deny'
        $result.hookSpecificOutput.permissionDecisionReason | Should -Match 'ask the user to run Connect-AzAccount'
    }

    It 'leaves reads alone: <command>' -ForEach @(
        @{ command = 'Get-AzContext' }
        @{ command = 'Get-AzResourceGroup -Name rg-taskapp-prod-eus2' }
        @{ command = 'Invoke-AzOperationalInsightsQuery -WorkspaceId $id -Query "AppExceptions | take 5"' }
        @{ command = 'Invoke-AzRestMethod -Path "/subscriptions?api-version=2022-12-01" -Method GET' }
        @{ command = 'az group list -o table' }
        @{ command = 'az deployment group what-if -g rg-taskapp-dev-eus2 -f infra/main.bicep' }
        @{ command = 'New-AzResourceGroupDeployment -ResourceGroupName rg-taskapp-dev-eus2 -TemplateFile infra/main.bicep -WhatIf' }
        @{ command = './scripts/Invoke-BicepWhatIf.ps1 -Environment prod' }
        @{ command = 'dotnet test' }
        @{ command = 'git commit -m "Set-AzContext docs"' }
    ) {
        (Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent $command) -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:ProdContext }).Count | Should -Be 0
    }

    It 'asks before switching subscription' {
        Get-Decision (Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent 'Set-AzContext -Subscription Contoso-Dev')) | Should -Be 'ask'
        Get-Decision (Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent 'az account set -s Contoso-Dev' 'Bash')) | Should -Be 'ask'
    }

    It 'asks before a write in a non-production subscription: <command>' -ForEach @(
        @{ command = 'New-AzResourceGroupDeployment -ResourceGroupName rg-orders-dev -TemplateFile infra/main.bicep' }
        @{ command = 'Remove-AzStorageAccount -Name storderseus2dev -ResourceGroupName rg-orders-dev -Force' }
        @{ command = 'Get-AzWebApp -Name x | Restart-AzWebApp' }
        @{ command = 'az storage account create -n sttest -g rg-orders-dev' }
        @{ command = 'func azure functionapp publish func-orderseus2-dev' }
        @{ command = 'azd up' }
        @{ command = 'Invoke-AzRestMethod -Path $p -Method PUT -Payload $body' }
        @{ command = 'Get-AzContext; Remove-AzStorageAccount -Name x -ResourceGroupName y -WhatIf; Remove-AzKeyVault -VaultName kv' }
    ) {
        $result = Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent $command) -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:DevContext }
        Get-Decision $result | Should -Be 'ask'
        $result.hookSpecificOutput.permissionDecisionReason | Should -Match 'DEV'
    }

    It 'lets Deploy-Infra.ps1 -Environment decide, whatever the current context: <environment> -> <decision>' -ForEach @(
        @{ environment = 'DEV'; decision = 'ask' }
        @{ environment = 'SIT'; decision = 'ask' }
        @{ environment = 'UAT'; decision = 'deny' }
        @{ environment = 'PRD'; decision = 'deny' }
        @{ environment = 'QA'; decision = 'deny' }
    ) {
        $result = Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent "./scripts/Deploy-Infra.ps1 -Environment $environment") -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:ProdContext }
        Get-Decision $result | Should -Be $decision
    }

    It 'denies platform-owned changes: <command>' -ForEach @(
        @{ command = 'New-AzRoleAssignment -ObjectId $id -RoleDefinitionName "Storage Blob Data Owner" -Scope $storage.Id' }
        @{ command = 'az role assignment create --assignee x --role Reader -g rg-orders-dev' }
        @{ command = 'New-AzResourceGroup -Name rg-orders-dev2 -Location eastus2' }
        @{ command = 'Remove-AzResourceGroup -Name rg-orders-dev -Force' }
        @{ command = 'az group create -n rg-new -l eastus2' }
        @{ command = 'New-AzSubscriptionDeployment -Location eastus2 -TemplateFile x.bicep' }
        @{ command = 'az deployment sub create -l eastus2 -f x.bicep' }
        @{ command = 'New-AzResourceLock -LockName x -LockLevel CanNotDelete -ResourceGroupName rg-orders-dev' }
    ) {
        $result = Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent $command) -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:DevContext }
        Get-Decision $result | Should -Be 'deny'
        $result.hookSpecificOutput.permissionDecisionReason | Should -Match 'owned by other teams'
    }

    It 'denies writes to the resource group of a read-only environment' {
        $result = Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent 'New-AzResourceGroupDeployment -ResourceGroupName rg-orders-uat -TemplateFile infra/main.bicep') -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:DevContext }
        Get-Decision $result | Should -Be 'deny'
        $result.hookSpecificOutput.permissionDecisionReason | Should -Match 'UAT'
    }

    It 'denies writes in a subscription that is not a configured environment' {
        $result = Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent 'Restart-AzWebApp -Name x -ResourceGroupName y') -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:UnknownContext }
        Get-Decision $result | Should -Be 'deny'
        $result.hookSpecificOutput.permissionDecisionReason | Should -Match 'not one of the environments'
    }

    It 'denies any write when the current context is production' {
        $result = Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent 'Remove-AzStorageAccount -Name x -ResourceGroupName y') -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:ProdContext }
        Get-Decision $result | Should -Be 'deny'
        $result.hookSpecificOutput.permissionDecisionReason | Should -Match 'production'
    }

    It 'denies a write that names a production target even from a dev context: <command>' -ForEach @(
        @{ command = 'New-AzResourceGroupDeployment -ResourceGroupName rg-orders-prd -TemplateFile infra/main.bicep' }
        @{ command = 'az webapp restart -n func-orderseus2-prd -g rg-x' }
        @{ command = 'az storage account delete -n x --subscription 99999999-9999-9999-9999-999999999999' }
        @{ command = 'Restart-AzWebApp -ResourceId /subscriptions/x/resourceGroups/rg-orders-prd/providers/Microsoft.Web/sites/api' }
    ) {
        Get-Decision (Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent $command 'Bash') -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:DevContext }) | Should -Be 'deny'
    }

    It 'denies writes when nobody is signed in, with sign-in guidance' {
        $result = Invoke-Hook 'Guard-Azure.ps1' (Get-ShellEvent 'Restart-AzWebApp -Name func-orderseus2-dev -ResourceGroupName rg-orders-dev') -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:NoContext }
        Get-Decision $result | Should -Be 'deny'
        $result.hookSpecificOutput.permissionDecisionReason | Should -Match 'Connect-AzAccount'
    }

    It 'ignores tools that are not shells' {
        (Invoke-Hook 'Guard-Azure.ps1' (Get-ToolEvent 'Read' @{ file_path = 'Connect-AzAccount.md' })).Count | Should -Be 0
    }
}

Describe 'Format-OnEdit (PostToolUse)' {
    It 'does nothing for tools that are not edits' {
        (Invoke-Hook 'Format-OnEdit.ps1' (Get-ToolEvent 'Read' @{ file_path = 'x.cs' })).Count | Should -Be 0
    }

    It 'formats whitespace in an edited C# file' -Skip:(-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
        $file = Join-Path $script:Repo 'Sample.cs'
        Set-Content -LiteralPath $file -Value "namespace Demo;`npublic class Sample {`n        public int X  { get; set; }`n}"
        Invoke-Hook 'Format-OnEdit.ps1' (Get-ToolEvent 'Edit' @{ file_path = 'Sample.cs' }) | Out-Null
        Get-Content -LiteralPath $file | Should -Contain '    public int X { get; set; }'
    }

    It 'reports Bicep lint findings back to Claude' -Skip:(-not (Get-Command bicep -ErrorAction SilentlyContinue)) {
        $file = Join-Path $script:Repo 'unused.bicep'
        Set-Content -LiteralPath $file -Value "param unusedName string`n"
        $result = Invoke-Hook 'Format-OnEdit.ps1' (Get-ToolEvent 'Write' @{ file_path = $file })
        $result.hookSpecificOutput.hookEventName | Should -Be 'PostToolUse'
        $result.hookSpecificOutput.additionalContext | Should -Match 'no-unused-params'
    }
}

Describe 'Invoke-QualityGate (Stop)' {
    BeforeAll {
        git -C $script:Repo init --quiet
        git -C $script:Repo config user.email 'test@example.com'
        git -C $script:Repo config user.name 'test'
        git -C $script:Repo add -A
        git -C $script:Repo commit --quiet -m init
    }

    It 'skips checks when the working tree is clean' {
        $env = @{ HARNESS_CHECK_COMMAND = 'exit 1' }
        (Invoke-Hook 'Invoke-QualityGate.ps1' @{ session_id = 'clean' } -Environment $env).Count | Should -Be 0
    }

    It 'blocks with the failure output when checks fail, then gives up after the limit' {
        Set-Content -LiteralPath (Join-Path $script:Repo 'changed.txt') -Value 'dirty'
        $env = @{ HARNESS_CHECK_COMMAND = "Write-Output 'CS1002: ; expected'; exit 1"; HARNESS_STOP_GATE_MAX = '1' }
        $sessionId = "gate-$([guid]::NewGuid().ToString('N'))"
        $first = Invoke-Hook 'Invoke-QualityGate.ps1' @{ session_id = $sessionId } -Environment $env
        $first.decision | Should -Be 'block'
        $first.reason | Should -Match 'CS1002'
        (Invoke-Hook 'Invoke-QualityGate.ps1' @{ session_id = $sessionId } -Environment $env).Count | Should -Be 0
    }

    It 'passes when checks pass' {
        Set-Content -LiteralPath (Join-Path $script:Repo 'changed.txt') -Value 'dirty again'
        (Invoke-Hook 'Invoke-QualityGate.ps1' @{ session_id = 'ok' } -Environment @{ HARNESS_CHECK_COMMAND = 'exit 0' }).Count | Should -Be 0
    }

    It 'can be turned off with HARNESS_STOP_GATE=0' {
        $env = @{ HARNESS_STOP_GATE = '0'; HARNESS_CHECK_COMMAND = 'exit 1' }
        (Invoke-Hook 'Invoke-QualityGate.ps1' @{ session_id = 'off' } -Environment $env).Count | Should -Be 0
    }
}

Describe 'Get-SessionContext (SessionStart)' {
    BeforeAll {
        # The hook loads tools/AzHarness from the project dir.
        $tools = Join-Path $script:Repo 'tools'
        New-Item -ItemType Directory -Path $tools -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../../tools/AzHarness') -Destination $tools -Recurse -Force
        Set-Content -LiteralPath (Join-Path $script:Repo 'claude-progress.txt') -Value "# header`n2026-12-10 | F-001 | did a thing"
        Set-Content -LiteralPath (Join-Path $script:Repo 'feature_list.json') -Value '[{"id":"F-001","passes":true},{"id":"F-002","passes":false}]'
    }

    It 'reports branch, progress, open features and the Azure context' {
        $result = Invoke-Hook 'Get-SessionContext.ps1' @{ source = 'startup' } -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:DevContext }
        $result.hookSpecificOutput.hookEventName | Should -Be 'SessionStart'
        $context = $result.hookSpecificOutput.additionalContext
        $context | Should -Match 'Branch: '
        $context | Should -Match 'F-001 \| did a thing'
        $context | Should -Match 'feature_list.json: 1 open \(F-002\)'
        $context | Should -Match "Azure \(Az PowerShell\): dev@contoso.com, subscription 'Contoso DEV'"
        $context | Should -Match 'environment DEV'
        $context | Should -Match 'DEV: rg-orders-dev'
    }

    It 'flags production and tells Claude how to handle a missing sign-in' {
        $prod = (Invoke-Hook 'Get-SessionContext.ps1' @{ source = 'startup' } -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:ProdContext }).hookSpecificOutput.additionalContext
        $prod | Should -Match 'PRODUCTION: read-only'
        $none = (Invoke-Hook 'Get-SessionContext.ps1' @{ source = 'startup' } -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:NoContext }).hookSpecificOutput.additionalContext
        $none | Should -Match 'Connect-AzAccount'
    }

    It 'asks for the subscription and resource group while the config has placeholders' {
        $template = Join-Path $PSScriptRoot '../../azure-environments.json'
        $context = (Invoke-Hook 'Get-SessionContext.ps1' @{ source = 'startup' } -Environment @{ HARNESS_AZURE_CONTEXT_JSON = $script:NoContext; HARNESS_AZURE_CONFIG = $template }).hookSpecificOutput.additionalContext
        $context | Should -Match 'placeholders for: DEV, PRD, SIT, UAT'
    }

    It 'skips Azure when HARNESS_AZURE_CONTEXT=0' {
        $context = (Invoke-Hook 'Get-SessionContext.ps1' @{ source = 'startup' } -Environment @{ HARNESS_AZURE_CONTEXT = '0' }).hookSpecificOutput.additionalContext
        $context | Should -Not -Match 'Azure'
    }
}
