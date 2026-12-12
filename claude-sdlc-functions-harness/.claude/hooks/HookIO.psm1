<#
    Shared helpers for the Claude Code hooks in this folder (PowerShell 7, no modules needed).

    Claude Code sends one JSON event on stdin: hook_event_name, tool_name, tool_input, cwd,
    session_id ... File tools put the path in tool_input.file_path (NotebookEdit: notebook_path);
    Bash and PowerShell put the command line in tool_input.command.
    A hook answers with one JSON object on stdout (or nothing). Diagnostics go to stderr only:
    under `pwsh -File`, Write-Warning and Write-Host also go to stdout and would corrupt the JSON.
#>
Set-StrictMode -Version Latest

$script:FileTool = '^(Edit|MultiEdit|Write|NotebookEdit|Read)$'
$script:EditTool = '^(Edit|MultiEdit|Write|NotebookEdit)$'
$script:ShellTool = '^(Bash|PowerShell)$'

function Read-HookEvent {
    <#
    .SYNOPSIS
        The JSON event Claude Code sends on stdin, as a hashtable (empty on bad input).
    #>
    [OutputType([hashtable])]
    param()
    try {
        $raw = [Console]::In.ReadToEnd()
        if (-not $raw.Trim()) { return @{} }
        $parsed = ConvertFrom-Json -InputObject $raw -AsHashtable -Depth 20
        if ($parsed -is [System.Collections.IDictionary]) { return $parsed }
    }
    catch {
        [Console]::Error.WriteLine("HookIO: could not parse the event: $_")
    }
    return @{}
}

function Get-HookToolName([System.Collections.IDictionary] $HookEvent) {
    <#
    .SYNOPSIS
        The tool_name of the event, or an empty string.
    #>
    if ($HookEvent.Contains('tool_name')) { [string] $HookEvent['tool_name'] } else { '' }
}

function Get-HookToolInput {
    <#
    .SYNOPSIS
        The tool_input of the event, or an empty hashtable.
    #>
    [OutputType([hashtable])]
    param([System.Collections.IDictionary] $HookEvent)
    if ($HookEvent.Contains('tool_input') -and $HookEvent['tool_input'] -is [System.Collections.IDictionary]) {
        return $HookEvent['tool_input']
    }
    return @{}
}

function Get-HookFilePath {
    <#
    .SYNOPSIS
        The file a file tool reads or changes (empty for other tools). -EditOnly skips Read.
    #>
    # The file a file tool reads or changes ('' for other tools). -EditOnly skips Read.
    [OutputType([string])]
    param([System.Collections.IDictionary] $HookEvent, [switch] $EditOnly)
    $pattern = if ($EditOnly) { $script:EditTool } else { $script:FileTool }
    if ((Get-HookToolName $HookEvent) -notmatch $pattern) { return '' }
    $toolInput = Get-HookToolInput $HookEvent
    foreach ($key in 'file_path', 'notebook_path') {
        if ($toolInput.Contains($key) -and $toolInput[$key] -is [string]) { return [string] $toolInput[$key] }
    }
    return ''
}

function Get-HookShellCommand([System.Collections.IDictionary] $HookEvent) {
    <#
    .SYNOPSIS
        The command line of a Bash or PowerShell tool call (empty for other tools).
    #>
    if ((Get-HookToolName $HookEvent) -notmatch $script:ShellTool) { return '' }
    $toolInput = Get-HookToolInput $HookEvent
    if ($toolInput.Contains('command')) { [string] $toolInput['command'] } else { '' }
}

function Get-HookProjectDir([System.Collections.IDictionary] $HookEvent) {
    <#
    .SYNOPSIS
        The project directory: CLAUDE_PROJECT_DIR, else the event cwd, else the current location.
    #>
    foreach ($candidate in $env:CLAUDE_PROJECT_DIR, $(if ($HookEvent.Contains('cwd')) { $HookEvent['cwd'] })) {
        if ($candidate) { return [string] $candidate }
    }
    return (Get-Location).Path
}

function Write-HookResponse {
    <#
    .SYNOPSIS
        Prints the single JSON object Claude Code reads from stdout. Nothing to say: prints nothing.
    #>
    # Print the single JSON object Claude Code reads from stdout. Nothing to say: print nothing.
    param([System.Collections.IDictionary] $Payload = @{})
    if ($Payload.Count -gt 0) {
        [Console]::Out.WriteLine((ConvertTo-Json -InputObject $Payload -Compress -Depth 6))
    }
}

function Write-PreToolUseDecision {
    <#
    .SYNOPSIS
        deny: the call is blocked and Claude sees the reason. ask: the user gets a permission prompt.
    #>
    # deny: the call is blocked and Claude sees the reason. ask: you get a permission prompt.
    param(
        [Parameter(Mandatory)] [ValidateSet('allow', 'deny', 'ask')] [string] $Decision,
        [Parameter(Mandatory)] [string] $Reason
    )
    Write-HookResponse @{
        hookSpecificOutput = @{
            hookEventName            = 'PreToolUse'
            permissionDecision       = $Decision
            permissionDecisionReason = $Reason
        }
    }
}

function Write-HookContext {
    <#
    .SYNOPSIS
        Extra context Claude sees on its next request (SessionStart, PostToolUse).
    #>
    # Extra context Claude sees on its next request (SessionStart, PostToolUse).
    param([Parameter(Mandatory)] [string] $EventName, [Parameter(Mandatory)] [string] $Text)
    Write-HookResponse @{ hookSpecificOutput = @{ hookEventName = $EventName; additionalContext = $Text } }
}

Export-ModuleMember -Function Read-HookEvent, Get-HookToolName, Get-HookToolInput, Get-HookFilePath,
Get-HookShellCommand, Get-HookProjectDir, Write-HookResponse, Write-PreToolUseDecision, Write-HookContext
