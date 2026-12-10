<#
    sessionStart hook: give the agent the repo's current state as additionalContext.

    Branch, uncommitted changes, recent commits, the tail of copilot-progress.txt and how many
    features in feature_list.json are still open. Cheap to compute, saves the agent a few tool calls.
#>
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

function Invoke-Git {
    $out = & git @args 2>$null
    if ($LASTEXITCODE -eq 0) { ($out -join "`n").Trim() } else { '' }
}

try {
    $hookEvent = Read-HookEvent
    Set-Location -LiteralPath (Get-HookProjectDir $hookEvent)
    $branch = Invoke-Git branch --show-current
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Branch: $(if ($branch) { $branch } else { '(unknown)' })")
    $status = Invoke-Git status --short
    $lines.Add($(if ($status) { "Uncommitted changes:`n$status" } else { 'Working tree clean.' }))
    $log = Invoke-Git log --oneline -5
    if ($log) { $lines.Add("Recent commits:`n$log") }
    if (Test-Path -LiteralPath 'copilot-progress.txt') {
        $tail = Get-Content -LiteralPath 'copilot-progress.txt' | Where-Object { $_.Trim() } | Select-Object -Last 3
        $lines.Add("Last progress entries:`n$($tail -join "`n")")
    }
    if (Test-Path -LiteralPath 'feature_list.json') {
        try {
            $open = @(Get-Content -LiteralPath 'feature_list.json' -Raw | ConvertFrom-Json | Where-Object { -not $_.passes })
            $ids = ($open | Select-Object -First 5 | ForEach-Object { $_.id }) -join ', '
            $lines.Add("feature_list.json: $($open.Count) open ($ids)")
        }
        catch {
            $lines.Add('feature_list.json could not be parsed; fix it before /next-feature.')
        }
    }
    Write-HookResponse @{ additionalContext = $lines -join "`n" }
}
catch {
    [Console]::Error.WriteLine("Get-SessionContext: $_")
    Write-HookResponse @{}
}
exit 0
