# Tests for .github/hooks/scripts. Each test runs the real script in a child pwsh with a JSON
# event on stdin, exactly as Copilot does, and checks the JSON it prints.
BeforeAll {
    $script:HookDir = Join-Path $PSScriptRoot '../../.github/hooks/scripts'
    $script:Repo = Join-Path $TestDrive 'repo'
    New-Item -ItemType Directory -Path $script:Repo -Force | Out-Null

    function Invoke-Hook([string] $Name, [hashtable] $HookEvent, [hashtable] $Environment = @{}) {
        $HookEvent['cwd'] = $script:Repo
        $json = ConvertTo-Json -InputObject $HookEvent -Depth 10 -Compress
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
        ConvertFrom-Json -InputObject ($out -join "`n") -AsHashtable
    }

    function New-EditEvent {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
            Justification = 'Only builds a hashtable; changes no state.')]
        param([string] $Path, [string] $Tool = 'edit')
        @{ toolName = $Tool; toolArgs = @{ path = $Path; old_str = 'a'; new_str = 'b' } }
    }
}

Describe 'Protect-Paths (preToolUse)' {
    It 'allows an ordinary source edit' {
        (Invoke-Hook 'Protect-Paths.ps1' (New-EditEvent 'src/TaskApp.Core/TaskStore.cs')).Count | Should -Be 0
    }

    It 'denies <path>' -ForEach @(
        @{ path = 'src/TaskApp.Data/Migrations/20260101_Init.cs' }
        @{ path = 'src/TaskApp.Cli/Properties/Resources.Designer.cs' }
        @{ path = 'src/TaskApp.Core/packages.lock.json' }
        @{ path = 'src/TaskApp.Core/obj/project.assets.json' }
    ) {
        $result = Invoke-Hook 'Protect-Paths.ps1' (New-EditEvent $path)
        $result.permissionDecision | Should -Be 'deny'
        $result.permissionDecisionReason | Should -Match 'protected pattern'
    }

    It 'accepts toolArgs sent as a JSON string' {
        $hookEvent = @{ toolName = 'create'; toolArgs = '{"path":"src/A/Migrations/x.cs","file_text":"x"}' }
        (Invoke-Hook 'Protect-Paths.ps1' $hookEvent).permissionDecision | Should -Be 'deny'
    }

    It 'accepts the snake_case payload style' {
        $hookEvent = @{ tool_name = 'editFiles'; tool_input = @{ file_path = 'obj/Debug/x.cs' } }
        (Invoke-Hook 'Protect-Paths.ps1' $hookEvent).permissionDecision | Should -Be 'deny'
    }

    It 'reads paths from apply_patch headers' {
        $patch = "*** Begin Patch`n*** Update File: src/Web/Migrations/0002.cs`n@@`n-a`n+b`n*** End Patch"
        $hookEvent = @{ toolName = 'apply_patch'; toolArgs = @{ input = $patch } }
        (Invoke-Hook 'Protect-Paths.ps1' $hookEvent).permissionDecision | Should -Be 'deny'
    }

    It 'denies shell commands that read secrets: <command>' -ForEach @(
        @{ command = 'cat .env' }
        @{ command = 'Get-Content ./.env.production' }
        @{ command = 'certutil -dump signing.pfx' }
        @{ command = 'type src/Web/appsettings.Local.json' }
    ) {
        $hookEvent = @{ toolName = 'powershell'; toolArgs = @{ command = $command } }
        (Invoke-Hook 'Protect-Paths.ps1' $hookEvent).permissionDecision | Should -Be 'deny'
    }

    It 'allows .env.example and ordinary commands: <command>' -ForEach @(
        @{ command = 'Get-Content .env.example' }
        @{ command = 'dotnet test' }
        @{ command = 'git status' }
    ) {
        $hookEvent = @{ toolName = 'bash'; toolArgs = @{ command = $command } }
        (Invoke-Hook 'Protect-Paths.ps1' $hookEvent).Count | Should -Be 0
    }

    It 'denies reading a .env file with the view tool' {
        $hookEvent = @{ toolName = 'view'; toolArgs = @{ path = '.env' } }
        (Invoke-Hook 'Protect-Paths.ps1' $hookEvent).permissionDecision | Should -Be 'deny'
    }

    It 'ignores paths outside the repo' {
        $outside = Join-Path ([IO.Path]::GetTempPath()) 'elsewhere/Migrations/x.cs'
        (Invoke-Hook 'Protect-Paths.ps1' (New-EditEvent $outside)).Count | Should -Be 0
    }

    It 'answers {} on malformed input instead of crashing' {
        $out = 'not json' | pwsh -NoProfile -NonInteractive -File (Join-Path $script:HookDir 'Protect-Paths.ps1') 2>$null
        $LASTEXITCODE | Should -Be 0
        ($out -join '') | Should -Be '{}'
    }
}

Describe 'Format-OnEdit (postToolUse)' {
    It 'does nothing for tools that are not edits' {
        (Invoke-Hook 'Format-OnEdit.ps1' @{ toolName = 'view'; toolArgs = @{ path = 'x.cs' } }).Count | Should -Be 0
    }

    It 'formats whitespace in an edited C# file' -Skip:(-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
        $file = Join-Path $script:Repo 'Sample.cs'
        Set-Content -LiteralPath $file -Value "namespace Demo;`npublic class Sample {`n        public int X  { get; set; }`n}"
        Invoke-Hook 'Format-OnEdit.ps1' (New-EditEvent 'Sample.cs') | Out-Null
        Get-Content -LiteralPath $file | Should -Contain '    public int X { get; set; }'
    }
}

Describe 'Invoke-QualityGate (agentStop)' {
    BeforeAll {
        git -C $script:Repo init --quiet
        git -C $script:Repo config user.email 'test@example.com'
        git -C $script:Repo config user.name 'test'
        Set-Content -LiteralPath (Join-Path $script:Repo 'README.md') -Value 'x'
        git -C $script:Repo add -A
        git -C $script:Repo commit --quiet -m init
    }

    It 'skips checks when the working tree is clean' {
        $env = @{ HARNESS_CHECK_COMMAND = 'exit 1' }
        (Invoke-Hook 'Invoke-QualityGate.ps1' @{ sessionId = 'clean' } $env).Count | Should -Be 0
    }

    It 'blocks with the failure output when checks fail, then gives up after the limit' {
        Set-Content -LiteralPath (Join-Path $script:Repo 'changed.txt') -Value 'dirty'
        $env = @{ HARNESS_CHECK_COMMAND = "Write-Output 'CS1002: ; expected'; exit 1"; HARNESS_STOP_GATE_MAX = '1' }
        $sessionId = "gate-$([guid]::NewGuid().ToString('N'))"
        $first = Invoke-Hook 'Invoke-QualityGate.ps1' @{ sessionId = $sessionId } $env
        $first.decision | Should -Be 'block'
        $first.reason | Should -Match 'CS1002'
        (Invoke-Hook 'Invoke-QualityGate.ps1' @{ sessionId = $sessionId } $env).Count | Should -Be 0
    }

    It 'passes when checks pass' {
        Set-Content -LiteralPath (Join-Path $script:Repo 'changed.txt') -Value 'dirty again'
        (Invoke-Hook 'Invoke-QualityGate.ps1' @{ sessionId = 'ok' } @{ HARNESS_CHECK_COMMAND = 'exit 0' }).Count | Should -Be 0
    }

    It 'can be turned off with HARNESS_STOP_GATE=0' {
        $env = @{ HARNESS_STOP_GATE = '0'; HARNESS_CHECK_COMMAND = 'exit 1' }
        (Invoke-Hook 'Invoke-QualityGate.ps1' @{ sessionId = 'off' } $env).Count | Should -Be 0
    }
}

Describe 'Get-SessionContext (sessionStart)' {
    It 'reports branch, progress and open features' {
        Set-Content -LiteralPath (Join-Path $script:Repo 'copilot-progress.txt') -Value '2026-12-10 | F-001 | did a thing'
        Set-Content -LiteralPath (Join-Path $script:Repo 'feature_list.json') -Value '[{"id":"F-001","passes":true},{"id":"F-002","passes":false}]'
        $context = (Invoke-Hook 'Get-SessionContext.ps1' @{ source = 'new' }).additionalContext
        $context | Should -Match 'Branch: '
        $context | Should -Match 'F-001 \| did a thing'
        $context | Should -Match 'feature_list.json: 1 open \(F-002\)'
    }
}
