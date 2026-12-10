Set-StrictMode -Version Latest

function Get-TaskSummary {
    <#
    .SYNOPSIS
        Counts open and done tasks in a taskapp database, with open tasks per priority.
    .PARAMETER Path
        The tasks.json file. Defaults to $env:TASKAPP_DB, then ./tasks.json.
    .EXAMPLE
        Get-TaskSummary -Path ./tasks.json
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ValueFromPipeline)]
        [string] $Path = $(if ($env:TASKAPP_DB) { $env:TASKAPP_DB } else { 'tasks.json' })
    )
    process {
        $tasks = @()
        if (Test-Path -LiteralPath $Path) {
            $raw = Get-Content -LiteralPath $Path -Raw
            if ($raw.Trim()) {
                $tasks = @($raw | ConvertFrom-Json)
            }
        }
        $open = @($tasks | Where-Object { -not $_.done })
        [pscustomobject]@{
            Path   = $Path
            Total  = $tasks.Count
            Open   = $open.Count
            Done   = $tasks.Count - $open.Count
            High   = @($open | Where-Object priority -EQ 'high').Count
            Medium = @($open | Where-Object priority -EQ 'medium').Count
            Low    = @($open | Where-Object priority -EQ 'low').Count
        }
    }
}

function Export-TaskReport {
    <#
    .SYNOPSIS
        Writes a Markdown summary of a taskapp database to a file.
    .EXAMPLE
        Export-TaskReport -Path ./tasks.json -OutFile ./report.md
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string] $Path = $(if ($env:TASKAPP_DB) { $env:TASKAPP_DB } else { 'tasks.json' }),
        [Parameter(Mandatory)]
        [string] $OutFile
    )
    $summary = Get-TaskSummary -Path $Path
    $lines = @(
        '# Task report'
        ''
        "| Open | Done | High | Medium | Low |"
        '|---:|---:|---:|---:|---:|'
        "| $($summary.Open) | $($summary.Done) | $($summary.High) | $($summary.Medium) | $($summary.Low) |"
    )
    if ($PSCmdlet.ShouldProcess($OutFile, 'Write task report')) {
        Set-Content -LiteralPath $OutFile -Value $lines -Encoding utf8NoBOM
    }
}

Export-ModuleMember -Function Get-TaskSummary, Export-TaskReport
