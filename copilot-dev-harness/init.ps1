# Bring a fresh checkout (or a new worktree) to a runnable, tested state.
# Every /next-feature session runs this first, and copilot-setup-steps.yml runs it for Copilot
# cloud agent (under pwsh on Linux), so keep it fast, idempotent and cross-platform.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$Py = if ($env:PY) { $env:PY } else { 'python' }

function Invoke-Native {
    param([string[]]$Cmd)
    $out = & $Cmd[0] $Cmd[1..($Cmd.Length - 1)]
    if ($LASTEXITCODE -ne 0) { throw "Command failed ($LASTEXITCODE): $($Cmd -join ' ')" }
    return $out
}

Invoke-Native @($Py, '-m', 'pip', 'install', '--quiet', '-e', '.[dev]') | Out-Null

# Smoke check: the app runs end to end against a throwaway database.
$tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("taskapp-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmpDir | Out-Null
try {
    $db = Join-Path $tmpDir 'tasks.json'
    Invoke-Native @('taskapp', '--db', $db, 'add', 'smoke test', '-p', 'high') | Out-Null
    $listing = Invoke-Native @('taskapp', '--db', $db, 'list')
    if (-not ($listing | Select-String -SimpleMatch 'smoke test')) {
        throw "Smoke check failed: 'smoke test' not in taskapp list output"
    }
}
finally {
    Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
}

Invoke-Native @($Py, '-m', 'pytest', '-q', '--no-header') | Write-Host
Write-Host 'init.ps1: environment ready'
