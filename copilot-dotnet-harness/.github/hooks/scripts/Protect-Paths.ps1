<#
    preToolUse hook: deny edits to protected paths and any tool use that touches secret files.

    This is the "rule with zero exceptions" layer: an instruction is followed most of the time,
    a hook every time. Keep the lists short; preferences belong in .github/copilot-instructions.md.

    Copilot denies the call when this prints {"permissionDecision":"deny",...}; {} means "no opinion".
    A crashing preToolUse hook also denies the call, so every error path answers {}.
#>
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'HookIO.psm1') -Force

# Wildcards (-like) on the path relative to the repo root, with forward slashes. Edit for your project.
$Protected = @(
    'Migrations/*', '*/Migrations/*'      # applied EF Core migrations are immutable; add a new one
    '*.Designer.cs', '*.g.cs'             # generated code: change the generator or the .resx/.xaml
    'packages.lock.json', '*/packages.lock.json'  # changes through dotnet restore only
    'bin/*', '*/bin/*', 'obj/*', '*/obj/*'         # build output
)
# Secrets: never read, edit or print these. .env.example is fine.
$Secret = @(
    '(^|[\s/\\''"=])\.env(\.(?!example\b)[\w.-]+)?($|[\s''"])'
    '(?i)\.(pfx|p12|snk)($|[\s''"])'
    '(?i)(^|[\s/\\''"=])appsettings\.[\w-]*(secret|local)[\w-]*\.json'
)

function Get-ProtectedPattern([string] $FilePath, [string] $Root) {
    $full = if ([IO.Path]::IsPathRooted($FilePath)) { $FilePath } else { Join-Path $Root $FilePath }
    $relative = [IO.Path]::GetRelativePath([IO.Path]::GetFullPath($Root), [IO.Path]::GetFullPath($full))
    if ($relative.StartsWith('..') -or [IO.Path]::IsPathRooted($relative)) { return $null }  # outside the repo
    $relative = $relative.Replace('\', '/')
    foreach ($pattern in $Protected) {
        if ($relative -like $pattern) { return $pattern }
    }
    return $null
}

function Deny([string] $Reason) {
    Write-HookResponse @{ permissionDecision = 'deny'; permissionDecisionReason = $Reason }
}

try {
    $hookEvent = Read-HookEvent
    $root = Get-HookProjectDir $hookEvent
    $edited = Get-HookEditedPath $hookEvent
    foreach ($path in $edited) {
        $pattern = Get-ProtectedPattern $path $root
        if ($pattern) {
            Deny "$path matches protected pattern '$pattern' (see .github/hooks/scripts/Protect-Paths.ps1). Change the source of truth instead."
            exit 0
        }
    }
    # Paths any tool reads or writes, plus shell commands. File contents are not scanned, so
    # adding ".env" to .gitignore is fine.
    $toolArgs = Get-HookToolArg $hookEvent
    $touched = @(Get-HookShellCommand $hookEvent) + $edited
    foreach ($key in 'path', 'file_path', 'filePath', 'filename', 'file') {
        if ($toolArgs.Contains($key)) { $touched += [string] $toolArgs[$key] }
    }
    foreach ($text in $touched | Where-Object { $_ }) {
        foreach ($regex in $Secret) {
            if ($text -match $regex) {
                Deny 'Secret files (.env, certificates, signing keys, local appsettings) are off limits. Use .env.example or dotnet user-secrets.'
                exit 0
            }
        }
    }
    Write-HookResponse @{}
}
catch {
    # never let a hook bug block every tool call
    [Console]::Error.WriteLine("Protect-Paths: $_")
    Write-HookResponse @{}
}
exit 0
