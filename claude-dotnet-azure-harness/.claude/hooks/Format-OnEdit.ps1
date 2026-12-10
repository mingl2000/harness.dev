<#
    PostToolUse hook (Edit|MultiEdit|Write): format the C#, PowerShell and Bicep file Claude just changed.

    Keeps diffs clean without Claude spending tokens on formatting:
      *.cs                -> dotnet format whitespace --folder (fast: no project load)
      *.ps1/*.psm1/*.psd1 -> Invoke-Formatter, then Invoke-ScriptAnalyzer
      *.bicep             -> bicep format, then bicep lint
    Problems the tools can't fix go back to Claude as additionalContext; the edit stays.
    Missing tools are skipped silently: the hook never fails an edit.
#>
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

try {
    $hookEvent = Read-HookEvent
    $root = Get-HookProjectDir $hookEvent
    $file = Get-HookFilePath $hookEvent -EditOnly
    if (-not $file) { exit 0 }
    if (-not [IO.Path]::IsPathRooted($file)) { $file = Join-Path $root $file }
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { exit 0 }
    $name = [IO.Path]::GetFileName($file)
    $notes = [System.Collections.Generic.List[string]]::new()

    if ($file -like '*.cs' -and (Get-Command dotnet -ErrorAction SilentlyContinue)) {
        $output = & dotnet format whitespace $root --folder --include $file 2>&1
        if ($LASTEXITCODE -ne 0) { $notes.Add("dotnet format whitespace failed:`n$($output -join "`n")") }
    }
    elseif ($file -match '\.ps(m|d)?1$' -and (Get-Module -ListAvailable PSScriptAnalyzer)) {
        Import-Module PSScriptAnalyzer
        $settings = Join-Path $root 'PSScriptAnalyzerSettings.psd1'
        $original = Get-Content -LiteralPath $file -Raw
        if ($original) {
            $formatted = Invoke-Formatter -ScriptDefinition $original -Settings $settings
            if ($formatted -ne $original) { Set-Content -LiteralPath $file -Value $formatted -NoNewline }
        }
        foreach ($issue in Invoke-ScriptAnalyzer -Path $file -Settings $settings) {
            $notes.Add("${name}:$($issue.Line) $($issue.RuleName): $($issue.Message)")
        }
    }
    elseif ($file -like '*.bicep' -and (Get-Command bicep -ErrorAction SilentlyContinue)) {
        & bicep format $file 2>&1 | Out-Null
        $lint = & bicep lint $file 2>&1 | ForEach-Object { "$_" } | Where-Object { $_ -match '(Warning|Error) ' }
        foreach ($line in $lint) { $notes.Add($line) }
    }

    if ($notes.Count -gt 0) {
        Write-HookContext PostToolUse ("Formatter/analyzer found issues it could not fix in ${name}:`n" + ($notes -join "`n"))
    }
}
catch {
    [Console]::Error.WriteLine("Format-OnEdit: $_")
}
exit 0
