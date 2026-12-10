<#
    PreToolUse hook (Edit|MultiEdit|Write|NotebookEdit|Read|Bash|PowerShell): deny edits to
    protected paths and any tool use that touches secret files.

    The "rule with zero exceptions" layer: CLAUDE.md is followed almost every time, a hook every
    time. Keep the lists short; preferences belong in CLAUDE.md or .claude/rules/.
    Every error path prints nothing and exits 0, so a hook bug never blocks all tool calls.
#>
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

# Wildcards (-like) on the path relative to the repo root, with forward slashes. Edit for your project.
$Protected = @(
    'Migrations/*', '*/Migrations/*'              # applied EF Core migrations are immutable; add a new one
    '*.Designer.cs', '*.g.cs'                     # generated code: change the generator or the .resx/.xaml
    'packages.lock.json', '*/packages.lock.json'  # changes through dotnet restore only
    'bin/*', '*/bin/*', 'obj/*', '*/obj/*'         # build output
    'infra/*.json'                                # compiled ARM: edit the .bicep (bicepconfig.json is fine, see below)
)
$ProtectedExceptions = @('infra/bicepconfig.json')

# Secrets: never read, edit or print these. Samples (.env.example, local.settings.sample.json) are fine.
$Secret = @(
    '(^|[\s/\\''"=])\.env(\.(?!example\b)[\w.-]+)?($|[\s''"])'
    '(?i)\.(pfx|p12|snk|publishsettings)($|[\s''"])'
    '(?i)(^|[\s/\\''"=])appsettings\.[\w-]*(secret|local)[\w-]*\.json'
    '(?i)(^|[\s/\\''"=])local\.settings\.json'
    '(?i)[/\\]\.azure[/\\]'                       # Az PowerShell / Azure CLI token caches and contexts
)

function Get-ProtectedPattern([string] $FilePath, [string] $Root) {
    $full = if ([IO.Path]::IsPathRooted($FilePath)) { $FilePath } else { Join-Path $Root $FilePath }
    $relative = [IO.Path]::GetRelativePath([IO.Path]::GetFullPath($Root), [IO.Path]::GetFullPath($full))
    if ($relative.StartsWith('..') -or [IO.Path]::IsPathRooted($relative)) { return $null }  # outside the repo
    $relative = $relative.Replace('\', '/')
    if ($relative -in $ProtectedExceptions) { return $null }
    foreach ($pattern in $Protected) {
        if ($relative -like $pattern) { return $pattern }
    }
    return $null
}

try {
    $hookEvent = Read-HookEvent
    $root = Get-HookProjectDir $hookEvent
    $edited = Get-HookFilePath $hookEvent -EditOnly
    if ($edited) {
        $pattern = Get-ProtectedPattern $edited $root
        if ($pattern) {
            Write-PreToolUseDecision deny "$edited matches protected pattern '$pattern' (see .claude/hooks/Protect-Paths.ps1). Change the source of truth instead."
            exit 0
        }
    }
    # Paths any file tool touches, plus shell command lines. File contents are not scanned, so
    # adding ".env" to .gitignore is fine.
    $touched = @((Get-HookFilePath $hookEvent), (Get-HookShellCommand $hookEvent)) | Where-Object { $_ }
    foreach ($text in $touched) {
        foreach ($regex in $Secret) {
            if ($text -match $regex) {
                Write-PreToolUseDecision deny 'Secret files (.env, local.settings.json, certificates, publish profiles, ~/.azure token caches) are off limits. Use the .example/.sample files, dotnet user-secrets or Key Vault.'
                exit 0
            }
        }
    }
}
catch {
    [Console]::Error.WriteLine("Protect-Paths: $_")
}
exit 0
