<#
    Shared helpers for the Copilot hook scripts in this folder (PowerShell 7, no modules needed).

    Copilot sends one JSON event on stdin. Native camelCase events (preToolUse, postToolUse, ...)
    use toolName / toolArgs; VS Code-style PascalCase events use tool_name / tool_input.
    toolArgs can arrive as a JSON string. These helpers accept every form, so the same script
    works in VS Code (Copilot harness), Copilot CLI and Copilot cloud agent.
#>
Set-StrictMode -Version Latest

# Copilot's file-changing tools are named edit, create, str_replace_editor, apply_patch; other
# clients use names like editFiles or create_file. Match on the verb, not a fixed list.
$script:EditTool = '(?i)edit|write|create|patch|replace|insert'
$script:ShellTool = '(?i)^(bash|shell|powershell|pwsh|execute|run_in_terminal|runInTerminal)$'
$script:PathKeys = @('path', 'file_path', 'filePath', 'filename', 'file')
$script:PatchHeader = '(?m)^\*\*\* (?:Update|Add|Delete) File: (.+)$'

function Read-HookEvent {
    [OutputType([hashtable])]
    param()
    try {
        $raw = [Console]::In.ReadToEnd()
        if (-not $raw.Trim()) { return @{} }
        $parsed = ConvertFrom-Json -InputObject $raw -AsHashtable -Depth 20
        if ($parsed -is [System.Collections.IDictionary]) { return $parsed }
    }
    catch {
        # Never Write-Warning here: pwsh -File sends warnings to stdout, which must hold only JSON.
        [Console]::Error.WriteLine("HookIO: could not parse the event: $_")
    }
    return @{}
}

function Get-HookValue([System.Collections.IDictionary] $Map, [string[]] $Key) {
    foreach ($k in $Key) {
        if ($Map.Contains($k) -and $null -ne $Map[$k]) { return $Map[$k] }
    }
    return $null
}

function Get-HookToolName([System.Collections.IDictionary] $HookEvent) {
    [string] (Get-HookValue $HookEvent @('toolName', 'tool_name'))
}

function Get-HookToolArg {
    [OutputType([hashtable])]
    param([System.Collections.IDictionary] $HookEvent)
    $value = Get-HookValue $HookEvent @('toolArgs', 'tool_input')
    if ($value -is [string]) {
        try { $value = ConvertFrom-Json -InputObject $value -AsHashtable -Depth 20 }
        catch { return @{ input = $value } }
    }
    if ($value -is [System.Collections.IDictionary]) { return $value }
    return @{}
}

function Get-HookEditedPath {
    # Paths a file-changing tool call touches (empty for other tools).
    [OutputType([string[]])]
    param([System.Collections.IDictionary] $HookEvent)
    if ((Get-HookToolName $HookEvent) -notmatch $script:EditTool) { return @() }
    $toolArgs = Get-HookToolArg $HookEvent
    $paths = [System.Collections.Generic.List[string]]::new()
    foreach ($key in $script:PathKeys) {
        if ($toolArgs.Contains($key) -and $toolArgs[$key] -is [string]) { $paths.Add($toolArgs[$key]) }
    }
    foreach ($key in 'paths', 'files', 'filePaths') {
        if ($toolArgs.Contains($key)) {
            foreach ($item in @($toolArgs[$key])) { if ($item -is [string]) { $paths.Add($item) } }
        }
    }
    foreach ($value in $toolArgs.Values) {
        # apply_patch carries its paths inside the patch text
        if ($value -is [string]) {
            foreach ($m in [regex]::Matches($value, $script:PatchHeader)) { $paths.Add($m.Groups[1].Value.Trim()) }
        }
    }
    return , $paths.ToArray()
}

function Get-HookShellCommand([System.Collections.IDictionary] $HookEvent) {
    if ((Get-HookToolName $HookEvent) -notmatch $script:ShellTool) { return '' }
    $toolArgs = Get-HookToolArg $HookEvent
    [string] (Get-HookValue $toolArgs @('command', 'cmd', 'input'))
}

function Get-HookProjectDir([System.Collections.IDictionary] $HookEvent) {
    foreach ($candidate in $env:COPILOT_PROJECT_DIR, $env:CLAUDE_PROJECT_DIR, (Get-HookValue $HookEvent @('cwd'))) {
        if ($candidate) { return [string] $candidate }
    }
    return (Get-Location).Path
}

function Write-HookResponse {
    # Print the single JSON object Copilot reads from stdout. Diagnostics go to stderr.
    param([System.Collections.IDictionary] $Payload = @{})
    [Console]::Out.WriteLine((ConvertTo-Json -InputObject $Payload -Compress -Depth 5))
}

Export-ModuleMember -Function Read-HookEvent, Get-HookToolName, Get-HookToolArg, Get-HookEditedPath,
    Get-HookShellCommand, Get-HookProjectDir, Write-HookResponse
