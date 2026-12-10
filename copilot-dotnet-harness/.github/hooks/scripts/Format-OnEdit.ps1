<#
    postToolUse hook: format the C# and PowerShell files the agent just changed.

    Keeps diffs clean without the agent spending tokens on formatting:
      *.cs                -> dotnet format whitespace --folder (fast: no project load)
      *.ps1/*.psm1/*.psd1 -> Invoke-Formatter, then Invoke-ScriptAnalyzer
    Problems the tools can't fix go back to the agent as additionalContext; the edit stays.
    Code style and analyzer rules for C# are enforced by the build and ./build.ps1 lint.
#>
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

try {
    $hookEvent = Read-HookEvent
    $root = Get-HookProjectDir $hookEvent
    $files = Get-HookEditedPath $hookEvent |
        ForEach-Object { if ([IO.Path]::IsPathRooted($_)) { $_ } else { Join-Path $root $_ } } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }
    $notes = [System.Collections.Generic.List[string]]::new()

    $csharp = @($files | Where-Object { $_ -like '*.cs' })
    if ($csharp -and (Get-Command dotnet -ErrorAction SilentlyContinue)) {
        $output = & dotnet format whitespace $root --folder --include @csharp 2>&1
        if ($LASTEXITCODE -ne 0) { $notes.Add("dotnet format whitespace failed:`n$($output -join "`n")") }
    }

    $powershell = @($files | Where-Object { $_ -match '\.ps(m|d)?1$' })
    # ./build.ps1 install saves PSScriptAnalyzer here (see build.ps1).
    $env:PSModulePath = (Join-Path $root '.tools/modules') + [IO.Path]::PathSeparator + $env:PSModulePath
    if ($powershell -and (Get-Module -ListAvailable PSScriptAnalyzer)) {
        Import-Module PSScriptAnalyzer
        $settings = Join-Path $root 'PSScriptAnalyzerSettings.psd1'
        foreach ($file in $powershell) {
            $original = Get-Content -LiteralPath $file -Raw
            if ($original) {
                $formatted = Invoke-Formatter -ScriptDefinition $original -Settings $settings
                if ($formatted -ne $original) { Set-Content -LiteralPath $file -Value $formatted -NoNewline }
            }
            $issues = Invoke-ScriptAnalyzer -Path $file -Settings $settings
            foreach ($issue in $issues) {
                $notes.Add("$([IO.Path]::GetFileName($file)):$($issue.Line) $($issue.RuleName): $($issue.Message)")
            }
        }
    }

    if ($notes.Count -gt 0) {
        Write-HookResponse @{ additionalContext = "Formatter/analyzer found issues it could not fix:`n" + ($notes -join "`n") }
    }
    else {
        Write-HookResponse @{}
    }
}
catch {
    [Console]::Error.WriteLine("Format-OnEdit: $_")
    Write-HookResponse @{}
}
exit 0
