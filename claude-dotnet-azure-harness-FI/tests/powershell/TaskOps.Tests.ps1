BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../../tools/TaskOps/TaskOps.psd1') -Force

    function Write-TaskDb([object[]] $Task) {
        $path = Join-Path $TestDrive 'tasks.json'
        ConvertTo-Json -InputObject $Task -Depth 3 | Set-Content -LiteralPath $path
        $path
    }
}

Describe 'Get-TaskSummary' {
    It 'returns zeros when the file is missing' {
        $summary = Get-TaskSummary -Path (Join-Path $TestDrive 'missing.json')
        $summary.Total | Should -Be 0
        $summary.Open | Should -Be 0
    }

    It 'counts open tasks per priority and ignores done ones' {
        $path = Write-TaskDb @(
            @{ id = 1; title = 'a'; priority = 'high'; done = $false }
            @{ id = 2; title = 'b'; priority = 'low'; done = $false }
            @{ id = 3; title = 'c'; priority = 'high'; done = $true }
        )
        $summary = Get-TaskSummary -Path $path
        $summary.Open | Should -Be 2
        $summary.Done | Should -Be 1
        $summary.High | Should -Be 1
        $summary.Low | Should -Be 1
    }

    It 'handles a single-task file' {
        $path = Write-TaskDb @(@{ id = 1; title = 'only'; priority = 'medium'; done = $false })
        (Get-TaskSummary -Path $path).Medium | Should -Be 1
    }

    It 'uses TASKAPP_DB when no path is given' {
        $path = Write-TaskDb @(@{ id = 1; title = 'env'; priority = 'low'; done = $false })
        $previous = $env:TASKAPP_DB
        try {
            $env:TASKAPP_DB = $path
            (Get-TaskSummary).Path | Should -Be $path
        }
        finally {
            $env:TASKAPP_DB = $previous
        }
    }
}

Describe 'Export-TaskReport' {
    It 'writes a Markdown table' {
        $path = Write-TaskDb @(@{ id = 1; title = 'a'; priority = 'high'; done = $false })
        $out = Join-Path $TestDrive 'report.md'
        Export-TaskReport -Path $path -OutFile $out
        Get-Content -LiteralPath $out -Raw | Should -Match '\| 1 \| 0 \| 1 \| 0 \| 0 \|'
    }

    It 'writes nothing with -WhatIf' {
        $out = Join-Path $TestDrive 'whatif.md'
        Export-TaskReport -Path (Join-Path $TestDrive 'none.json') -OutFile $out -WhatIf
        Test-Path -LiteralPath $out | Should -BeFalse
    }
}
